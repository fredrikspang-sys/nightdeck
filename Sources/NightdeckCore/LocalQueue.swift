import Foundation

public struct LocalQueueItem: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var url: URL
}

/// Nightdeck's own queue of local files. Pure logic; AppModel serves and plays.
public struct LocalQueue: Equatable, Sendable {
    public var items: [LocalQueueItem] = []
    /// The row last started.
    public var current: UUID?
    /// A row was started and the player has not taken over or moved on yet.
    var starting = false
    /// Token of the file being served. Empty when no local file is active.
    public var token = ""
    /// The player has reported our token since it was started.
    var seen = false
    /// The player's song and playlist id when our token was first seen.
    var mark: [String] = []
    /// Last position and length reported while our token played.
    var seconds = 0
    var total = 0
    /// When the last playing report of our token arrived.
    var reportedAt = Date.distantPast
    /// True while the last report of our token was playing, so the position can be projected.
    var playing = false

    public init() {}

    public var isActive: Bool { !token.isEmpty }

    /// The row to highlight: the current local track while it is starting, playing or paused.
    /// Nil once it stopped or another source took over the player.
    public var highlighted: UUID? { isActive || starting ? current : nil }

    /// Display name of the highlighted local track: its file name without extension.
    public var highlightedTitle: String? {
        url(highlighted)?.deletingPathExtension().lastPathComponent
    }

    static let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "alac", "wav", "aif", "aiff", "aifc", "ogg", "oga"]

    /// Files as they are, folders as their audio files sorted by path.
    public static func expand(_ urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return [] }
            guard isDir.boolValue else { return [url] }
            let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])?
                .compactMap { $0 as? URL } ?? []
            return all.filter { audioExtensions.contains($0.pathExtension.lowercased()) }
                .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        }
    }

    /// Append files. Returns the row to start when nothing local is active.
    public mutating func add(_ urls: [URL]) -> UUID? {
        let added = Self.expand(urls).map { LocalQueueItem(url: $0) }
        guard let first = added.first else { return nil }
        items += added
        return isActive ? nil : first.id
    }

    public func url(_ id: UUID?) -> URL? {
        items.first { $0.id == id }?.url
    }

    /// Mark a row as started. The token is set once the file is served.
    public mutating func start(_ id: UUID) {
        current = id
        starting = true
        token = ""
        seen = false
        seconds = 0
        total = 0
        playing = false
    }

    public mutating func started(token: String) {
        self.token = token
        starting = false
    }

    /// Stop following the player.
    public mutating func deactivate() {
        token = ""
        starting = false
        seen = false
    }

    /// Previous (-1) or next (+1) row while a local file is active.
    public func neighbor(_ delta: Int) -> UUID? {
        guard isActive, let i = items.firstIndex(where: { $0.id == current }), items.indices.contains(i + delta) else { return nil }
        return items[i + delta].id
    }

    public mutating func remove(_ ids: Set<UUID>) {
        items.removeAll { ids.contains($0.id) }
        if let current, ids.contains(current) {
            self.current = nil
            deactivate()
        }
    }

    public mutating func clear() {
        items = []
        current = nil
        deactivate()
    }

    /// What to do after a status report.
    public enum Step: Equatable, Sendable {
        case play(UUID)
        case stop
    }

    /// Feed each player status. Returns what to do next, if the local track ended.
    public mutating func update(streamURL: String, song: Int, playlistID: String, state: PlaybackState,
                                seconds: Int, total: Int, now: Date = Date()) -> Step? {
        guard isActive else { return nil }
        let ids = [String(song), playlistID]
        if streamURL.contains("/" + token + "/") {
            if !seen { mark = ids }
            seen = true
            playing = state.isPlaying
            if state.isPlaying {
                self.seconds = seconds
                self.total = total
                reportedAt = now
            } else if state == .stop {
                if ended(seconds: seconds) { return advance(playerMovedOn: false) }
                deactivate()
            }
            return nil
        }
        // Before our stream shows up, the player still reports what played before.
        guard seen else { return nil }
        // The player left our stream. Near the end, it finished the track and moved on to its own queue.
        if nearEnd(now: now) { return advance(playerMovedOn: state != .stop) }
        if state.isPlaying || state == .connecting || ids != mark {
            deactivate()
            return nil
        }
        if state == .stop {
            if ended(seconds: self.seconds) { return advance(playerMovedOn: false) }
            deactivate()
        }
        return nil
    }

    /// The projected position of our track is within 5 s of its end.
    private func nearEnd(now: Date) -> Bool {
        guard total > 0 else { return false }
        let projected = Double(seconds) + (playing ? max(0, now.timeIntervalSince(reportedAt)) : 0)
        return projected >= Double(total - 5)
    }

    /// Stopped at the end. A stop earlier in the track is the user stopping.
    private func ended(seconds: Int) -> Bool {
        total > 0 ? seconds >= total - 3 : self.seconds > 0 && seconds >= self.seconds - 3
    }

    /// Next local row. After the last one, stop the player if it moved on to its own queue.
    private mutating func advance(playerMovedOn: Bool) -> Step? {
        guard let i = items.firstIndex(where: { $0.id == current }), items.indices.contains(i + 1) else {
            deactivate()
            return playerMovedOn ? .stop : nil
        }
        let next = items[i + 1].id
        start(next)
        return .play(next)
    }
}
