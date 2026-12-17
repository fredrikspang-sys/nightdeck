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
