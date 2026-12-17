import Foundation
import Testing
@testable import NightdeckCore

private func fetch(_ url: String, range: String? = nil) async throws -> (Int, [String: String], Data) {
    var request = URLRequest(url: URL(string: url)!)
    if let range { request.setValue(range, forHTTPHeaderField: "Range") }
    let (data, response) = try await URLSession.shared.data(for: request)
    let http = response as! HTTPURLResponse
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields { headers["\(key)".lowercased()] = "\(value)" }
    return (http.statusCode, headers, data)
}

@Test func localFileServerServesFileRangesAndRejectsWrongToken() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let bytes = Data((0..<1000).map { UInt8($0 % 251) })
    let file = dir.appendingPathComponent("Song & Test.flac")
    try bytes.write(to: file)

    let server = LocalFileServer()
    let served = try await server.serve(file, on: "127.0.0.1")
    defer { server.stop() }
    let base = "http://127.0.0.1:\(served.port)/\(served.token)/"

    let (status, headers, body) = try await fetch(base + "Song%20%26%20Test.flac")
    #expect(status == 200)
    #expect(headers["content-type"] == "audio/flac")
    #expect(headers["content-length"] == "1000")
    #expect(body == bytes)

    let (rangeStatus, rangeHeaders, rangeBody) = try await fetch(base + "x.flac", range: "bytes=100-199")
    #expect(rangeStatus == 206)
    #expect(rangeHeaders["content-range"] == "bytes 100-199/1000")
    #expect(rangeHeaders["content-length"] == "100")
    #expect(rangeBody == bytes[100..<200])

    let (openStatus, openHeaders, openBody) = try await fetch(base + "x.flac", range: "bytes=990-")
    #expect(openStatus == 206)
    #expect(openHeaders["content-range"] == "bytes 990-999/1000")
    #expect(openBody == bytes[990..<1000])

    let (badStatus, _, _) = try await fetch("http://127.0.0.1:\(served.port)/wrongtoken/x.flac")
    #expect(badStatus == 404)

    // Replacing the file replaces the token.
    let mp3 = dir.appendingPathComponent("other.mp3")
    try bytes.write(to: mp3)
    let second = try await server.serve(mp3, on: "127.0.0.1")
    #expect(second.token != served.token)
    let (oldStatus, _, _) = try await fetch(base + "x.flac")
    #expect(oldStatus == 404)
    let (newStatus, newHeaders, _) = try await fetch("http://127.0.0.1:\(second.port)/\(second.token)/other.mp3")
    #expect(newStatus == 200)
    #expect(newHeaders["content-type"] == "audio/mpeg")
}

@Test func localFilePlayPathEncodesTheFileURL() {
    let served = LocalFileServer.Served(address: "127.0.0.1", port: 5000, token: "abc", name: "Song & Test.flac")
    #expect(served.playPath == "/Play?url=http%3A%2F%2F127.0.0.1%3A5000%2Fabc%2FSong%2520%2526%2520Test.flac")
}

@Test func localAddressReachesLoopback() {
    #expect(LocalAddress.reaching("127.0.0.1") == "127.0.0.1")
}

@Test func localFileServerHandlesHeadSuffixRange416AndConcurrentRequests() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let bytes = Data((0..<1000).map { UInt8($0 % 251) })
    let file = dir.appendingPathComponent("a.wav")
    try bytes.write(to: file)
    let server = LocalFileServer()
    let served = try await server.serve(file, on: "127.0.0.1")
    defer { server.stop() }
    let url = "http://127.0.0.1:\(served.port)/\(served.token)/a.wav"

    var head = URLRequest(url: URL(string: url)!)
    head.httpMethod = "HEAD"
    let (headData, headResponse) = try await URLSession.shared.data(for: head)
    let headHTTP = headResponse as! HTTPURLResponse
    #expect(headHTTP.statusCode == 200)
    #expect(headHTTP.value(forHTTPHeaderField: "Content-Length") == "1000")
    #expect(headHTTP.value(forHTTPHeaderField: "Accept-Ranges") == "bytes")
    #expect(headData.isEmpty)

    let (suffixStatus, suffixHeaders, suffixBody) = try await fetch(url, range: "bytes=-100")
    #expect(suffixStatus == 206)
    #expect(suffixHeaders["content-range"] == "bytes 900-999/1000")
    #expect(suffixBody == bytes[900..<1000])

    let (badStatus, badHeaders, _) = try await fetch(url, range: "bytes=1000-")
    #expect(badStatus == 416)
    #expect(badHeaders["content-range"] == "bytes */1000")

    // A seek opens a new range request while the first stream is still open.
    async let whole = fetch(url)
    async let part = fetch(url, range: "bytes=500-")
    async let tail = fetch(url, range: "bytes=10-19")
    let results = try await [whole, part, tail]
    #expect(results[0].2 == bytes)
    #expect(results[1].2 == bytes[500..<1000])
    #expect(results[2].2 == bytes[10..<20])
}

private func le32(_ v: Int) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }) }
private func chunk(_ id: String, _ body: Data) -> Data {
    Data(id.utf8) + le32(body.count) + body + (body.count % 2 == 1 ? Data([0]) : Data())
}

@Test func localFileServerTrimsChunksAfterWAVData() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let pcm = Data((0..<5000).map { UInt8($0 % 251) })
    let body = Data("WAVE".utf8) + chunk("fmt ", Data(repeating: 1, count: 16)) + chunk("LIST", Data("INFOx".utf8))
        + chunk("data", pcm) + chunk("C2PA", Data(repeating: 7, count: 300))
    let wav = Data("RIFF".utf8) + le32(body.count) + body
    let file = dir.appendingPathComponent("t.wav")
    try wav.write(to: file)
    let end = wav.count - 308

    let server = LocalFileServer()
    let served = try await server.serve(file, on: "127.0.0.1")
    defer { server.stop() }
    let url = "http://127.0.0.1:\(served.port)/\(served.token)/t.wav"
    var expected = wav.prefix(end)
    expected.replaceSubrange(4..<8, with: le32(end - 8))

    let (status, headers, full) = try await fetch(url)
    #expect(status == 200)
    #expect(headers["content-length"] == "\(end)")
    #expect(full == expected)
    #expect(full.suffix(pcm.count) == pcm)

    let (s1, h1, r1) = try await fetch(url, range: "bytes=2-9")
    #expect(s1 == 206)
    #expect(h1["content-range"] == "bytes 2-9/\(end)")
    #expect(r1 == expected[2..<10])

    let (s2, _, r2) = try await fetch(url, range: "bytes=6-")
    #expect(s2 == 206)
    #expect(r2 == expected[6...])

    let (s3, h3, r3) = try await fetch(url, range: "bytes=\(end - 10)-\(end + 100)")
    #expect(s3 == 206)
    #expect(h3["content-range"] == "bytes \(end - 10)-\(end - 1)/\(end)")
    #expect(r3 == expected.suffix(10))

    let (s4, h4, _) = try await fetch(url, range: "bytes=\(end)-")
    #expect(s4 == 416)
    #expect(h4["content-range"] == "bytes */\(end)")

    var head = URLRequest(url: URL(string: url)!)
    head.httpMethod = "HEAD"
    let (_, headResponse) = try await URLSession.shared.data(for: head)
    #expect((headResponse as! HTTPURLResponse).value(forHTTPHeaderField: "Content-Length") == "\(end)")

    // The file on disk is untouched.
    #expect(try Data(contentsOf: file) == wav)

    // A WAV whose data chunk ends the file is served unchanged.
    let plainBody = Data("WAVE".utf8) + chunk("fmt ", Data(repeating: 1, count: 16)) + chunk("data", pcm)
    let plain = Data("RIFF".utf8) + le32(plainBody.count) + plainBody
    let plainFile = dir.appendingPathComponent("p.wav")
    try plain.write(to: plainFile)
    let again = try await server.serve(plainFile, on: "127.0.0.1")
    let (_, _, plainServed) = try await fetch("http://127.0.0.1:\(again.port)/\(again.token)/p.wav")
    #expect(plainServed == plain)
}

@Test func localFileServerTrimsTrailingChunkFromGeneratedWAV() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    // Same layout as a WAV with a C2PA chunk after the audio: fmt, LIST, data, C2PA.
    let pcm = Data((0..<20000).map { UInt8($0 % 251) })
    let body = Data("WAVE".utf8) + chunk("fmt ", Data(repeating: 1, count: 16)) + chunk("LIST", Data(repeating: 2, count: 120))
        + chunk("data", pcm) + chunk("C2PA", Data(repeating: 7, count: 13641))
    let original = Data("RIFF".utf8) + le32(body.count) + body
    let file = dir.appendingPathComponent("Local Song 01.wav")
    try original.write(to: file)
    let server = LocalFileServer()
    let served = try await server.serve(file, on: "127.0.0.1")
    defer { server.stop() }
    let (status, headers, servedBody) = try await fetch("http://127.0.0.1:\(served.port)/\(served.token)/a.wav")
    #expect(status == 200)
    let trimmed = original.count - servedBody.count
    #expect(trimmed > 0)
    #expect(headers["content-length"] == "\(servedBody.count)")
    let riff = servedBody[4..<8].enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
    #expect(riff == servedBody.count - 8)
    #expect(servedBody[8...] == original[8..<servedBody.count])
    #expect(try Data(contentsOf: file) == original)
}
