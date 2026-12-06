import AppKit
import Foundation
import ImageIO

/// Bounded in-memory cover cache. Images are downscaled and never written to disk.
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

    func cached(_ path: String) -> NSImage? {
        let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        return cache.object(forKey: key as NSString)
    }

    /// Prefer the cache entry for this path so two views can show different covers
    /// without racing over `TransportUI.shared.cover`.
    func displayed(_ path: String) -> NSImage? {
        if let hit = cached(path) { return hit }
        let ui = TransportUI.shared
        return ui.coverPath == path ? ui.cover : nil
    }

    func image(for path: String, loader: @MainActor @escaping (String) async -> Data?) async -> NSImage? {
        let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let existing = inflight[key] { return await existing.value }
        let task = Task<NSImage?, Never> { @MainActor in
            guard let data = await loader(key) else { return nil }
            let cg = await Task.detached(priority: .utility) { thumbnail(data) }.value
            guard let cg else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        inflight[key] = task
        let image = await task.value
        inflight[key] = nil
        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            cache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
        }
        return image
    }
}

/// A few decoded images so SwiftUI can refresh without `@State` (that macro is not in the Command Line Tools).
@MainActor
@Observable
final class ShownArt {
    static let shared = ShownArt()
    private var images: [String: NSImage] = [:]
    private var order: [String] = []

    func image(_ path: String) -> NSImage? {
        images[path.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    func store(_ path: String, _ image: NSImage) {
        let key = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        if images[key] == nil { order.append(key) }
        images[key] = image
        while order.count > 48, let old = order.first {
            order.removeFirst()
            if old != key { images[old] = nil }
        }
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
