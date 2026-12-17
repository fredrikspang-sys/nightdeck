import Foundation
import Network

/// Serves one local audio file over HTTP so the BluOS player can fetch it with /Play?url=.
public final class LocalFileServer: @unchecked Sendable {
    public static let shared = LocalFileServer()

    private let queue = DispatchQueue(label: "nightdeck.fileserver")
    private var listener: NWListener?
    private var file: URL?
    private var token = ""
    private var address = ""

    public init() {}

    public struct Served: Sendable, Equatable {
        public var address: String
        public var port: UInt16
        public var token: String
        public var name: String
        /// Path for the player: GET /Play?url=<this, encoded>
        public var playPath: String {
            let url = "http://\(address):\(port)/\(token)/" + BluOSURL.queryEncode(name)
            return "/Play?url=" + BluOSURL.queryEncode(url)
        }
    }

    /// Serve a file on an address, replacing any previously served file with a new token.
    public func serve(_ file: URL, on address: String) async throws -> Served {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                if let listener = self.listener, self.address == address, let port = listener.port {
                    self.file = file
                    self.token = token
                    continuation.resume(returning: Served(address: address, port: port.rawValue, token: token, name: file.lastPathComponent))
                    return
                }
                self.listener?.cancel()
                self.listener = nil
                do {
                    let params = NWParameters.tcp
                    params.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(address), port: .any)
                    let listener = try NWListener(using: params)
                    listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
                    listener.stateUpdateHandler = { [weak self] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            guard let port = listener.port else { return }
                            listener.stateUpdateHandler = nil
                            self.listener = listener
                            self.file = file
                            self.token = token
                            self.address = address
                            continuation.resume(returning: Served(address: address, port: port.rawValue, token: token, name: file.lastPathComponent))
                        case .failed(let error):
                            listener.cancel()
                            continuation.resume(throwing: error)
                        default:
                            break
                        }
                    }
                    listener.start(queue: self.queue)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func stop() {
        queue.async {
            self.listener?.cancel()
            self.listener = nil
            self.file = nil
            self.token = ""
        }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                self.respond(connection, head: String(decoding: buffer[..<end.lowerBound], as: UTF8.self))
            } else if done || error != nil || buffer.count > 65_536 {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func respond(_ connection: NWConnection, head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ")
        let path = parts.count >= 2 ? String(parts[1]).removingPercentEncoding ?? "" : ""
        let segments = path.split(separator: "/", maxSplits: 1)
        guard parts.count >= 3, parts[0] == "GET" || parts[0] == "HEAD",
              segments.count == 2, String(segments[0]) == token, let file,
              var size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? nil
        else {
            return send(connection, header: "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        }
        // A WAV with chunks after data (such as C2PA) is served cut off after data.
        let trimmed = Self.wavEnd(of: file, size: size)
        if let trimmed { size = trimmed }
        var start = 0
        var end = size - 1
        var partial = false
        if let range = lines.dropFirst().first(where: { $0.lowercased().hasPrefix("range:") }),
           let spec = range.split(separator: "=", maxSplits: 1).last, range.contains("bytes=") {
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
            if bounds.count == 2 {
                if let first = bounds[0] {
                    start = first
                    if let last = bounds[1] { end = min(last, size - 1) }
                } else if let suffix = bounds[1] {
                    start = max(size - suffix, 0)
                }
                partial = true
            }
        }
        guard start <= end, start < size else {
            return send(connection, header: "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(size)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        }
        let length = end - start + 1
        var header = partial ? "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(start)-\(end)/\(size)\r\n" : "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(Self.contentType(for: file))\r\nAccept-Ranges: bytes\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n"
        guard parts[0] == "GET", let handle = try? FileHandle(forReadingFrom: file) else {
            return send(connection, header: header)
        }
        try? handle.seek(toOffset: UInt64(start))
        sendFile(connection, handle: handle, offset: start, remaining: length, first: Data(header.utf8),
                 riffSize: trimmed.map { UInt32($0 - 8) })
    }

    /// End of the data chunk when a RIFF/WAVE file has more chunks after it, else nil.
    static func wavEnd(of file: URL, size: Int) -> Int? {
        guard size >= 44, let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        func read(_ offset: Int, _ count: Int) -> [UInt8]? {
            guard (try? handle.seek(toOffset: UInt64(offset))) != nil,
                  let data = try? handle.read(upToCount: count), data.count == count else { return nil }
            return [UInt8](data)
        }
        func le32(_ b: [UInt8], _ i: Int) -> UInt32 {
            UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
        }
        guard let head = read(0, 12), Array(head[0..<4]) == Array("RIFF".utf8), Array(head[8..<12]) == Array("WAVE".utf8),
              le32(head, 4) != .max else { return nil }
        var offset = 12
        while offset + 8 <= size {
            guard let chunk = read(offset, 8) else { return nil }
            let length = le32(chunk, 4)
            guard length != .max else { return nil }
            let dataStart = offset + 8
            if Array(chunk[0..<4]) == Array("data".utf8) {
                let end = min(size, dataStart + Int(length))
                return end < size && end >= 44 ? end : nil
            }
            offset = dataStart + Int(length) + Int(length & 1)
        }
        return nil
    }

    private func send(_ connection: NWConnection, header: String) {
        connection.send(content: Data(header.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    private func sendFile(_ connection: NWConnection, handle: FileHandle, offset: Int, remaining: Int, first: Data?,
                          riffSize: UInt32?) {
        var chunk = first ?? Data()
        if remaining > 0 {
            var body = (try? handle.read(upToCount: min(remaining, 262_144))) ?? Data()
            // The RIFF size counts only the bytes that are served.
            if let riffSize {
                let lo = max(offset, 4), hi = min(offset + body.count, 8)
                for i in lo..<max(lo, hi) {
                    body[body.startIndex + i - offset] = UInt8(truncatingIfNeeded: riffSize >> (8 * (i - 4)))
                }
            }
            chunk.append(body)
        }
        let sent = chunk.count - (first?.count ?? 0)
        let left = remaining - sent
        let finished = left <= 0 || (sent == 0 && first == nil)
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            if finished || error != nil {
                try? handle.close()
                connection.cancel()
            } else {
                self?.sendFile(connection, handle: handle, offset: offset + sent, remaining: left, first: nil, riffSize: riffSize)
            }
        })
    }

    static func contentType(for file: URL) -> String {
        switch file.pathExtension.lowercased() {
        case "mp3": "audio/mpeg"
        case "flac": "audio/flac"
        case "m4a", "alac", "mp4": "audio/mp4"
        case "aac": "audio/aac"
        case "wav": "audio/wav"
        case "aif", "aiff", "aifc": "audio/aiff"
        case "ogg", "oga": "audio/ogg"
        default: "application/octet-stream"
        }
    }
}

public enum LocalAddress {
    /// The Mac's IPv4 address on the interface that routes to the host.
    public static func reaching(_ host: String) -> String? {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "9", &hints, &info) == 0, let info else { return nil }
        defer { freeaddrinfo(info) }
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else { return nil }
        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &local) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard ok == 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        var addr = local.sin_addr
        guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buffer)
    }
}
