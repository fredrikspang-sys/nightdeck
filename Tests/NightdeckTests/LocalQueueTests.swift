import Foundation
import Testing
@testable import NightdeckCore

private let ours = "http://127.0.0.1:5000/tok1/a.flac"

/// Two existing files, a.mp3 and b.mp3.
private func twoFiles() throws -> [URL] {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return try ["a.mp3", "b.mp3"].map { name in
        let url = dir.appendingPathComponent(name)
        try Data().write(to: url)
        return url
    }
}

private func feed(_ q: inout LocalQueue, _ stream: String, song: Int = 3, pid: String = "10",
                  _ state: PlaybackState, secs: Int = 0, total: Int = 0, now: Date = Date()) -> LocalQueue.Step? {
    q.update(streamURL: stream, song: song, playlistID: pid, state: state, seconds: secs, total: total, now: now)
}

@Test func localQueueAddsAndStartsOnlyWhenIdle() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let a = dir.appendingPathComponent("a.mp3"), b = dir.appendingPathComponent("b.flac")
    try Data().write(to: a)
    try Data().write(to: b)

    var q = LocalQueue()
    let added_first = q.add([a, b])
    let first = try #require(added_first)
    #expect(q.url(first) == a)
    #expect(q.items.map(\.url) == [a, b])
    q.start(first)
    q.started(token: "tok1")
    #expect(q.add([b]) == nil)
    #expect(q.items.map(\.url) == [a, b, b])
    q.deactivate()
    let added_again = q.add([a])
    let again = try #require(added_again)
    #expect(q.items.count == 4)
    #expect(q.url(again) == a)
}

@Test func localQueueExpandsFoldersSortedByPath() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let sub = dir.appendingPathComponent("sub")
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    for name in ["b.mp3", "a.flac", "notes.txt", "sub/c.wav", ".hidden.mp3"] {
        try Data().write(to: dir.appendingPathComponent(name))
    }
    let files = LocalQueue.expand([dir])
    #expect(files.map(\.lastPathComponent) == ["a.flac", "b.mp3", "c.wav"])
}

@Test func localQueueAdvancesWhenATrackEnds() throws {
    var q = LocalQueue()
    let added_first = q.add(try twoFiles())
    let first = try #require(added_first)
    q.start(first)
    q.started(token: "tok1")
    // The old song is still reported before our stream starts.
    #expect(feed(&q, "", .play, secs: 50, total: 200) == nil)
    #expect(feed(&q, ours, .play, secs: 10, total: 100) == nil)
    #expect(feed(&q, ours, .play, secs: 99, total: 100) == nil)
    let next = try #require(feed(&q, ours, .stop, secs: 100, total: 100))
    #expect(next == .play(q.items.last!.id))
    #expect(q.current == q.items.last?.id)
    #expect(q.neighbor(1) == nil)
}

@Test func localQueueAdvancesWhenTheStreamDisappearsAtTheEnd() throws {
    var q = LocalQueue()
    let added_first = q.add(try twoFiles())
    let first = try #require(added_first)
    q.start(first)
    q.started(token: "tok1")
    #expect(feed(&q, ours, .stream, secs: 98, total: 100) == nil)
    let next = feed(&q, "", .stop, secs: 0, total: 0)
    #expect(next == .play(q.items.last!.id))
}

@Test func localQueueUserStopDoesNotAdvance() throws {
    var q = LocalQueue()
    let added_first = q.add(try twoFiles())
    let first = try #require(added_first)
    q.start(first)
    q.started(token: "tok1")
    #expect(feed(&q, ours, .play, secs: 20, total: 100) == nil)
    #expect(feed(&q, ours, .pause, secs: 20, total: 100) == nil)
    #expect(feed(&q, ours, .stop, secs: 20, total: 100) == nil)
    #expect(q.current == first)
    #expect(!q.isActive)
}

@Test func localQueueStopsWhenAForeignStreamTakesOver() throws {
    var q = LocalQueue()
    let added_first = q.add(try twoFiles())
    let first = try #require(added_first)
    q.start(first)
    q.started(token: "tok1")
    #expect(feed(&q, ours, .play, secs: 40, total: 100) == nil)
    // Another source starts playing in the middle of the local track.
    #expect(feed(&q, "http://radio.example/stream", song: 3, .play, secs: 0) == nil)
    #expect(!q.isActive)
    #expect(feed(&q, "", .stop, secs: 100, total: 100) == nil)

    q.start(first)
    q.started(token: "tok1")
    #expect(feed(&q, ours, .play, secs: 40, total: 100) == nil)
    // The user picks another song from the player's queue.
    #expect(feed(&q, "", song: 4, .pause, secs: 0) == nil)
    #expect(!q.isActive)
}

@Test func localQueueParsesStreamURL() {
    let xml = "<status etag=\"e\"><state>stream</state><streamUrl>http://127.0.0.1:5000/tok1/a.flac</streamUrl></status>"
    #expect(BluOSXML.parseStatus(xml)?.streamURL == "http://127.0.0.1:5000/tok1/a.flac")
}

@Test func localQueueHighlightsOnlyWhileLocalTrackIsCurrent() throws {
    var q = LocalQueue()
    let added_first = q.add(try twoFiles())
    let first = try #require(added_first)
    #expect(q.highlighted == nil)
    q.start(first)
    #expect(q.highlighted == first)
    q.started(token: "tok1")
    #expect(q.highlighted == first)
    #expect(feed(&q, ours, .play, secs: 20, total: 100) == nil)
    #expect(q.highlighted == first)
    #expect(feed(&q, ours, .pause, secs: 20, total: 100) == nil)
    #expect(q.highlighted == first)
    // Another source takes over: the local row is no longer marked.
    #expect(feed(&q, "http://radio.example/stream", .play, secs: 0) == nil)
    #expect(q.highlighted == nil)

    q.start(first)
    q.started(token: "tok1")
    #expect(feed(&q, ours, .play, secs: 20, total: 100) == nil)
    #expect(feed(&q, ours, .stop, secs: 20, total: 100) == nil)
    #expect(q.highlighted == nil)
}

@Test func localQueueTitleFallsBackToFileNameForNADLocalStream() throws {
    // /Status from the NAD while playing a local WAV: state stream, no title or name.
    let xml = "<status etag=\"e\"><secs>196</secs><service>http</service><state>stream</state>"
        + "<streamFormat>WAV 16/48</streamFormat>"
        + "<streamUrl>http://192.168.1.50:53715/cf8ace743f234d1f9675d9ccbc27a547/Local%20Song%2001.wav</streamUrl>"
        + "<totlen>226</totlen></status>"
    let status = try #require(BluOSXML.parseStatus(xml))
    #expect(status.title.isEmpty)

    var q = LocalQueue()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let wav = dir.appendingPathComponent("Local Song 01.wav")
    try Data().write(to: wav)
    let added = q.add([wav])
    let id = try #require(added)
    q.start(id)
    #expect(q.highlightedTitle == "Local Song 01")
    q.started(token: "cf8ace743f234d1f9675d9ccbc27a547")
    #expect(feed(&q, status.streamURL, .stream, secs: 196, total: 226) == nil)
    #expect(q.highlighted == id)
    #expect(q.highlightedTitle == "Local Song 01")
    #expect(feed(&q, status.streamURL, .pause, secs: 196, total: 226) == nil)
    #expect(q.highlightedTitle == "Local Song 01")
    // Another source takes over: no local title any more.
    #expect(feed(&q, "http://radio.example/stream", .stream, secs: 0) == nil)
    #expect(q.highlightedTitle == nil)
}

/// Local queue of three files, first one started and seen playing by the player.
private func threePlaying() throws -> (LocalQueue, [UUID]) {
    let files = try twoFiles()
    var q = LocalQueue()
    _ = q.add(files + [files[0]])
    let ids = q.items.map(\.id)
    q.start(ids[0])
    q.started(token: "tok1")
    return (q, ids)
}

@Test func localQueueAdvancesWhenThePlayerJumpsToItsOwnQueueAtTheEnd() throws {
    var (q, ids) = try threePlaying()
    let t0 = Date()
    #expect(feed(&q, ours, .stream, secs: 222, total: 226, now: t0) == nil)
    // BluOS never reports stop; it goes straight to the next YouTube Music track in its queue.
    #expect(feed(&q, "", song: 1, pid: "1500", .stream, secs: 1, total: 200, now: t0.addingTimeInterval(4)) == .play(ids[1]))
    #expect(q.current == ids[1])
}

@Test func localQueueProjectsThePositionWhenStatusWasQuiet() throws {
    var (q, ids) = try threePlaying()
    let t0 = Date()
    #expect(feed(&q, ours, .stream, secs: 200, total: 226, now: t0) == nil)
    // Last report was 26 s before the end, but 24 s passed before the player moved on.
    #expect(feed(&q, "", song: 1, .play, secs: 0, now: t0.addingTimeInterval(24)) == .play(ids[1]))
}

@Test func localQueueManualSwitchNearTheEndDoesNotHijack() throws {
    var (q, ids) = try threePlaying()
    let t0 = Date()
    #expect(feed(&q, ours, .stream, secs: 223, total: 226, now: t0) == nil)
    // The user starts a YouTube track from Nightdeck, which stops following the local queue.
    q.deactivate()
    #expect(feed(&q, "", song: 1, .stream, secs: 0, now: t0.addingTimeInterval(2)) == nil)
    #expect(!q.isActive)
    #expect(q.current == ids[0])
}

@Test func localQueueForeignSourceMidTrackDoesNotAdvance() throws {
    var (q, _) = try threePlaying()
    let t0 = Date()
    #expect(feed(&q, ours, .stream, secs: 100, total: 226, now: t0) == nil)
    #expect(feed(&q, "http://radio.example/stream", .stream, secs: 0, now: t0.addingTimeInterval(1)) == nil)
    #expect(!q.isActive)
}

@Test func localQueueStopsThePlayerAfterTheLastTrackWhenItMovedOn() throws {
    var (q, ids) = try threePlaying()
    q.start(ids[2])
    q.started(token: "tok1")
    let t0 = Date()
    #expect(feed(&q, ours, .stream, secs: 224, total: 226, now: t0) == nil)
    #expect(feed(&q, "", song: 1, .stream, secs: 0, now: t0.addingTimeInterval(2)) == .stop)
    #expect(!q.isActive)

    // If the player stopped by itself after the last track, nothing to do.
    q.start(ids[2])
    q.started(token: "tok1")
    #expect(feed(&q, ours, .stream, secs: 224, total: 226, now: t0) == nil)
    #expect(feed(&q, ours, .stop, secs: 226, total: 226, now: t0.addingTimeInterval(2)) == nil)
}
