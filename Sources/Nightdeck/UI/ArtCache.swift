import AppKit
import Foundation
import ImageIO

/// Bounded in-memory cover cache. Images are downscaled and never written to disk.
/// Keys include the player, so one path cannot show another player's cover.
@MainActor
final class ArtCache {
    static let shared = ArtCache()

    private let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        cache.totalCostLimit = 24_000_000
        return cache
    }()
    private var inflight: [String: Task<NSImage?, Never>] = [:]
    /// Bumped by `clear` so a load that started on the previous player is not stored.
    private var generation = 0

    static func key(host: String, port: Int, path: String) -> String {
        let path = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return "" }
        return "\(host):\(port)|\(path)"
    }

    func cached(host: String, port: Int, path: String) -> NSImage? {
        let key = Self.key(host: host, port: port, path: path)
        guard !key.isEmpty else { return nil }
        return cache.object(forKey: key as NSString)
    }

    /// Prefer the cache entry for this path so two views can show different covers
    /// without racing over `TransportUI.shared.cover`.
    func displayed(host: String, port: Int, path: String) -> NSImage? {
        if let hit = cached(host: host, port: port, path: path) { return hit }
        let raw = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let ui = TransportUI.shared
        return ui.coverPath == raw ? ui.cover : nil
    }

    func image(
        host: String,
        port: Int,
        path: String,
        loader: @MainActor @escaping (String) async -> Data?
    ) async -> NSImage? {
        let raw = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Self.key(host: host, port: port, path: raw)
        guard !key.isEmpty else { return nil }
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let existing = inflight[key] { return await existing.value }
        let ticket = generation
        let task = Task<NSImage?, Never> { @MainActor in
            guard let data = await loader(raw) else { return nil }
            guard !Task.isCancelled, ticket == self.generation else { return nil }
            let cg = await Task.detached(priority: .utility) { thumbnail(data) }.value
            guard let cg, !Task.isCancelled, ticket == self.generation else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        inflight[key] = task
        let image = await task.value
        if inflight[key] == task { inflight[key] = nil }
        guard let image, ticket == self.generation else { return nil }
        let cost = Int(image.size.width * image.size.height * 4)
        cache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
        return image
    }

    /// Drops every cover. A player change calls this so the next screen cannot reuse the last one.
    func clear() {
        generation += 1
        cache.removeAllObjects()
        for task in inflight.values { task.cancel() }
        inflight.removeAll()
    }
}

/// A few decoded images so SwiftUI can refresh without `@State` (that macro is not in the Command Line Tools).
/// Reads move a cover to the front of the line, and a missing image changes `loadID` so the tile fetches it again.
@MainActor
@Observable
final class ShownArt {
    static let shared = ShownArt()
    private var images: [String: NSImage] = [:]
    @ObservationIgnored private var order: [String] = []
    private let limit = 48

    func image(_ key: String) -> NSImage? {
        guard let image = images[key] else { return nil }
        if let index = order.firstIndex(of: key) {
            order.remove(at: index)
            order.append(key)
        }
        return image
    }

    /// Changes when this cover is evicted, so a tile that is still on screen loads it again.
    func loadID(host: String, port: Int, path: String) -> String {
        let key = ArtCache.key(host: host, port: port, path: path)
        guard !key.isEmpty else { return "" }
        return images[key] == nil ? key + "\u{0}" : key
    }

    func store(_ key: String, _ image: NSImage) {
        guard !key.isEmpty else { return }
        if let index = order.firstIndex(of: key) { order.remove(at: index) }
        order.append(key)
        images[key] = image
        while order.count > limit, let old = order.first {
            order.removeFirst()
            if old != key { images[old] = nil }
        }
    }

    func clear() {
        images.removeAll()
        order.removeAll()
    }
}

private nonisolated func thumbnail(_ data: Data) -> CGImage? {
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 480,
        kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}
