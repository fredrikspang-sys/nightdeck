import AppKit
import SwiftUI
import Testing
@testable import Nightdeck

@Suite(.serialized)
@MainActor
struct MenuBarLayoutTests {
    @Test func longStringsStayInsideTheShorterMenuBar() async throws {
        let snap = MenuDefaultsSnap()
        defer { snap.restore() }
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nightdeck-menu-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        try await stageLongNowPlaying(port: mock.port)

        let model = AppModel()
        defer { model.endPreview() }
        let ui = TransportUI.shared
        ui.adjustingVolume = false
        ui.seeking = false
        ui.volume = 0
        PlayerPickerUI.shared.menuOpen = false
        model.attachPreview(host: "127.0.0.1", port: mock.port)

        let ready = await waitUntil {
            model.connected
                && model.status.title.hasPrefix("The First Patashnik")
                && model.playerMenuTitle == "BluOS - 3B6B"
                && model.groupCaption.contains("Kitchen.local")
                && model.status.volume == 40
        }
        #expect(ready)

        _ = NSApplication.shared
        PlayerPickerUI.shared.menuOpen = false
        let host = NSHostingView(rootView: MenuBarView().environment(model).preferredColorScheme(.dark))
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        for _ in 0..<5 {
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        let fit = host.fittingSize
        host.frame = NSRect(origin: .zero, size: fit)
        window.setContentSize(fit)
        window.orderFrontRegardless()
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        try await Task.sleep(nanoseconds: 80_000_000)
        _ = await waitUntil { TransportUI.shared.cover != nil }

        // Packed popover: cover above buttons, fader beside them, full-width seek underneath.
        #expect(fit.width == MenuBarForm.width)
        #expect(fit.width >= 110 && fit.width <= 140, "width \(fit.width)")
        #expect(fit.height < 190, "height \(fit.height) should stay compact")
        #expect(fit.height > 140, "height \(fit.height)")

        let tips = exposedLabels(in: host)
        #expect(!tips.contains("Stop"), "Stop is still in the menu bar \(tips)")
        #expect(tips.contains(where: { $0.hasPrefix("Volume") }), "tips \(tips)")
        #expect(tips.contains("Seek"), "tips \(tips)")
        let shown = visibleText(in: host)
        #expect(!shown.contains(where: { $0.contains("Kitchen.local") }), "group line still visible \(shown)")
        #expect(!shown.contains(where: { $0.contains("BluOS - 3B6B") }), "player name still visible \(shown)")
        #expect(!shown.contains(where: { $0 == "Open Nightdeck" }), "Open Nightdeck row still visible \(shown)")

        let titleFields = titleLabels(in: host)
        #expect(titleFields.count == 2, "one-way marquee needs two copies of the title \(titleFields.count)")
        if let lead = titleFields.first {
            let slot = lead.superview?.superview?.convert(lead.superview?.superview?.bounds ?? .zero, to: host) ?? .zero
            #expect(lead.frame.width > slot.width + 20, "title \(lead.frame.width) should overflow its slot \(slot.width)")
            #expect(titleFields.contains(where: { !$0.isHidden && $0 !== lead }), "second title copy should be visible for the loop")
            let copies = titleFields.filter { !$0.isHidden }.sorted { $0.frame.minX < $1.frame.minX }
            if copies.count == 2 {
                let gap = copies[1].frame.minX - copies[0].frame.maxX
                #expect(abs(gap - MenuBarForm.marqueeGap) < 4, "loop gap \(gap) should be about \(MenuBarForm.marqueeGap)")
            }
            try await Task.sleep(nanoseconds: 250_000_000)
            if let scroller = lead.superview {
                let origin = scroller.convert(NSPoint(x: 0, y: 0), to: scroller.superview)
                #expect(origin.x < -1, "marquee should have started scrolling, origin \(origin)")
                let slot = scroller.superview?.bounds.width ?? 0
                #expect(slot > 1 && slot < lead.frame.width, "title should clip to the slot \(slot), text \(lead.frame.width)")
            }
        }

        let faders = findAll(VolumeHitView.self, in: host)
        #expect(faders.count == 1)
        let fader = try #require(faders.first)
        #expect(fader.axis == .vertical)
        #expect(fader.bounds.height > fader.bounds.width)
        #expect(fader.bounds.height >= 100, "volume should span the cover and buttons \(fader.bounds.height)")
        #expect(fader.bounds.height <= MenuBarForm.cover + 26 + 8, "fader should end above the seek bar \(fader.bounds.height)")

        let seekers = findAll(SeekHitView.self, in: host)
        #expect(seekers.count == 1)
        let seek = try #require(seekers.first)
        #expect(abs(seek.bounds.height - SeekForm.hitHeight) < 0.5, "seek hit height \(seek.bounds.height)")
        #expect(seek.bounds.width > seek.bounds.height)
        #expect(seek.bounds.width > MenuBarForm.width * 0.85, "seek should span the full width \(seek.bounds.width)")

        let frames = contentFrames(in: host)
        #expect(frames.count >= 4)
        let minX = frames.map(\.minX).min() ?? -1
        let maxX = frames.map(\.maxX).max() ?? 9_999
        #expect(minX >= MenuBarForm.pad - 1, "leading inset \(minX)")
        #expect(maxX <= MenuBarForm.width - MenuBarForm.pad + 1, "trailing edge \(maxX)")
        for frame in frames {
            #expect(frame.minX >= -1 && frame.minY >= -1, "origin \(frame)")
            #expect(frame.maxX <= fit.width + 1 && frame.maxY <= fit.height + 1, "outside \(frame)")
        }
        let faderFrame = fader.convert(fader.bounds, to: host)
        let seekFrame = seek.convert(seek.bounds, to: host)
        #expect(faderFrame.maxX <= fit.width - 4)
        #expect(seekFrame.minX < MenuBarForm.pad + 4, "seek should start on the left \(seekFrame)")
        #expect(seekFrame.maxX >= fit.width - MenuBarForm.pad - 2, "seek should reach the trailing edge \(seekFrame)")
        #expect(seekFrame.width > fit.width * 0.85, "seek span \(seekFrame)")

        // Previous, play/pause, and next, packed under a square cover of the same width.
        let buttons = transportFrames(in: host)
        #expect(buttons.count == 3, "transport frames \(buttons)")
        for button in buttons {
            #expect(button.width >= 24 && button.width <= 36, "button should stay a tight hit target \(button)")
            #expect(button.height >= 24 && button.height <= 32, "button height \(button)")
        }
        let sorted = buttons.sorted { $0.minX < $1.minX }
        if sorted.count == 3 {
            let rowWidth = sorted[2].maxX - sorted[0].minX
            #expect(abs(rowWidth - MenuBarForm.cover) < 4, "button row \(rowWidth) should match the cover side \(MenuBarForm.cover)")
            #expect(sorted[0].minX < 16, "buttons should start on the left \(sorted[0])")
            #expect(sorted[1].minX - sorted[0].maxX < 8, "gap after previous \(sorted)")
            #expect(sorted[2].minX - sorted[1].maxX < 8, "gap after play \(sorted)")
            #expect(faderFrame.minX + 1 >= sorted[2].maxX - 2, "fader \(faderFrame) should sit after the cover and buttons \(sorted[2])")
            #expect(faderFrame.minX - sorted[2].maxX < 8, "fader should sit next to the cover, not across a gap \(faderFrame) \(sorted[2])")
            #expect(faderFrame.maxX >= fit.width - MenuBarForm.pad - 2, "fader should reach the trailing edge \(faderFrame)")
        }
        if let rowHeight = buttons.map(\.height).max() {
            let buttonTop = buttons.map(\.minY).min() ?? 0
            let buttonBottom = buttons.map(\.maxY).max() ?? 0
            #expect(buttonBottom - buttonTop < rowHeight + 8, "buttons are not one row \(buttons)")
            // MiniCover is drawn by SwiftUI, so the square is measured as the gap above the buttons.
            let stack = MenuBarForm.cover + MenuBarForm.stackGap * 2
            if host.isFlipped {
                let titleBottom = titleFields.first.flatMap { field -> CGFloat? in
                    field.superview?.superview.map { $0.convert($0.bounds, to: host).maxY }
                } ?? 0
                #expect(abs((buttonTop - titleBottom) - stack) < 8, "cover should sit above the buttons, title \(titleBottom) buttons \(buttonTop)")
                #expect(buttonTop > 80 && buttonTop < 160, "transport y \(buttonTop)")
                #expect(seekFrame.minY + 1 >= buttonBottom - 4, "seek \(seekFrame) should sit under transport \(buttons)")
                #expect(faderFrame.minY <= buttonTop - MenuBarForm.cover + 8, "fader should start at the cover \(faderFrame)")
                #expect(faderFrame.maxY <= seekFrame.minY + 2, "fader should end above the seek bar \(faderFrame) \(seekFrame)")
            } else {
                let titleTop = titleFields.first.flatMap { field -> CGFloat? in
                    field.superview?.superview.map { $0.convert($0.bounds, to: host).minY }
                } ?? fit.height
                #expect(abs((titleTop - buttonBottom) - stack) < 8, "cover should sit above the buttons, title \(titleTop) buttons \(buttonBottom)")
                #expect(seekFrame.maxY <= buttonTop + 4, "seek \(seekFrame) should sit under transport \(buttons)")
                #expect(faderFrame.maxY + 8 >= buttonBottom + MenuBarForm.cover, "fader should start at the cover \(faderFrame)")
                #expect(faderFrame.minY + 2 >= seekFrame.maxY, "fader should end above the seek bar \(faderFrame) \(seekFrame)")
            }
        }

        let natural = ("The First Patashnik (Extended Live Version at the Royal Albert Hall)" as NSString)
            .size(withAttributes: [.font: MenuBarForm.titleNSFont]).width
        #expect(natural > MenuBarForm.width - 16, "title natural width \(natural) should not fit the popover")

        let paths = mock.loggedPaths()
        #expect(!paths.contains { commandPath($0) == "/Volume" })
        #expect(!paths.contains { commandPath($0) == "/Play" })
        #expect(!paths.contains { commandPath($0) == "/Pause" })
        #expect(!paths.contains { commandPath($0) == "/Stop" })
        #expect(!paths.contains { commandPath($0) == "/Skip" })
        #expect(!paths.contains { commandPath($0) == "/Back" })
        #expect(!paths.contains { commandPath($0).hasPrefix("/Play") && $0.contains("seek") })
    }

    @Test func marqueeOffsetLoopsByTextWidthPlusGap() {
        let text: CGFloat = 400
        let slot: CGFloat = 120
        let travel = text + MenuBarForm.marqueeGap
        let period = TimeInterval(travel / MenuBarForm.marqueeSpeed)
        #expect(MenuBarForm.marqueeOffset(elapsed: 0, textWidth: text, slotWidth: slot) == 0)
        #expect(abs(MenuBarForm.marqueeOffset(elapsed: period, textWidth: text, slotWidth: slot)) < 0.5)
        let mid = MenuBarForm.marqueeOffset(elapsed: period / 2, textWidth: text, slotWidth: slot)
        #expect(abs(mid + travel / 2) < 0.5)
        let a = MenuBarForm.marqueeOffset(elapsed: 3.7, textWidth: text, slotWidth: slot)
        let b = MenuBarForm.marqueeOffset(elapsed: 3.7 + period, textWidth: text, slotWidth: slot)
        let c = MenuBarForm.marqueeOffset(elapsed: 3.7 + 4 * period, textWidth: text, slotWidth: slot)
        #expect(abs(a - b) < 0.5)
        #expect(abs(a - c) < 0.5)
        #expect(a <= 0 && a > -travel)
        #expect(MenuBarForm.marqueeOffset(elapsed: 10, textWidth: 80, slotWidth: 120) == 0)
        #expect(MenuBarForm.marqueeOffset(elapsed: 5, textWidth: text, slotWidth: 500) == 0)
        // After one full travel the next copy is at the origin.
        let looped = MenuBarForm.marqueeOffset(elapsed: period + 0.01, textWidth: text, slotWidth: slot)
        #expect(abs(looped + MenuBarForm.marqueeSpeed * 0.01) < 0.5)
    }

    @Test func coverSizeFitsTheButtonRowWithoutCropping() {
        let max = MenuBarForm.cover
        #expect(MenuBarForm.coverSize(for: nil) == CGSize(width: max, height: max))
        #expect(MenuBarForm.coverSize(for: NSImage(size: .zero)) == CGSize(width: max, height: max))
        let square = MenuBarForm.coverSize(for: NSImage(size: NSSize(width: 64, height: 64)))
        #expect(abs(square.width - max) < 0.5 && abs(square.height - max) < 0.5)
        let wide = MenuBarForm.coverSize(for: NSImage(size: NSSize(width: 160, height: 90)))
        #expect(abs(wide.width - max) < 0.5, "16:9 width \(wide)")
        #expect(abs(wide.height - max * 90 / 160) < 0.5, "16:9 height \(wide)")
        #expect(wide.height < wide.width)
        let tall = MenuBarForm.coverSize(for: NSImage(size: NSSize(width: 80, height: 120)))
        #expect(abs(tall.height - max) < 0.5, "2:3 height \(tall)")
        #expect(abs(tall.width - max * 80 / 120) < 0.5, "2:3 width \(tall)")
        #expect(tall.width < tall.height)
        #expect(tall.width < max - 10)
    }

    @Test func menuBarCoverFrameFollowsArtworkAspect() async throws {
        let snap = MenuDefaultsSnap()
        defer { snap.restore() }
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nightdeck-menu-art-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        try await stageLongNowPlaying(port: mock.port)

        let model = AppModel()
        defer { model.endPreview() }
        TransportUI.shared.adjustingVolume = false
        TransportUI.shared.seeking = false
        TransportUI.shared.volume = 0
        TransportUI.shared.cover = nil
        TransportUI.shared.coverPath = ""
        PlayerPickerUI.shared.menuOpen = false
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        #expect(await waitUntil { model.connected && model.status.title.hasPrefix("The First Patashnik") })

        _ = NSApplication.shared
        let host = NSHostingView(rootView: MenuBarView().environment(model).preferredColorScheme(.dark))
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        window.contentView = host
        window.orderFrontRegardless()

        try await stageArtwork(port: mock.port, width: 160, height: 90)
        var fit = try await layoutWhileCoverMatches(
            host, in: window, model: model, width: 160, height: 90
        )
        #expect(fit.width == MenuBarForm.width)
        #expect(fit.height < 155, "16:9 popover should shrink with the shorter cover \(fit.height)")
        #expect(fit.height > 110, "16:9 height \(fit.height)")
        try await stageArtwork(port: mock.port, width: 80, height: 120)
        fit = try await layoutWhileCoverMatches(
            host, in: window, model: model, width: 80, height: 120
        )
        let tall = MenuBarForm.coverSize(for: NSImage(size: NSSize(width: 80, height: 120)))
        #expect(tall.width < MenuBarForm.cover - 10, "2:3 width should shrink \(tall)")
        #expect(abs(tall.height - MenuBarForm.cover) < 1)
        #expect(fit.width == MenuBarForm.width)
        #expect(fit.height > 155, "2:3 popover should stay as tall as the square cap \(fit.height)")
        #expect(fit.height < 190, "2:3 height \(fit.height)")
    }

    @Test func unseekableMenuBarKeepsADisabledSeekBar() async throws {
        let snap = MenuDefaultsSnap()
        defer { snap.restore() }
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nightdeck-menu-unseek-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        defer {
            mock.stop()
            try? FileManager.default.removeItem(at: logURL)
        }
        var now = URLComponents()
        now.scheme = "http"
        now.host = "127.0.0.1"
        now.port = mock.port
        now.path = "/_x"
        now.queryItems = [
            URLQueryItem(name: "title", value: "Radio Mix"),
            URLQueryItem(name: "state", value: "play"),
            URLQueryItem(name: "totlen", value: "0"),
            URLQueryItem(name: "canseek", value: "0"),
        ]
        try await get(now)

        let model = AppModel()
        defer { model.endPreview() }
        TransportUI.shared.adjustingVolume = false
        TransportUI.shared.seeking = false
        PlayerPickerUI.shared.menuOpen = false
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        let ready = await waitUntil { model.connected && model.status.title == "Radio Mix" && !model.status.seekable }
        #expect(ready)

        _ = NSApplication.shared
        let host = NSHostingView(rootView: MenuBarView().environment(model).preferredColorScheme(.dark))
        let window = NSWindow(
            contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        for _ in 0..<4 {
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        let seekers = findAll(SeekHitView.self, in: host)
        #expect(seekers.count == 1, "unseekable streams should keep a disabled seek bar")
        let tips = exposedLabels(in: host)
        #expect(tips.contains("Seek") || tips.contains("Can't seek this stream"), "tips \(tips)")
        #expect(!mock.loggedPaths().contains { commandPath($0).hasPrefix("/Play") && $0.contains("seek") })
    }

    private func stageArtwork(port: Int, width: Int, height: Int) async throws {
        var now = URLComponents()
        now.scheme = "http"
        now.host = "127.0.0.1"
        now.port = port
        now.path = "/_x"
        now.queryItems = [URLQueryItem(name: "art", value: "\(width)x\(height)")]
        try await get(now)
    }

    private func aspectMatches(_ image: NSImage?, width: CGFloat, height: CGFloat) -> Bool {
        guard let size = image?.size, size.height > 0, height > 0 else { return false }
        return abs((size.width / size.height) - (width / height)) < 0.05
    }

    /// TransportUI.shared is also used by other suites, so wait until the cover
    /// path, aspect, and fitted popover agree before measuring.
    private func layoutWhileCoverMatches(
        _ host: NSView,
        in window: NSWindow,
        model: AppModel,
        width: Int,
        height: Int
    ) async throws -> CGSize {
        let marker = "w=\(width)"
        let deadline = Date().addingTimeInterval(5)
        var last = CGSize.zero
        while Date() < deadline {
            let shown = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath)
            let pathOK = model.status.imagePath.contains(marker)
                && aspectMatches(shown, width: CGFloat(width), height: CGFloat(height))
            if pathOK {
                last = try await layoutPopover(host, in: window)
                let still = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath)
                if model.status.imagePath.contains(marker),
                   aspectMatches(still, width: CGFloat(width), height: CGFloat(height)) {
                    try assertCoverFrame(in: host, fit: last, image: still)
                    return last
                }
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        let shown = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath)
        #expect(
            aspectMatches(shown, width: CGFloat(width), height: CGFloat(height)),
            "cover did not settle on \(width)x\(height), path \(model.status.imagePath)"
        )
        try assertCoverFrame(in: host, fit: last, image: shown)
        return last
    }

    private func layoutPopover(_ host: NSView, in window: NSWindow) async throws -> CGSize {
        for _ in 0..<5 {
            window.layoutIfNeeded()
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(nanoseconds: 40_000_000)
        }
        let fit = host.fittingSize
        host.frame = NSRect(origin: .zero, size: fit)
        window.setContentSize(fit)
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return fit
    }

    private func assertCoverFrame(in host: NSView, fit: CGSize, image: NSImage?) throws {
        let expected = MenuBarForm.coverSize(for: image)
        #expect(expected.width <= MenuBarForm.cover + 0.5)
        #expect(expected.height <= MenuBarForm.cover + 0.5)
        let buttons = transportFrames(in: host).sorted { $0.minX < $1.minX }
        #expect(buttons.count == 3, "transport \(buttons)")
        let titleFields = titleLabels(in: host)
        let faders = findAll(VolumeHitView.self, in: host)
        let seekers = findAll(SeekHitView.self, in: host)
        let fader = try #require(faders.first)
        let seek = try #require(seekers.first)
        let faderFrame = fader.convert(fader.bounds, to: host)
        let seekFrame = seek.convert(seek.bounds, to: host)
        let buttonTop = buttons.map(\.minY).min() ?? 0
        let buttonBottom = buttons.map(\.maxY).max() ?? 0
        let stack = expected.height + MenuBarForm.stackGap * 2
        if host.isFlipped {
            let titleBottom = titleFields.first.flatMap { field -> CGFloat? in
                field.superview?.superview.map { $0.convert($0.bounds, to: host).maxY }
            } ?? 0
            #expect(abs((buttonTop - titleBottom) - stack) < 8, "cover stack title \(titleBottom) buttons \(buttonTop) expected \(stack)")
            #expect(abs(fader.bounds.height - MenuBarForm.volumeSpan(for: image)) < 6, "fader height \(fader.bounds.height)")
            #expect(faderFrame.maxY <= seekFrame.minY + 2, "fader should end above the seek bar \(faderFrame) \(seekFrame)")
        } else {
            let titleTop = titleFields.first.flatMap { field -> CGFloat? in
                field.superview?.superview.map { $0.convert($0.bounds, to: host).minY }
            } ?? fit.height
            #expect(abs((titleTop - buttonBottom) - stack) < 8, "cover stack title \(titleTop) buttons \(buttonBottom) expected \(stack)")
            #expect(faderFrame.minY + 2 >= seekFrame.maxY, "fader should end above the seek bar \(faderFrame) \(seekFrame)")
        }
        #expect(seekFrame.width > fit.width * 0.85, "seek should stay full width \(seekFrame)")
    }

    private func stageLongNowPlaying(port: Int) async throws {
        var now = URLComponents()
        now.scheme = "http"
        now.host = "127.0.0.1"
        now.port = port
        now.path = "/_x"
        now.queryItems = [
            URLQueryItem(name: "name", value: "BluOS - 3B6B"),
            URLQueryItem(name: "title", value: "The First Patashnik (Extended Live Version at the Royal Albert Hall)"),
            URLQueryItem(name: "artist", value: "Biosphere"),
            URLQueryItem(name: "album", value: "Substrata (The Long Anniversary Edition)"),
            URLQueryItem(name: "state", value: "play"),
            URLQueryItem(name: "vol", value: "40"),
            URLQueryItem(name: "totlen", value: "200"),
            URLQueryItem(name: "canseek", value: "1"),
        ]
        try await get(now)
        for slave in ["Kitchen.local", "Office.local", "Bedroom.local", "Patio.local"] {
            var slaveURL = URLComponents()
            slaveURL.scheme = "http"
            slaveURL.host = "127.0.0.1"
            slaveURL.port = port
            slaveURL.path = "/AddSlave"
            slaveURL.queryItems = [
                URLQueryItem(name: "slave", value: slave),
                URLQueryItem(name: "port", value: "11000"),
            ]
            try await get(slaveURL)
        }
    }

    private func get(_ parts: URLComponents) async throws {
        let url = try #require(parts.url)
        var request = URLRequest(url: url)
        request.timeoutInterval = 2
        let (_, response) = try await URLSession.shared.data(for: request)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
    }

    private func waitUntil(_ ready: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        return ready()
    }

    /// Packed transport buttons are about 30×30. The volume fader is not this size.
    private func transportFrames(in root: NSView) -> [CGRect] {
        var frames: [CGRect] = []
        func walk(_ view: NSView) {
            let frame = view.convert(view.bounds, to: root)
            let button = frame.width >= 24 && frame.width <= 36 && frame.height >= 24 && frame.height <= 32
            if button {
                let same = frames.contains {
                    abs($0.minX - frame.minX) < 1 && abs($0.minY - frame.minY) < 1 && abs($0.width - frame.width) < 1
                }
                if !same { frames.append(frame) }
            }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return frames
    }

    private func visibleText(in root: NSView) -> [String] {
        var texts: [String] = []
        func walk(_ view: NSView) {
            if let field = view as? NSTextField, !field.stringValue.isEmpty {
                texts.append(field.stringValue)
            }
            if let text = view as? NSText, !text.string.isEmpty {
                texts.append(text.string)
            }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return texts
    }

    private func titleLabels(in root: NSView) -> [NSTextField] {
        var fields: [NSTextField] = []
        func walk(_ view: NSView) {
            if let field = view as? NSTextField, field.stringValue.hasPrefix("The First Patashnik") {
                fields.append(field)
            }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return fields
    }

    private func exposedLabels(in root: NSView) -> [String] {
        var labels: [String] = []
        func walk(_ view: NSView) {
            if let tip = view.toolTip, !tip.isEmpty { labels.append(tip) }
            if let label = view.accessibilityLabel(), !label.isEmpty { labels.append(label) }
            if let help = view.accessibilityHelp(), !help.isEmpty { labels.append(help) }
            if let button = view as? NSButton, !button.title.isEmpty { labels.append(button.title) }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return labels
    }

    private func contentFrames(in root: NSView) -> [CGRect] {
        var frames: [CGRect] = []
        func walk(_ view: NSView) {
            let frame = view.convert(view.bounds, to: root)
            let smaller = frame.width < root.bounds.width - 2 && frame.height < root.bounds.height - 2
            if frame.width > 8, frame.height > 8, smaller {
                frames.append(frame)
            }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return frames
    }
}

private struct MenuDefaultsSnap {
    let keys = [
        "nightdeck.host", "nightdeck.port", "nightdeck.manualPlayers",
        "nightdeck.menuBar", "nightdeck.sleepFade", "nightdeck.sleepFadeSeconds",
        "nightdeck.sleepEndStop",
    ]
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
