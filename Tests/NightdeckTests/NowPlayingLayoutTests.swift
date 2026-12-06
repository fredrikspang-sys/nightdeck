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
        #expect(subtitle.height <= 48, "subtitle height \(subtitle.height)")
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
