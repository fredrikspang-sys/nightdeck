import AppKit
import Testing
@testable import Nightdeck

@Suite(.serialized)
@MainActor
struct NowPlayingLayoutTests {
    @Test func shortTitleSitsBesideTheCoverInAWideWindow() async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: 1100, height: 740))
        defer { harness.close() }
        try await harness.settle()
        try await retitle(harness, title: "Blue Monk", artist: "Thelonious Monk", album: "Monk's Dream")
        let shown = await harness.waitUntilStatus { $0.title == "Blue Monk" && $0.artist == "Thelonious Monk" }
        #expect(shown)
        try await harness.layout()
        let root = try #require(harness.nowWindow.contentView)
        try assertBeside(in: root)
        #expect(harness.volumePaths().isEmpty)
    }

    @Test func longTitleSitsBelowTheCoverInAWideWindow() async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: 920, height: 680))
        defer { harness.close() }
        try await harness.settle()
        let title = "Towards the Island Universe (Extended Live Version at the Royal Albert Hall, Second Night)"
        let artist = "Dynatron and the Northern Lights Ensemble with the Royal Stockholm Philharmonic Orchestra"
        let album = "Aeternus: The Complete Recordings"
        try await retitle(harness, title: title, artist: artist, album: album)
        let shown = await harness.waitUntilStatus { $0.title == title && $0.artist == artist && $0.album == album }
        #expect(shown)
        try await harness.layout()
        let root = try #require(harness.nowWindow.contentView)
        try assertStack(in: root, titleHeight: 80, artistHeight: 56)
        #expect(harness.volumePaths().isEmpty)
    }

    @Test func longLinesStayBelowTheCoverInAShortWindow() async throws {
        // Detail area of the 860×560 minimum window, with the sidebar at its 180 pt minimum.
        let harness = try await PlayerHarness.open(now: NSSize(width: 680, height: 560))
        defer { harness.close() }
        try await harness.settle()
        let title = "Towards the Island Universe (Extended Live Version at the Royal Albert Hall, Second Night)"
        let artist = "Dynatron and the Northern Lights Ensemble with the Royal Stockholm Philharmonic Orchestra"
        let album = "Aeternus: The Complete Recordings"
        try await retitle(harness, title: title, artist: artist, album: album)
        let shown = await harness.waitUntilStatus { $0.title == title && $0.artist == artist && $0.album == album }
        #expect(shown)
        try await harness.layout()
        let root = try #require(harness.nowWindow.contentView)
        try assertStack(in: root, titleHeight: 80, artistHeight: 56)
        #expect(harness.volumePaths().isEmpty)
    }

    @Test func wideCoverSitsBesideTheTitleWithoutOverlapping() async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: 1280, height: 860))
        defer { harness.close() }
        try await harness.settle()
        try await retitle(harness, title: "Blue Monk", artist: "Thelonious Monk", album: "Monk's Dream")
        let shown = await harness.waitUntilStatus { $0.title == "Blue Monk" && $0.album == "Monk's Dream" }
        #expect(shown)
        try await stageArt(harness, "160x90")
        let root = try #require(harness.nowWindow.contentView)
        let wide = await waitForWideCover(in: root, harness: harness)
        #expect(wide, "path \(harness.model.status.imagePath)")
        try assertWideBeside(in: root)
        #expect(harness.volumePaths().isEmpty)
    }

    @Test func wideCoverStacksWhenTheWindowLeavesNoRoomBesideIt() async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: 700, height: 860))
        defer { harness.close() }
        try await harness.settle()
        try await retitle(harness, title: "Blue Monk", artist: "Thelonious Monk", album: "Monk's Dream")
        let shown = await harness.waitUntilStatus { $0.title == "Blue Monk" && $0.album == "Monk's Dream" }
        #expect(shown)
        try await stageArt(harness, "160x90")
        let root = try #require(harness.nowWindow.contentView)
        let wide = await waitForWideCover(in: root, harness: harness)
        #expect(wide, "path \(harness.model.status.imagePath)")
        try assertWideStack(in: root)
        #expect(harness.volumePaths().isEmpty)
    }

    /// Empty album and format, then play (format arrives), then a long album line, then stop.
    /// The subtitle slot stays one line, so the seek block, cover, and window do not move.
    @Test func formatTextOnPlayDoesNotMoveTheCoverOrWindow() async throws {
        let width: CGFloat = 680
        let height: CGFloat = 560
        let harness = try await PlayerHarness.open(now: NSSize(width: width, height: height))
        defer { harness.close() }
        try await harness.settle()
        let title = "Towards the Island Universe (Extended Live Version, Second Night, Complete Concert Recording)"
        let artist = "Northern Lights Ensemble with the Philharmonic Orchestra, Full Chamber Choir, and Wind Band"
        let longAlbum = Array(repeating: "Island Universe Live Program", count: 6).joined(separator: " ")
        let format = "FLAC 16 bit 44.1 kHz"

        try await stageNow(harness, title: title, artist: artist, album: "", state: "stop", stream: "off", file: "/radio/live")
        let stopped = await harness.waitUntilStatus {
            $0.title == title && $0.album.isEmpty && $0.formatText.isEmpty && $0.state == .stop
        }
        #expect(stopped)
        try await harness.layout()
        let root = try #require(harness.nowWindow.contentView)
        let before = try geometry(in: harness)
        let flipped = root.isFlipped
        let titleFrame = try anchor("title", in: root)
        #expect(isBelow(titleFrame, before.cover, flipped: flipped), "title \(titleFrame) cover \(before.cover)")
        #expect(before.subtitle.height > 8, "reserved subtitle slot \(before.subtitle)")
        #expect(abs(before.content.width - width) <= 1 && abs(before.content.height - height) <= 1, "content \(before.content)")

        try await stageNow(harness, title: title, artist: artist, album: "", state: "play", stream: "FLAC 16/44.1", file: "/radio/live")
        let playing = await harness.waitUntilStatus {
            $0.album.isEmpty && $0.formatText == format && $0.state == .play
        }
        #expect(playing)
        try await harness.layout()
        let played = try geometry(in: harness)
        expectSameGeometry(before, played, "play")

        try await stageNow(harness, title: title, artist: artist, album: longAlbum, state: "play", stream: "FLAC 16/44.1", file: "/radio/live")
        let wrapped = await harness.waitUntilStatus {
            $0.album == longAlbum && $0.formatText == format && $0.state == .play
        }
        #expect(wrapped)
        try await harness.layout()
        expectSameGeometry(before, try geometry(in: harness), "long album")

        try await stageNow(harness, title: title, artist: artist, album: "", state: "stop", stream: "off", file: "/radio/live")
        let cleared = await harness.waitUntilStatus {
            $0.album.isEmpty && $0.formatText.isEmpty && $0.state == .stop
        }
        #expect(cleared)
        try await harness.layout()
        expectSameGeometry(before, try geometry(in: harness), "stop")
    }

    /// Stopped YouTube Music track, then the unseekable stream state, then play (artist, album,
    /// format, and love arrive), then stop. Both the stacked minimum and a wide beside layout.
    @Test func ytmStopStreamPlayStaysStacked() async throws {
        try await assertYtmTransition(width: 680, height: 560, stacked: true)
    }

    @Test func ytmStopStreamPlayStaysBesideTheCover() async throws {
        try await assertYtmTransition(width: 1200, height: 740, stacked: false)
    }

    private func assertYtmTransition(width: CGFloat, height: CGFloat, stacked: Bool) async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: width, height: height))
        defer { harness.close() }
        try await harness.settle()
        let title = "Utrost"
        let artist = Array(repeating: "Northern Ensemble", count: 12).joined(separator: " ")
        let album = Array(repeating: "Live Session Notes", count: 8).joined(separator: " ")
        let file = "YTM:tracks/V-YjYBgyylg"
        let format = "AAC 256 kbps"

        try await stageNow(
            harness, title: title, artist: "", album: "", state: "stop", stream: "off", file: file,
            canSeek: "0", total: "300", love: "0"
        )
        let stopped = await harness.waitUntilStatus {
            $0.title == title && $0.artist.isEmpty && $0.album.isEmpty && $0.formatText.isEmpty
                && $0.loveURL.isEmpty && !$0.canSeek && $0.state == .stop
        }
        #expect(stopped)
        try await harness.layout()
        let root = try #require(harness.nowWindow.contentView)
        let before = try geometry(in: harness)
        let flipped = root.isFlipped
        let titleFrame = try anchor("title", in: root)
        if stacked {
            #expect(isBelow(titleFrame, before.cover, flipped: flipped), "title \(titleFrame) cover \(before.cover)")
        } else {
            #expect(titleFrame.minX >= before.cover.maxX - 1, "title \(titleFrame) cover \(before.cover)")
            #expect(overlapsVertically(titleFrame, before.cover), "title \(titleFrame) cover \(before.cover)")
        }
        #expect(before.artist.height > 8, "reserved artist slot \(before.artist)")
        #expect(abs(before.content.width - width) <= 1 && abs(before.content.height - height) <= 1, "content \(before.content)")

        try await stageNow(
            harness, title: title, artist: "", album: "", state: "stream", stream: "off", file: file,
            canSeek: "0", total: "300", love: "0"
        )
        let streaming = await harness.waitUntilStatus {
            $0.state == .stream && !$0.canSeek && $0.artist.isEmpty && $0.formatText.isEmpty && $0.loveURL.isEmpty
        }
        #expect(streaming)
        try await harness.layout()
        expectSameGeometry(before, try geometry(in: harness), "stream \(width)")

        try await stageNow(
            harness, title: title, artist: artist, album: album, state: "play", stream: "AAC 256 kb/s", file: file,
            canSeek: "1", total: "300", love: "1"
        )
        let playing = await harness.waitUntilStatus {
            $0.state == .play && $0.canSeek && $0.artist == artist && $0.album == album
                && $0.formatText == format && !$0.loveURL.isEmpty
        }
        #expect(playing)
        try await harness.layout()
        expectSameGeometry(before, try geometry(in: harness), "play \(width)")

        try await stageNow(
            harness, title: title, artist: "", album: "", state: "stop", stream: "off", file: file,
            canSeek: "0", total: "300", love: "0"
        )
        let cleared = await harness.waitUntilStatus {
            $0.state == .stop && $0.artist.isEmpty && $0.album.isEmpty && $0.formatText.isEmpty && $0.loveURL.isEmpty
        }
        #expect(cleared)
        try await harness.layout()
        expectSameGeometry(before, try geometry(in: harness), "stop \(width)")
    }

    private struct PlayingGeometry {
        var cover: CGRect
        var artist: CGRect
        var seekLines: CGRect
        var subtitle: CGRect
        var seek: CGRect
        var transport: CGRect
        var window: CGRect
        var content: CGSize
        var fitting: CGSize
        var intrinsic: CGSize
    }

    private func geometry(in harness: PlayerHarness) throws -> PlayingGeometry {
        let root = try #require(harness.nowWindow.contentView)
        let seek = try #require(findAll(SeekHitView.self, in: root).first)
        return PlayingGeometry(
            cover: try anchor("cover", in: root),
            artist: try anchor("artist", in: root),
            seekLines: try anchor("seekLines", in: root),
            subtitle: try anchor("subtitle", in: root),
            seek: seek.convert(seek.bounds, to: root),
            transport: try anchor("transport", in: root),
            window: harness.nowWindow.frame,
            content: root.bounds.size,
            fitting: root.fittingSize,
            intrinsic: root.intrinsicContentSize
        )
    }

    private func expectSameGeometry(_ before: PlayingGeometry, _ after: PlayingGeometry, _ label: String) {
        expectSame(before.cover, after.cover, "cover \(label)")
        expectSame(before.artist, after.artist, "artist \(label)")
        expectSame(before.seekLines, after.seekLines, "seekLines \(label)")
        expectSame(before.subtitle, after.subtitle, "subtitle \(label)")
        expectSame(before.seek, after.seek, "seek \(label)")
        expectSame(before.transport, after.transport, "transport \(label)")
        expectSame(before.window, after.window, "window \(label)")
        #expect(abs(before.content.width - after.content.width) <= 1 && abs(before.content.height - after.content.height) <= 1, "content \(label) \(before.content) \(after.content)")
        #expect(abs(before.fitting.width - after.fitting.width) <= 1 && abs(before.fitting.height - after.fitting.height) <= 1, "fitting \(label) \(before.fitting) \(after.fitting)")
        #expect(abs(before.intrinsic.height - after.intrinsic.height) <= 1, "intrinsic height \(label) \(before.intrinsic) \(after.intrinsic)")
    }

    private func expectSame(_ before: CGRect, _ after: CGRect, _ label: String) {
        let same = abs(before.origin.x - after.origin.x) <= 1
            && abs(before.origin.y - after.origin.y) <= 1
            && abs(before.size.width - after.size.width) <= 1
            && abs(before.size.height - after.size.height) <= 1
        #expect(same, "\(label) \(before) vs \(after)")
    }

    private func stageNow(
        _ harness: PlayerHarness,
        title: String,
        artist: String,
        album: String,
        state: String,
        stream: String,
        file: String,
        canSeek: String? = nil,
        total: String? = nil,
        love: String? = nil
    ) async throws {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = "127.0.0.1"
        parts.port = harness.mock.port
        parts.path = "/_x"
        var items = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "album", value: album),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "stream", value: stream),
            URLQueryItem(name: "fn", value: file),
        ]
        if let canSeek { items.append(URLQueryItem(name: "canseek", value: canSeek)) }
        if let total { items.append(URLQueryItem(name: "totlen", value: total)) }
        if let love { items.append(URLQueryItem(name: "love", value: love)) }
        parts.queryItems = items
        let url = try #require(parts.url)
        let (_, response) = try await URLSession.shared.data(from: url)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
    }

    private func assertWideBeside(in root: NSView) throws {
        let cover = try anchor("cover", in: root)
        let title = try anchor("title", in: root)
        let artist = try anchor("artist", in: root)
        let subtitle = try anchor("subtitle", in: root)
        let seek = try #require(findAll(SeekHitView.self, in: root).first)
        let fader = try #require(findAll(VolumeHitView.self, in: root).first)
        let seekFrame = seek.convert(seek.bounds, to: root)
        let faderFrame = fader.convert(fader.bounds, to: root)
        let spacing = NowPlayingCoverFit.linesX(coverWidth: cover.width, columnSpacing: 28, beside: true) - cover.width
        #expect(cover.height > 48, "cover \(cover)")
        #expect(abs(cover.width / cover.height - 16.0 / 9.0) < 0.08, "16:9 cover \(cover)")
        #expect(title.minX + 2 >= cover.maxX + spacing - 4, "title \(title) cover \(cover)")
        #expect(artist.minX + 2 >= cover.maxX + spacing - 4, "artist \(artist) cover \(cover)")
        #expect(seekFrame.minX + 2 >= cover.maxX + spacing - 4, "seek \(seekFrame) cover \(cover)")
        #expect(subtitle.minX + 2 >= cover.maxX + spacing - 4, "subtitle \(subtitle) cover \(cover)")
        #expect(!title.intersects(cover) && !artist.intersects(cover) && !subtitle.intersects(cover) && !seekFrame.intersects(cover))
        #expect(cover.maxX <= faderFrame.minX + 1, "cover \(cover) fader \(faderFrame)")
        #expect(title.maxX <= faderFrame.minX + 1, "title \(title) fader \(faderFrame)")
        for frame in [cover, title, artist, subtitle, seekFrame, faderFrame] {
            #expect(inside(frame, root.bounds), "outside \(frame) bounds \(root.bounds)")
        }
    }

    private func assertWideStack(in root: NSView) throws {
        let cover = try anchor("cover", in: root)
        let title = try anchor("title", in: root)
        let artist = try anchor("artist", in: root)
        let subtitle = try anchor("subtitle", in: root)
        let seek = try #require(findAll(SeekHitView.self, in: root).first)
        let fader = try #require(findAll(VolumeHitView.self, in: root).first)
        let seekFrame = seek.convert(seek.bounds, to: root)
        let faderFrame = fader.convert(fader.bounds, to: root)
        let flipped = root.isFlipped
        #expect(cover.height > 48, "cover \(cover)")
        #expect(cover.width > cover.height * 1.4, "wide cover \(cover)")
        #expect(cover.width <= cover.height * 16.0 / 9.0 + 8, "cover \(cover)")
        #expect(isBelow(title, cover, flipped: flipped), "title \(title) cover \(cover)")
        #expect(isBelow(seekFrame, title, flipped: flipped), "seek \(seekFrame) title \(title)")
        #expect(abs(title.minX - cover.minX) < 4, "stacked title \(title) cover \(cover)")
        #expect(!title.intersects(cover) && !artist.intersects(cover) && !subtitle.intersects(cover) && !seekFrame.intersects(cover))
        #expect(cover.maxX <= faderFrame.minX + 1, "cover \(cover) fader \(faderFrame)")
        for frame in [cover, title, artist, subtitle, seekFrame, faderFrame] {
            #expect(inside(frame, root.bounds), "outside \(frame) bounds \(root.bounds)")
        }
    }

    private func stageArt(_ harness: PlayerHarness, _ spec: String) async throws {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = "127.0.0.1"
        parts.port = harness.mock.port
        parts.path = "/_x"
        parts.queryItems = [URLQueryItem(name: "art", value: spec)]
        let url = try #require(parts.url)
        let (_, response) = try await URLSession.shared.data(from: url)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
    }

    private func waitForWideCover(in root: NSView, harness: PlayerHarness) async -> Bool {
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            let pathOK = harness.model.status.imagePath.contains("w=160")
            try? await harness.layout()
            if pathOK, let frame = coverFrame(in: root), frame.height > 40, frame.width > frame.height * 1.4 {
                return true
            }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        return false
    }

    private func coverFrame(in root: NSView) -> CGRect? {
        let frames = findAll(NowPlayingAnchor.self, in: root)
            .filter { $0.token == "cover" }
            .map { $0.convert($0.bounds, to: root) }
            .filter { $0.width > 1 && $0.height > 1 }
        guard frames.count == 1 else { return nil }
        return frames.first
    }

    private func assertBeside(in root: NSView) throws {
        let cover = try anchor("cover", in: root)
        let title = try anchor("title", in: root)
        let artist = try anchor("artist", in: root)
        let subtitle = try anchor("subtitle", in: root)
        let transport = try anchor("transport", in: root)
        let seek = try #require(findAll(SeekHitView.self, in: root).first)
        let fader = try #require(findAll(VolumeHitView.self, in: root).first)
        let seekFrame = seek.convert(seek.bounds, to: root)
        let faderFrame = fader.convert(fader.bounds, to: root)
        let flipped = root.isFlipped
        #expect(cover.width > 48 && cover.height > 48, "cover \(cover)")
        #expect(abs(cover.width - cover.height) < 2, "cover stays square \(cover)")
        #expect(cover.width <= 281, "cover cap \(cover)")
        #expect(title.minX >= cover.maxX - 1, "title \(title) cover \(cover)")
        #expect(artist.minX >= cover.maxX - 1, "artist \(artist) cover \(cover)")
        #expect(seekFrame.minX >= cover.maxX - 1, "seek \(seekFrame) cover \(cover)")
        #expect(subtitle.minX >= cover.maxX - 1, "subtitle \(subtitle) cover \(cover)")
        #expect(overlapsVertically(title, cover), "title \(title) cover \(cover)")
        #expect(abs(top(title, flipped: flipped, bounds: root.bounds) - top(cover, flipped: flipped, bounds: root.bounds)) < 20, "title top \(title) cover \(cover)")
        #expect(isBelow(artist, title, flipped: flipped), "artist \(artist) title \(title)")
        #expect(isBelow(seekFrame, artist, flipped: flipped), "seek \(seekFrame) artist \(artist)")
        #expect(isBelow(subtitle, seekFrame, flipped: flipped), "subtitle \(subtitle) seek \(seekFrame)")
        #expect(isBelow(transport, cover, flipped: flipped), "transport \(transport) cover \(cover)")
        #expect(transport.minX <= cover.minX + 2, "transport \(transport) cover \(cover)")
        #expect(title.maxX <= faderFrame.minX + 1, "title \(title) fader \(faderFrame)")
        #expect(!title.intersects(cover) && !artist.intersects(cover) && !subtitle.intersects(cover) && !seekFrame.intersects(cover))
        #expect(!title.intersects(faderFrame) && !cover.intersects(faderFrame) && !transport.intersects(faderFrame) && !seekFrame.intersects(faderFrame), "fader \(faderFrame)")
        assertFaderAligns(fader: faderFrame, seek: seekFrame, transport: transport, flipped: flipped, bounds: root.bounds)
        #expect(title.width >= 240, "beside slot \(title.width)")
        for frame in [cover, title, artist, subtitle, transport, seekFrame, faderFrame] {
            #expect(inside(frame, root.bounds), "outside \(frame) bounds \(root.bounds)")
        }
    }

    private func assertStack(in root: NSView, titleHeight: CGFloat, artistHeight: CGFloat) throws {
        let cover = try anchor("cover", in: root)
        let title = try anchor("title", in: root)
        let artist = try anchor("artist", in: root)
        let subtitle = try anchor("subtitle", in: root)
        let transport = try anchor("transport", in: root)
        let seek = try #require(findAll(SeekHitView.self, in: root).first)
        let fader = try #require(findAll(VolumeHitView.self, in: root).first)
        let seekFrame = seek.convert(seek.bounds, to: root)
        let faderFrame = fader.convert(fader.bounds, to: root)
        let flipped = root.isFlipped
        #expect(cover.width > 48 && cover.height > 48, "cover \(cover)")
        #expect(abs(cover.width - cover.height) < 2, "cover stays square \(cover)")
        #expect(cover.width <= 281, "cover cap \(cover)")
        #expect(isBelow(title, cover, flipped: flipped), "title \(title) cover \(cover)")
        #expect(isBelow(artist, title, flipped: flipped), "artist \(artist) title \(title)")
        #expect(isBelow(seekFrame, artist, flipped: flipped), "seek \(seekFrame) artist \(artist)")
        #expect(isBelow(subtitle, seekFrame, flipped: flipped), "subtitle \(subtitle) seek \(seekFrame)")
        #expect(isBelow(transport, subtitle, flipped: flipped), "transport \(transport) subtitle \(subtitle)")
        #expect(!title.intersects(cover) && !artist.intersects(cover) && !subtitle.intersects(cover))
        #expect(!title.intersects(faderFrame) && !cover.intersects(faderFrame) && !transport.intersects(faderFrame), "fader \(faderFrame)")
        assertFaderAligns(fader: faderFrame, seek: seekFrame, transport: transport, flipped: flipped, bounds: root.bounds)
        #expect(title.height <= titleHeight, "title height \(title.height)")
        #expect(artist.height <= artistHeight, "artist height \(artist.height)")
        #expect(subtitle.height > 8 && subtitle.height <= 48, "reserved one-line subtitle slot \(subtitle.height)")
        for frame in [cover, title, artist, subtitle, transport, seekFrame, faderFrame] {
            #expect(inside(frame, root.bounds), "outside \(frame) bounds \(root.bounds)")
        }
    }

    private func anchor(_ token: String, in root: NSView) throws -> CGRect {
        let frames = findAll(NowPlayingAnchor.self, in: root)
            .filter { $0.token == token }
            .map { $0.convert($0.bounds, to: root) }
            .filter { $0.width > 1 && $0.height > 1 }
        #expect(frames.count == 1, "\(token) \(frames)")
        return try #require(frames.first)
    }

    private func assertFaderAligns(fader: CGRect, seek: CGRect, transport: CGRect, flipped: Bool, bounds: CGRect) {
        let faderTop = flipped ? fader.minY : bounds.height - fader.maxY
        let seekTop = flipped ? seek.minY : bounds.height - seek.maxY
        let faderBottom = flipped ? fader.maxY : bounds.height - fader.minY
        let transportBottom = flipped ? transport.maxY : bounds.height - transport.minY
        #expect(abs(faderTop - seekTop) < 8, "fader top should match the seek bar \(fader) seek \(seek)")
        #expect(abs(faderBottom - transportBottom) < 8, "fader bottom should match the buttons \(fader) transport \(transport)")
    }

    private func isBelow(_ lower: CGRect, _ upper: CGRect, flipped: Bool) -> Bool {
        flipped ? lower.minY + 1 >= upper.maxY : lower.maxY <= upper.minY + 1
    }

    private func overlapsVertically(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minY < b.maxY - 1 && b.minY < a.maxY - 1
    }

    /// Distance from the top of the root, in either AppKit coordinate system.
    private func top(_ frame: CGRect, flipped: Bool, bounds: CGRect) -> CGFloat {
        flipped ? frame.minY : bounds.height - frame.maxY
    }

    private func inside(_ frame: CGRect, _ bounds: CGRect) -> Bool {
        frame.minX >= -1 && frame.minY >= -1 && frame.maxX <= bounds.width + 1 && frame.maxY <= bounds.height + 1
    }

    private func retitle(_ harness: PlayerHarness, title: String, artist: String, album: String) async throws {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = "127.0.0.1"
        parts.port = harness.mock.port
        parts.path = "/_x"
        parts.queryItems = [
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "artist", value: artist),
            URLQueryItem(name: "album", value: album),
        ]
        let url = try #require(parts.url)
        let (_, response) = try await URLSession.shared.data(from: url)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
    }
}
