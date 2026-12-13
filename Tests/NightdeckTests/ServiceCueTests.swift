import Foundation
import Testing
@testable import Nightdeck
@testable import NightdeckCore

@Test func streamingStatusMatchesYouTubeTracksByIDAndByTitle() throws {
    let playing = PlayerStatus(
        state: .stream,
        title: "Quiet Ocean",
        artist: "Test Artist",
        album: "Example",
        file: "YTM:tracks/V-YjYBgyylg"
    )
    let byFile = ScreenCard(
        title: "Something Else",
        subtitle: "Someone",
        playURI: "/ui/prf?u=/Add?playnow=1&file=YTM:tracks/V-YjYBgyylg"
    )
    #expect(NowPlayingMatch.matches(byFile, status: playing))

    let encoded = ScreenCard(
        title: "Something Else",
        playURI: "/ui/prf?u=%2FAdd%3Fplaynow%3D1%26file%3DYTM%253Atracks%252FV-YjYBgyylg"
    )
    #expect(NowPlayingMatch.matches(encoded, status: playing))

    let bySong = ScreenCard(
        title: "Something Else",
        subtitle: "Someone",
        playURI: "/Add?playnow=1&songid=V-YjYBgyylg"
    )
    #expect(NowPlayingMatch.matches(bySong, status: playing))

    let listed = """
    <screen service="YTM">
      <list>
        <item title="Other Name" subTitle="Other Artist">
          <action type="player-link" URI="/ui/prf?u=%2FAdd%3Fplaynow%3D1%26songid%3DV-YjYBgyylg"/>
          <nowPlayingMatch key="fn" value="YTM:tracks/V-YjYBgyylg"/>
        </item>
      </list>
    </screen>
    """
    let parsed = try #require(BluOSXML.parseScreen(listed)?.rows.first?.cards.first)
    #expect(NowPlayingMatch.matches(parsed, status: playing))

    var paused = playing
    paused.state = .pause
    #expect(NowPlayingMatch.matches(bySong, status: paused))
    var started = playing
    started.state = .play
    #expect(NowPlayingMatch.matches(byFile, status: started))
    var stopped = playing
    stopped.state = .stop
    #expect(!NowPlayingMatch.matches(byFile, status: stopped))
    var connecting = playing
    connecting.state = .connecting
    #expect(!NowPlayingMatch.matches(byFile, status: connecting))

    let otherFile = PlayerStatus(
        state: .stream,
        title: "Quiet Ocean",
        artist: "Test Artist",
        file: "YTM:tracks/other"
    )
    #expect(!NowPlayingMatch.matches(byFile, status: otherFile))
    let sameNameDifferentID = ScreenCard(
        title: "Quiet Ocean",
        subtitle: "Test Artist",
        playURI: "/Add?playnow=1&file=YTM:tracks/other"
    )
    #expect(!NowPlayingMatch.matches(sameNameDifferentID, status: playing))
    let byID = ScreenCard(title: "Nope", playURI: "/Load?service=YTM&id=V-YjYBgyylg")
    #expect(NowPlayingMatch.matches(byID, status: playing))

    let named = ScreenCard(title: "Quiet Ocean", subtitle: "Test Artist · Example")
    #expect(NowPlayingMatch.matches(named, status: playing))
    let wrongArtist = PlayerStatus(
        state: .play,
        title: "Quiet Ocean",
        artist: "Someone",
        file: "YTM:tracks/V-YjYBgyylg"
    )
    #expect(!NowPlayingMatch.matches(named, status: wrongArtist))
    let titleOnly = ScreenCard(title: "Quiet Ocean", playURI: "/Play")
    let noArtist = PlayerStatus(state: .stream, title: "Quiet Ocean", file: "YTM:tracks/V-YjYBgyylg")
    #expect(NowPlayingMatch.matches(titleOnly, status: noArtist))
}

@Suite(.serialized)
@MainActor
struct ServiceCueTests {
    @Test func playStaysPendingUntilStatusReportsTheTrack() async throws {
        let harness = try await ServiceCueHarness.open()
        defer { harness.close() }
        let card = ScreenCard(title: "Quiet Ocean", subtitle: "Test Artist", playURI: "/Play")
        #expect(harness.model.status.title == "Track 1")
        harness.model.playServiceItem(card)
        #expect(harness.model.servicePlayCue(for: card) == .pending)
        let sent = await harness.wait {
            harness.played("/Play") && harness.model.servicePlayCue(for: card) == .pending
        }
        #expect(sent)
        #expect(harness.model.serviceNote == nil)
        #expect(harness.model.status.title == "Track 1")
        try await harness.control("title=Quiet%20Ocean&artist=Test%20Artist&state=stream&fn=YTM%3Atracks%2FV-YjYBgyylg")
        let playing = await harness.wait {
            harness.model.status.state == .stream
                && harness.model.servicePlayCue(for: card) == .playing
                && harness.model.serviceNote == .confirmation("Playing Quiet Ocean")
        }
        #expect(playing, "state=\(harness.model.status.state) title=\(harness.model.status.title) cue=\(harness.model.servicePlayCue(for: card)) note=\(String(describing: harness.model.serviceNote))")
        #expect(harness.model.serviceNote?.isFailure != true)
    }

    @Test func youtubePlayConfirmsFromTheStatusFile() async throws {
        let harness = try await ServiceCueHarness.open()
        defer { harness.close() }
        let card = ScreenCard(
            title: "Quiet Ocean",
            subtitle: "Test Artist",
            playURI: "/ui/prf?u=/Add?playnow=1&file=YTM:tracks/V-YjYBgyylg"
        )
        let other = ScreenCard(title: "Other Track", playURI: "/Add?playnow=1&file=YTM:tracks/other")
        harness.model.playServiceItem(card)
        #expect(harness.model.servicePlayCue(for: card) == .pending)
        #expect(harness.model.servicePlayCue(for: other) == .idle)
        let playing = await harness.wait {
            harness.model.status.file == "YTM:tracks/V-YjYBgyylg"
                && harness.model.status.state == .play
                && harness.model.servicePlayCue(for: card) == .playing
                && harness.model.serviceNote == .confirmation("Playing Quiet Ocean")
        }
        #expect(playing, "file=\(harness.model.status.file) title=\(harness.model.status.title) cue=\(harness.model.servicePlayCue(for: card)) note=\(String(describing: harness.model.serviceNote))")
        #expect(harness.model.status.title != card.title)
        #expect(harness.model.servicePlayCue(for: other) == .idle)
        try await harness.control("song=0&state=play")
        let reverted = await harness.wait {
            harness.model.status.title == "Track 1"
                && harness.model.servicePlayCue(for: card) == .idle
                && harness.model.serviceNote == nil
        }
        #expect(reverted, "title=\(harness.model.status.title) cue=\(harness.model.servicePlayCue(for: card)) note=\(String(describing: harness.model.serviceNote))")
    }

    @Test func playFailureShowsTheError() async throws {
        let harness = try await ServiceCueHarness.open()
        defer { harness.close() }
        let card = ScreenCard(title: "Ghost", subtitle: "Test Artist", playURI: "/Add?playnow=1&file=/tmp/ghost.flac")
        try await harness.control("addfail=1")
        harness.model.playServiceItem(card)
        #expect(harness.model.servicePlayCue(for: card) == .pending)
        let failed = await harness.wait {
            harness.model.servicePlayCue(for: card) == .idle
                && harness.model.serviceNote == .failure("add refused")
        }
        #expect(failed, "cue=\(harness.model.servicePlayCue(for: card)) note=\(String(describing: harness.model.serviceNote))")
        #expect(harness.model.status.title == "Track 1")
        #expect(harness.model.lastError == "add refused")
    }
}

@MainActor
private struct ServiceCueHarness {
    let mock: MockServer
    let model: AppModel
    let logURL: URL

    static func open() async throws -> ServiceCueHarness {
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nightdeck-service-cue-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        let model = AppModel()
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        let connected = await wait(seconds: 4) { model.connected && model.status.title == "Track 1" }
        if !connected {
            model.endPreview()
            mock.stop()
            throw ServiceCueError.offline
        }
        return ServiceCueHarness(mock: mock, model: model, logURL: logURL)
    }

    func close() {
        model.endPreview()
        mock.stop()
        try? FileManager.default.removeItem(at: logURL)
    }

    func control(_ query: String) async throws {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(mock.port)/_x?\(query)")!)
        request.timeoutInterval = 2
        _ = try await URLSession.shared.data(for: request)
    }

    func played(_ path: String) -> Bool {
        mock.loggedPaths().contains { raw in
            raw.split(separator: "?", maxSplits: 1).first.map(String.init) == path
        }
    }

    func wait(seconds: Double = 5, until ready: @MainActor () -> Bool) async -> Bool {
        await Self.wait(seconds: seconds, until: ready)
    }

    private static func wait(seconds: Double, until ready: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return ready()
    }
}

private enum ServiceCueError: Error {
    case offline
}
