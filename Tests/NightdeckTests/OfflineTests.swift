import Foundation
import Testing
@testable import Nightdeck
@testable import NightdeckCore

@Suite(.serialized)
@MainActor
struct OfflineRecoveryTests {
    @Test func offlineFailureThenStatusClearsTheError() async {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.statusResult = .success(playing())
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.setRecoveryTiming(settle: 0.05, pauses: [0, 0.05, 0.05])
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait {
            model.connected && model.queue.count == 1 && player.calls("status") >= 2
        }
        #expect(ready)
        guard ready else { return }
        player.playlistResult = .failure(URLError(.notConnectedToInternet))
        model.refreshQueue()
        let showed = await wait { model.lastError != nil }
        #expect(showed)
        #expect(model.connected)
        #expect(model.lastError == "Player not reachable (network not ready)")
        #expect(model.lastError?.localizedCaseInsensitiveContains("internet") == false)
        #expect(URLError(.notConnectedToInternet).code.rawValue == -1009)
        player.statusResult = .success(playing(title: "After"))
        player.hold.release()
        let cleared = await wait { model.status.title == "After" && model.lastError == nil }
        #expect(cleared)
        #expect(model.connected)
        #expect(model.queue.count == 1)
        #expect(player.writes.isEmpty)
    }

    @Test func queueEmptyErrorSurvivesTheNextStatus() async {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.statusResult = .success(playing(title: "Idle", song: -1))
        player.playlistResult = .success(Playlist(id: "pl", songs: []))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.setRecoveryTiming(settle: 0.05, pauses: [0, 0.05, 0.05])
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait {
            model.connected && model.queue.isEmpty && player.calls("status") >= 2
        }
        #expect(ready)
        guard ready else { return }
        let saved = await model.saveQueue(named: "Night")
        #expect(!saved)
        #expect(model.lastError == "The queue is empty")
        player.statusResult = .success(playing(title: "After", song: -1))
        player.hold.release()
        let applied = await wait { model.status.title == "After" }
        #expect(applied)
        #expect(model.lastError == "The queue is empty")
        #expect(model.connected)
        #expect(player.writes.isEmpty)
    }

    @Test func networkMessagesNeverSayInternet() {
        let host = "10.0.0.9"
        let cases: [(URLError.Code, String)] = [
            (.notConnectedToInternet, "Player not reachable (network not ready)"),
            (.networkConnectionLost, "Player not reachable (network not ready)"),
            (.cannotConnectToHost, "Player not reachable at \(host)"),
            (.cannotFindHost, "Player not reachable at \(host)"),
            (.dnsLookupFailed, "Player not reachable at \(host)"),
            (.timedOut, "Player timed out"),
        ]
        for (code, expected) in cases {
            let error = URLError(code)
            let text = PlayerMessages.text(for: error, host: host)
            #expect(text == expected)
            #expect(!text.localizedCaseInsensitiveContains("internet"))
            #expect(PlayerMessages.describe(error, host: host) == expected)
            #expect(PlayerMessages.isNetwork(error))
        }
        let offline = URLError(.notConnectedToInternet)
        #expect(offline.code.rawValue == -1009)
        #expect(PlayerMessages.describe(offline, host: host) != offline.localizedDescription)
        let bridged = NSError(domain: NSURLErrorDomain, code: offline.code.rawValue)
        #expect(PlayerMessages.describe(bridged, host: host) == "Player not reachable (network not ready)")
        #expect(PlayerMessages.describe(BluOSError.player("refused"), host: host) == "refused")
        #expect(!PlayerMessages.isNetwork(BluOSError.player("refused")))
        #expect(PlayerMessages.describe(BluOSError.timeout, host: host) == "The player did not answer in time")
        #expect(PlayerMessages.isNetwork(BluOSError.timeout))
        #expect(PlayerMessages.isNetwork(BluOSError.unreachable("Player not reachable")))
        let timing = NetworkRecoveryTiming()
        #expect(timing.settle >= 1 && timing.settle <= 2)
        #expect(timing.pauses == [0, 2, 2])
    }

    @Test func clientMapsOfflineWithoutSayingInternet() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OfflineURLProtocol.self]
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: config)
        let client = HTTPBluOSClient(host: "127.0.0.1", port: 9, session: session)
        OfflineURLProtocol.code = .notConnectedToInternet
        do {
            _ = try await client.status(timeout: nil, etag: nil)
            Issue.record("status reached a player")
        } catch let error as BluOSError {
            #expect(error == .unreachable("Player not reachable (network not ready)"))
            #expect(!error.description.localizedCaseInsensitiveContains("internet"))
        } catch {
            Issue.record("unexpected \(error)")
        }
        OfflineURLProtocol.code = .cannotConnectToHost
        do {
            _ = try await client.playlist()
            Issue.record("playlist reached a player")
        } catch let error as BluOSError {
            #expect(error.description == "Player not reachable at 127.0.0.1")
            #expect(!error.description.localizedCaseInsensitiveContains("internet"))
        } catch {
            Issue.record("unexpected \(error)")
        }
        OfflineURLProtocol.code = .timedOut
        do {
            _ = try await client.syncStatus()
            Issue.record("sync reached a player")
        } catch let error as BluOSError {
            #expect(error.description == "Player timed out")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func wakeAndPathSatisfiedReloadTheVisibleView() async {
        await SharedUIGate.shared.acquire()
        let previous = ShellUI.shared.section
        defer {
            Task { await SharedUIGate.shared.release() }
            ShellUI.shared.section = previous
            LibraryUI.shared.resetSession()
        }
        let player = ScriptedPlayer()
        player.blockStatusAfter = 10_000
        player.statusResult = .success(playing())
        player.playlistResult = .success(songs(2))
        player.browseResult = .success(BrowsePage(serviceName: "Library", items: [
            BrowseItem(type: "link", text: "Albums", browseKey: "LocalMusic:Albums"),
        ]))
        let model = AppModel()
        defer { model.endPreview() }
        model.setRecoveryTiming(settle: 0.05, pauses: [0, 0.05, 0.05])
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.queue.count == 2 }
        #expect(ready)
        guard ready else { return }
        model.noteNetworkPath(satisfied: true)

        ShellUI.shared.section = .queue
        let playlists = player.calls("playlist")
        let statuses = player.calls("status")
        model.noteSystemWake()
        let woke = await wait {
            player.calls("playlist") > playlists && player.calls("status") > statuses
        }
        #expect(woke, "log=\(player.entries())")
        #expect(player.writes.isEmpty)

        LibraryUI.shared.resetSession()
        ShellUI.shared.section = .library
        let browses = player.calls("browse")
        model.noteNetworkPath(satisfied: false)
        model.noteNetworkPath(satisfied: true)
        let refreshed = await wait { player.calls("browse") > browses }
        #expect(refreshed, "log=\(player.entries())")
        #expect(player.writes.isEmpty)
        #expect(model.host == "127.0.0.1")
    }

    private func wait(seconds: Double = 4, until ready: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return ready()
    }

    @Test func cancelledShuffleOrMuteDoesNotLandOnTheNextPlayer() async throws {
        let defaults = UserDefaults.standard
        let savedHost = defaults.object(forKey: "nightdeck.host")
        let savedPort = defaults.object(forKey: "nightdeck.port")
        defer {
            if let savedHost { defaults.set(savedHost, forKey: "nightdeck.host") }
            else { defaults.removeObject(forKey: "nightdeck.host") }
            if let savedPort { defaults.set(savedPort, forKey: "nightdeck.port") }
            else { defaults.removeObject(forKey: "nightdeck.port") }
        }
        let shuffled = PlayerStatus(etag: "e", state: .play, title: "Track", shuffle: true, repeatMode: .off, mute: true)
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.hangControl = true
        player.statusResult = .success(shuffled)
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.shuffle && model.status.mute }
        #expect(ready)
        guard ready else { return }
        model.toggleShuffle()
        let started = await wait { player.calls("shuffle") >= 1 }
        #expect(started)
        model.setPlayer(host: "127.0.0.1", port: 9)
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(model.status.shuffle == false)

        let muted = ScriptedPlayer()
        muted.blockStatusAfter = 1
        muted.hangControl = true
        muted.statusResult = .success(shuffled)
        muted.playlistResult = .success(songs(1))
        let other = AppModel()
        defer {
            muted.hold.release()
            other.endPreview()
        }
        other.attachClient(muted, host: "127.0.0.1", port: 9)
        let again = await wait { other.connected && other.status.mute && other.status.repeatMode == .off }
        #expect(again)
        guard again else { return }
        other.toggleMute()
        let muting = await wait { muted.calls("mute") >= 1 }
        #expect(muting)
        other.setPlayer(host: "127.0.0.1", port: 9)
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(other.status.mute == false)

        let repeater = ScriptedPlayer()
        repeater.blockStatusAfter = 1
        repeater.hangControl = true
        repeater.statusResult = .success(shuffled)
        repeater.playlistResult = .success(songs(1))
        let third = AppModel()
        defer {
            repeater.hold.release()
            third.endPreview()
        }
        third.attachClient(repeater, host: "127.0.0.1", port: 9)
        let repeating = await wait { third.connected && third.status.repeatMode == .off }
        #expect(repeating)
        guard repeating else { return }
        third.cycleRepeat()
        let sent = await wait { repeater.calls("repeat") >= 1 }
        #expect(sent)
        third.setPlayer(host: "127.0.0.1", port: 9)
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(third.status.repeatMode == .unknown)
    }

    @Test func nudgeWhileDisconnectedIsNotSent() {
        let model = AppModel()
        model.nudgeVolume(steps: 0)
        #expect(model.notice == nil)
        model.nudgeVolume(steps: 1)
        #expect(model.notice == "Volume was not sent")
        #expect(model.status.volume == 0)
    }

    @Test func relativeDbNudgeAdoptsThePlayerStepWithoutBouncing() async throws {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 100
        player.statusResult = .success(deckStatus(volume: 51, db: "-34"))
        player.playlistResult = .success(songs(1))
        player.nudgeReply = VolumeState(level: 53, db: "-33", mute: false, muteDB: "")
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.volume == 51 && model.status.db == "-34" }
        #expect(ready)
        guard ready else { return }
        model.nudgeVolume(steps: 1)
        let moved = await wait { model.status.volume == 53 && model.status.db == "-33" }
        #expect(moved, "volume=\(model.status.volume) db=\(model.status.db) nudges=\(player.dbNudges())")
        #expect(player.dbNudges() == [1])
        #expect(player.volumeLevels().isEmpty)
        try await Task.sleep(nanoseconds: 900_000_000)
        #expect(model.status.volume == 53)
        #expect(model.status.db == "-33")
    }

    @Test func nudgeBurstCoalescesIntoOneDbDelta() async {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.statusResult = .success(deckStatus(volume: 40, db: "-40"))
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.db == "-40" }
        #expect(ready)
        guard ready else { return }
        model.nudgeVolume(steps: 1)
        model.nudgeVolume(steps: 1)
        model.nudgeVolume(steps: 1)
        let sent = await wait {
            player.dbNudges() == [3] && model.status.volume == 43 && model.status.db == "-37"
        }
        #expect(sent, "nudges=\(player.dbNudges()) volume=\(model.status.volume) db=\(model.status.db)")
        #expect(player.volumeLevels().isEmpty)
    }

    @Test func nudgeWhileInFlightKeepsTheLaterSteps() async throws {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.nudgeDelay = .milliseconds(250)
        player.statusResult = .success(deckStatus(volume: 40, db: "-40"))
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.db == "-40" }
        #expect(ready)
        guard ready else { return }
        model.nudgeVolume(steps: 1)
        try await Task.sleep(nanoseconds: 150_000_000)
        model.nudgeVolume(steps: 2)
        let sent = await wait(seconds: 2) {
            player.dbNudges() == [1, 2] && model.status.volume == 42 && model.status.db == "-38"
        }
        #expect(sent, "nudges=\(player.dbNudges()) volume=\(model.status.volume) db=\(model.status.db)")
        #expect(player.volumeLevels().isEmpty)
    }

    @Test func emptyDbFallsBackToAbsoluteVolume() async {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.statusResult = .success(deckStatus(volume: 40, db: ""))
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.volume == 40 && model.status.db.isEmpty }
        #expect(ready)
        guard ready else { return }
        model.nudgeVolume(steps: 1)
        let sent = await wait { player.volumeLevels() == [41] }
        #expect(sent, "levels=\(player.volumeLevels()) nudges=\(player.dbNudges())")
        #expect(player.dbNudges().isEmpty)
        #expect(model.status.volume == 41)
    }

    @Test func cancelledNudgeDropsThePendingDelta() async throws {
        let player = ScriptedPlayer()
        player.blockStatusAfter = 1
        player.nudgeDelay = .seconds(1)
        player.statusResult = .success(deckStatus(volume: 40, db: "-40"))
        player.playlistResult = .success(songs(1))
        let model = AppModel()
        defer {
            player.hold.release()
            model.endPreview()
        }
        model.attachClient(player, host: "127.0.0.1", port: 9)
        let ready = await wait { model.connected && model.status.db == "-40" }
        #expect(ready)
        guard ready else { return }
        model.nudgeVolume(steps: 4)
        model.endPreview()
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(player.dbNudges().isEmpty)
    }
}

private func deckStatus(volume: Int, db: String) -> PlayerStatus {
    PlayerStatus(
        etag: "e1",
        state: .play,
        title: "Track",
        volume: volume,
        db: db,
        seconds: 3,
        total: 200,
        song: 0,
        playlistID: "pl",
        canSeek: true
    )
}

private func playing(title: String = "Track", song: Int = 0) -> PlayerStatus {
    PlayerStatus(
        etag: "e1",
        state: .play,
        title: title,
        seconds: 3,
        total: 200,
        song: song,
        playlistID: "pl",
        canSeek: true
    )
}

private func songs(_ count: Int) -> Playlist {
    Playlist(
        id: "pl",
        songs: (0..<count).map { index in
            QueueSong(id: index, title: "Track \(index)", artist: "A", album: "B", file: "f\(index)", seconds: 200)
        }
    )
}

private final class Hold: @unchecked Sendable {
    private let lock = NSLock()
    private var open = false

    func wait() async {
        while !Task.isCancelled {
            if isOpen() { return }
            try? await Task.sleep(nanoseconds: 15_000_000)
        }
    }

    private func isOpen() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return open
    }

    func release() {
        lock.lock()
        open = true
        lock.unlock()
    }
}

/// Stand-in player. Records every call and never opens a socket.
private final class ScriptedPlayer: BluOSClient, @unchecked Sendable {
    let hold = Hold()
    var blockStatusAfter = 1
    /// When set, the next shuffle, mute, or repeat write sleeps until the task is cancelled.
    var hangControl = false
    var statusResult: Result<PlayerStatus, Error> = .success(PlayerStatus())
    var playlistResult: Result<Playlist, Error> = .success(Playlist(id: "", songs: []))
    var browseResult: Result<BrowsePage, Error> = .success(BrowsePage())
    /// When set, every relative nudge returns this state.
    var nudgeReply: VolumeState?
    var nudgeDelay: Duration = .zero

    private let lock = NSLock()
    private var log: [String] = []
    private var nudgeLog: [Int] = []
    private var levelLog: [Int] = []
    private let readNames: Set<String> = ["status", "playlist", "browse", "sync", "presets", "data", "shares", "addForm"]

    func calls(_ name: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return log.filter { $0 == name }.count
    }

    func entries() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return log
    }

    var writes: [String] {
        lock.lock()
        defer { lock.unlock() }
        return log.filter { !readNames.contains($0) }
    }

    func status(timeout: Int?, etag: String?) async throws -> PlayerStatus {
        let n = record("status")
        let block = locked { blockStatusAfter }
        if n > block { await hold.wait() }
        return try locked { statusResult }.get()
    }

    func playlist() async throws -> Playlist {
        record("playlist")
        return try locked { playlistResult }.get()
    }

    func browse(key: String, query: String?) async throws -> BrowsePage {
        record("browse")
        return try locked { browseResult }.get()
    }

    func perform(_ path: String) async throws { record("perform") }
    func play(id: Int?) async throws { record("play") }
    func seek(_ seconds: Int) async throws { record("seek") }
    func pause(toggle: Bool) async throws { record("pause") }
    func stop() async throws { record("stop") }
    func skip() async throws { record("skip") }
    func back() async throws { record("back") }
    func setVolume(level: Int) async throws -> VolumeState {
        record("volume")
        locked { levelLog.append(level) }
        return VolumeState(level: level, db: "", mute: false, muteDB: "")
    }

    func dbNudges() -> [Int] {
        locked { nudgeLog }
    }

    func volumeLevels() -> [Int] {
        locked { levelLog }
    }

    func nudgeVolume(db: Int) async throws -> VolumeState {
        record("nudge")
        locked { nudgeLog.append(db) }
        if nudgeDelay > .zero {
            try await Task.sleep(for: nudgeDelay)
        }
        if let nudgeReply { return nudgeReply }
        return VolumeState(level: 40 + db, db: String(-40 + db), mute: false, muteDB: "")
    }
    func setMute(_ on: Bool) async throws -> VolumeState {
        record("mute")
        try await hangIfNeeded()
        return VolumeState(level: -1, db: "", mute: on, muteDB: "")
    }
    func setShuffle(_ on: Bool) async throws {
        record("shuffle")
        try await hangIfNeeded()
    }
    func setRepeat(_ mode: RepeatMode) async throws {
        record("repeat")
        try await hangIfNeeded()
    }

    private func hangIfNeeded() async throws {
        guard hangControl else { return }
        try await Task.sleep(nanoseconds: 30_000_000_000)
    }
    func deleteSong(id: Int) async throws { record("delete") }
    func clearQueue() async throws { record("clear") }
    func moveSong(from old: Int, to new: Int) async throws { record("move") }
    func sleep() async throws -> Int { record("sleep"); return 0 }
    func presets() async throws -> [Preset] { record("presets"); return [] }
    func playPreset(id: String) async throws { record("preset") }
    func savePlaylist(name: String) async throws -> Int { record("save"); return 0 }
    func deletePlaylist(name: String) async throws { record("delete") }
    func fetchData(_ pathOrURL: String) async throws -> Data { record("data"); return Data() }
    func syncStatus() async throws -> SyncStatus { record("sync"); return SyncStatus() }
    func addSlave(host: String, port: Int) async throws { record("addSlave") }
    func removeSlave(host: String, port: Int) async throws { record("removeSlave") }
    func networkShares() async throws -> NetworkSharePage {
        record("shares")
        return NetworkSharePage(shares: [], actionURL: "", submitName: "remove", submitValue: "Remove selected shares")
    }
    func addShareForm() async throws -> AddShareForm {
        record("addForm")
        return .fallback
    }
    func addShare(name: String, username: String, password: String, form: AddShareForm) async throws -> NetworkSharePage {
        record("addShare")
        return NetworkSharePage(shares: [], actionURL: "", submitName: "remove", submitValue: "Remove selected shares")
    }
    func removeShares(_ paths: [String], from page: NetworkSharePage) async throws -> NetworkSharePage {
        record("removeShares")
        return page
    }
    func reindex() async throws { record("reindex") }

    @discardableResult
    private func record(_ name: String) -> Int {
        locked {
            log.append(name)
            return log.filter { $0 == name }.count
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

private final class OfflineURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var code: URLError.Code = .notConnectedToInternet

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(Self.code))
    }

    override func stopLoading() {}
}
