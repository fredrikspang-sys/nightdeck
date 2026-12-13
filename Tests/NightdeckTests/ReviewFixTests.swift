import AppKit
import Foundation
import MediaPlayer
import Testing
@testable import Nightdeck
@testable import NightdeckCore

@Suite(.serialized)
@MainActor
struct ReviewFixTests {
    @Test func pauseRestoresVolumeOnlyAfterThePlayerIsQuiet() async throws {
        let snap = DefaultsSnap()
        defer { snap.restore() }
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("nd-fade-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        let model = AppModel()
        defer { model.endPreview() }
        model.sleepFadeEnabled = true
        model.sleepEndStop = false
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        #expect(await wait { model.connected && model.status.state == .play && model.status.volume == 40 })
        try await poke(mock, "sleep=1")
        #expect(await wait(seconds: 6) { model.status.sleepMinutes == 1 })
        try await poke(mock, "sleep=0")
        let fading = await wait(seconds: 8) { model.status.volume < 40 && model.status.state == .play }
        #expect(fading)
        guard fading else { return }
        let before = mock.loggedPaths().count
        model.togglePlayPause()
        let ordered = await wait(seconds: 4) {
            let lines = Array(mock.loggedPaths().dropFirst(before))
            guard let pauseAt = lines.firstIndex(where: { $0.contains("/Pause") }),
                  let restoreAt = lines.firstIndex(where: { volumeLevel($0) == 40 }) else { return false }
            return pauseAt < restoreAt
        }
        #expect(ordered, "paths: \(mock.loggedPaths().dropFirst(before).joined(separator: " "))")
    }

    @Test func leavingAFadePausesBeforeRestoringTheOldPlayer() async throws {
        let snap = DefaultsSnap()
        defer { snap.restore() }
        let logA = FileManager.default.temporaryDirectory.appendingPathComponent("nd-fade-a-\(UUID().uuidString).log")
        let logB = FileManager.default.temporaryDirectory.appendingPathComponent("nd-fade-b-\(UUID().uuidString).log")
        let primary = try await MockServer.launch(logURL: logA)
        defer {
            primary.stop()
            try? FileManager.default.removeItem(at: logA)
        }
        let secondary = try await MockServer.launch(logURL: logB)
        defer {
            secondary.stop()
            try? FileManager.default.removeItem(at: logB)
        }
        let model = AppModel()
        defer { model.endPreview() }
        model.sleepFadeEnabled = true
        model.sleepEndStop = false
        model.attachPreview(host: "127.0.0.1", port: primary.port)
        #expect(await wait { model.connected && model.status.volume == 40 })
        try await poke(primary, "sleep=1")
        #expect(await wait(seconds: 6) { model.status.sleepMinutes == 1 })
        try await poke(primary, "sleep=0")
        let fading = await wait(seconds: 8) { model.status.volume < 40 && model.status.state == .play }
        #expect(fading)
        guard fading else { return }
        let before = primary.loggedPaths().count
        model.setPlayer(host: "127.0.0.1", port: secondary.port)
        let ordered = await wait(seconds: 4) {
            let lines = Array(primary.loggedPaths().dropFirst(before))
            guard let pauseAt = lines.firstIndex(where: { $0.contains("/Pause") }),
                  let restoreAt = lines.firstIndex(where: { volumeLevel($0) == 40 }) else { return false }
            return pauseAt < restoreAt
        }
        #expect(ordered, "old player: \(primary.loggedPaths().dropFirst(before).joined(separator: " "))")
        let moved = await wait(seconds: 6) { model.port == secondary.port && model.connected }
        #expect(moved)
        #expect(!secondary.loggedPaths().contains { volumeLevel($0) == 40 })
    }

    @Test func pauseIsNotStuckBehindALargeAdd() async throws {
        let snap = DefaultsSnap()
        defer { snap.restore() }
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("nd-add-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL, environment: ["FAKE_LAT": "400"])
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        let model = AppModel()
        defer { model.endPreview() }
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        #expect(await wait { model.connected })
        let album = BrowseItem(type: "album", text: "alpha beta", browseKey: "ALB:1")
        model.addToQueue(album, now: false)
        let started = await wait { mock.loggedPaths().contains { $0.contains("ALB%3A1") } }
        #expect(started)
        guard started else { return }
        model.togglePlayPause()
        let paused = await wait(seconds: 1.5) { mock.loggedPaths().contains { $0.contains("/Pause") } }
        #expect(paused, "paths: \(mock.loggedPaths().joined(separator: " "))")
        let addsAtPause = mock.loggedPaths().filter { $0.hasPrefix("/Add") }.count
        try await Task.sleep(nanoseconds: 900_000_000)
        #expect(mock.loggedPaths().filter { $0.hasPrefix("/Add") }.count > addsAtPause)
    }

    @Test func coversAreKeyedByPlayerAndReloadAfterEviction() async throws {
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")
        let bytes = try #require(png)
        var loads = 0
        let first = await ArtCache.shared.image(host: "10.8.8.1", port: 11000, path: "/Artwork") { _ in
            loads += 1
            return bytes
        }
        let second = await ArtCache.shared.image(host: "10.8.8.2", port: 11000, path: "/Artwork") { _ in
            loads += 1
            return bytes
        }
        #expect(first != nil)
        #expect(second != nil)
        #expect(loads == 2)
        _ = await ArtCache.shared.image(host: "10.8.8.1", port: 11000, path: "/Artwork") { _ in
            loads += 1
            return bytes
        }
        #expect(loads == 2)
        ArtCache.shared.clear()
        _ = await ArtCache.shared.image(host: "10.8.8.1", port: 11000, path: "/Artwork") { _ in
            loads += 1
            return bytes
        }
        #expect(loads == 3)

        let swatch = NSImage(size: NSSize(width: 4, height: 4))
        ShownArt.shared.clear()
        func key(_ n: Int) -> String { ArtCache.key(host: "10.9.9.9", port: 11000, path: "/c\(n)") }
        for n in 0..<48 { ShownArt.shared.store(key(n), swatch) }
        #expect(ShownArt.shared.image(key(0)) != nil)
        ShownArt.shared.store(key(48), swatch)
        #expect(ShownArt.shared.image(key(0)) != nil)
        #expect(ShownArt.shared.image(key(1)) == nil)
        #expect(ShownArt.shared.loadID(host: "10.9.9.9", port: 11000, path: "/c1").hasSuffix("\u{0}"))
        #expect(!ShownArt.shared.loadID(host: "10.9.9.9", port: 11000, path: "/c0").hasSuffix("\u{0}"))
    }

    @Test func nowPlayingUpdatesWithoutTheMainWindow() async throws {
        let snap = DefaultsSnap()
        defer { snap.restore() }
        UserDefaults.standard.removeObject(forKey: "nightdeck.host")
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("nd-keys-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        let model = AppModel()
        defer { model.endPreview() }
        #expect(model.host.isEmpty)
        model.start()
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        let titled = await wait { model.connected && model.status.title == "Track 1" }
        #expect(titled)
        guard titled else { return }
        let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
        #expect(info?[MPMediaItemPropertyTitle] as? String == "Track 1")
        try await poke(mock, "state=pause")
        let paused = await wait { model.status.state == .pause }
        #expect(paused)
        let raw = MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate]
        let rate = (raw as? Double) ?? (raw as? NSNumber)?.doubleValue
        #expect(rate == 0)
    }
}

private func poke(_ mock: MockServer, _ query: String) async throws {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(mock.port)/_x?\(query)")!)
    request.timeoutInterval = 2
    _ = try await URLSession.shared.data(for: request)
}

private func volumeLevel(_ path: String) -> Int? {
    guard path.contains("/Volume"), let query = path.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
    for item in query.split(separator: "&") {
        let pair = item.split(separator: "=", maxSplits: 1)
        if pair.first == "level", let raw = pair.last, let number = Int(raw) { return number }
    }
    return nil
}

@MainActor
private func wait(seconds: Double = 4, _ ready: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(seconds)
    while Date() < deadline {
        if ready() { return true }
        try? await Task.sleep(nanoseconds: 40_000_000)
    }
    return ready()
}

private struct DefaultsSnap {
    let keys = ["nightdeck.host", "nightdeck.port", "nightdeck.manualPlayers"]
    let values: [String: Any]

    init() {
        let defaults = UserDefaults.standard
        var values: [String: Any] = [:]
        for key in keys {
            if let value = defaults.object(forKey: key) { values[key] = value }
        }
        self.values = values
    }

    func restore() {
        let defaults = UserDefaults.standard
        for key in keys {
            if let value = values[key] { defaults.set(value, forKey: key) }
            else { defaults.removeObject(forKey: key) }
        }
    }
}
