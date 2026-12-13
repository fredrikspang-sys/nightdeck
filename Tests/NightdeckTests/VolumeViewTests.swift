import AppKit
import CoreGraphics
import SwiftUI
import Testing
import WebKit
@testable import Nightdeck
@testable import NightdeckCore

@Suite(.serialized)
@MainActor
struct VolumeAndStopSetupTests {
    @Test func viewSetupSendsNoVolume() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        let labels = harness.labels()
        #expect(harness.model.status.title == "Track 1")
        #expect(harness.model.status.volume == 40)
        #expect(labels.filter { $0.hasPrefix("Volume") }.count == 2, "labels: \(labels.joined(separator: " | "))")
        let paths = harness.mock.loggedPaths()
        #expect(paths.contains { commandPath($0) == "/Status" }, "paths: \(paths.joined(separator: " "))")
        #expect(!paths.contains { commandPath($0) == "/Volume" }, "paths: \(paths.joined(separator: " "))")
        #expect(!paths.contains { commandPath($0) == "/Stop" }, "paths: \(paths.joined(separator: " "))")
        #expect(!paths.contains { commandPath($0) == "/AddSlave" }, "paths: \(paths.joined(separator: " "))")
        #expect(!paths.contains { commandPath($0) == "/RemoveSlave" }, "paths: \(paths.joined(separator: " "))")
        #expect(harness.model.host == "127.0.0.1")
    }

    @Test func stopActionSendsStopAndViewSetupDoesNot() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        let before = harness.mock.loggedPaths()
        #expect(!before.contains { commandPath($0) == "/Stop" }, "paths: \(before.joined(separator: " "))")
        #expect(!before.contains { commandPath($0) == "/Volume" }, "paths: \(before.joined(separator: " "))")
        #expect(harness.labels().filter { $0.hasPrefix("Volume") }.count == 2)
        harness.model.stopPlayback()
        harness.model.stopPlayback()
        let sawStop = await harness.waitFor({ commandPath($0) == "/Stop" })
        #expect(sawStop)
        try await Task.sleep(nanoseconds: 250_000_000)
        let paths = harness.mock.loggedPaths()
        #expect(paths.filter { commandPath($0) == "/Stop" }.count == 1, "paths: \(paths.joined(separator: " "))")
        #expect(!paths.contains { commandPath($0) == "/Volume" }, "paths: \(paths.joined(separator: " "))")
    }

    @Test func oneWheelNotchRaisesVolumeByOne() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        #expect(harness.volumePaths().isEmpty)
        let fader = try harness.mainFader()
        fader.scrollWheel(with: scrollEvent(lines: 1))
        try await Task.sleep(nanoseconds: 700_000_000)
        let volume = harness.volumePaths()
        #expect(volume.count == 1, "paths: \(volume.joined(separator: " "))")
        #expect(queryValue(volume.first ?? "", "db") == "1", "paths: \(volume.joined(separator: " "))")
        #expect(queryValue(volume.first ?? "", "level") == nil, "paths: \(volume.joined(separator: " "))")
        #expect(harness.model.status.volume == 41)
        #expect(harness.model.status.db == "-39")

        fader.scrollWheel(with: scrollEvent(lines: -1))
        try await Task.sleep(nanoseconds: 700_000_000)
        let both = harness.volumePaths()
        #expect(both.count == 2, "paths: \(both.joined(separator: " "))")
        #expect(queryValue(both.dropFirst().first ?? "", "db") == "-1", "paths: \(both.joined(separator: " "))")
        #expect(harness.model.status.volume == 40)
        #expect(harness.model.status.db == "-40")
    }

    @Test func wheelBurstSendsOneRelativeDbStep() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        let fader = try harness.mainFader()
        for _ in 0..<3 {
            fader.scrollWheel(with: scrollEvent(lines: 1))
        }
        try await Task.sleep(nanoseconds: 700_000_000)
        let volume = harness.volumePaths()
        #expect(volume.count == 1, "paths: \(volume.joined(separator: " "))")
        #expect(queryValue(volume.first ?? "", "db") == "3", "paths: \(volume.joined(separator: " "))")
        #expect(queryValue(volume.first ?? "", "level") == nil)
        #expect(harness.model.status.volume == 43)
        #expect(harness.model.status.db == "-37")
    }

    @Test func fastWheelBurstDoesNotFloodVolume() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        let fader = try harness.mainFader()
        for _ in 0..<30 {
            fader.scrollWheel(with: scrollEvent(lines: 1))
        }
        try await Task.sleep(nanoseconds: 900_000_000)
        let volume = harness.volumePaths()
        #expect(!volume.isEmpty, "a burst still commits")
        #expect(volume.count <= 3, "paths: \(volume.joined(separator: " "))")
        #expect(!volume.contains { queryValue($0, "level") != nil }, "paths: \(volume.joined(separator: " "))")
        let sum = volume.compactMap { queryValue($0, "db") }.compactMap(Int.init).reduce(0, +)
        #expect(sum == 30, "paths: \(volume.joined(separator: " "))")
        #expect(harness.model.status.volume == 70)
        #expect(harness.model.status.db == "-10")
    }

    @Test func scrollAwayFromTheFaderDoesNotChangeVolume() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        let window = harness.nowWindow
        guard let root = window.contentView else { throw VolumeTestError.missing("window") }
        root.layoutSubtreeIfNeeded()
        let fader = try harness.mainFader()
        let faderFrame = fader.convert(fader.bounds, to: root)
        let point = NSPoint(x: 28, y: root.bounds.midY)
        #expect(!faderFrame.contains(point), "fader covers the cover column \(faderFrame)")
        let hit = root.hitTest(root.superview?.convert(point, from: root) ?? point)
        #expect(!(hit is VolumeHitView))
        let center = NSPoint(x: faderFrame.midX, y: faderFrame.midY)
        let onFader = root.hitTest(root.superview?.convert(center, from: root) ?? center)
        #expect(onFader is VolumeHitView, "fader center hit \(String(describing: onFader.map { type(of: $0) }))")
        (hit ?? root).scrollWheel(with: scrollEvent(lines: 4))
        try await Task.sleep(nanoseconds: 400_000_000)
        #expect(harness.volumePaths().isEmpty)
        #expect(harness.model.status.volume == 40)
    }

    @Test func dragClickScrollAndKeysSendVolume() async throws {
        let harness = try await PlayerHarness.open()
        defer {
            VolumeHitView.clearSharedFlagBeforeEnd = false
            harness.close()
        }
        try await harness.settle()
        #expect(harness.volumePaths().isEmpty)
        #expect(harness.model.status.volume == 40)
        let fader = try harness.mainFader()
        let window = try #require(fader.window)

        VolumeHitView.clearSharedFlagBeforeEnd = true
        try gesture(on: fader, window: window, from: 0.8, to: 0.8, drag: false)
        VolumeHitView.clearSharedFlagBeforeEnd = false
        let clicked = await harness.waitFor { $0.contains("level=80") }
        #expect(clicked, "paths: \(harness.volumePaths())")
        #expect(await harness.waitUntilStatus { $0.volume == 80 })

        try gesture(on: fader, window: window, from: 0.8, to: 0.55, drag: true)
        let dragged = await harness.waitFor { $0.contains("level=55") }
        #expect(dragged, "paths: \(harness.volumePaths())")
        #expect(await harness.waitUntilStatus { $0.volume == 55 })
        try await harness.layout()

        fader.scrollWheel(with: scrollEvent(lines: 1))
        #expect(await harness.waitUntilStatus { $0.volume == 56 })
        #expect(harness.volumePaths().contains { queryValue($0, "db") == "1" }, "paths: \(harness.volumePaths())")
        #expect(harness.volumePaths().contains { $0.contains("level=55") }, "drag still sets an absolute level")

        fader.keyDown(with: try keyEvent(.upArrow, window: window))
        #expect(await harness.waitUntilStatus { $0.volume == 57 })
    }

    @Test func oneArrowPressStepsVolumeAndRepeatsKeepStepping() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        #expect(harness.volumePaths().isEmpty)
        #expect(harness.model.status.volume == 40)
        let fader = try harness.mainFader()
        let window = try #require(fader.window)
        let host = try #require(window.contentView)
        #expect(window.makeFirstResponder(host))
        let ignored = try keyEvent(.upArrow, window: window, flags: [.function, .numericPad], timestamp: 1)
        #expect(fader.performKeyEquivalent(with: ignored) == false)
        #expect(harness.model.status.volume == 40)
        #expect(harness.volumePaths().isEmpty)

        #expect(window.makeFirstResponder(fader))
        let up = try keyEvent(.upArrow, window: window, flags: [.function, .numericPad], timestamp: 2)
        #expect(up.isARepeat == false)
        #expect(fader.performKeyEquivalent(with: up))
        fader.keyDown(with: up)
        #expect(fader.sink?.level == 41)
        try await Task.sleep(nanoseconds: 500_000_000)
        let once = harness.volumePaths()
        #expect(once.count == 1, "paths: \(once.joined(separator: " "))")
        #expect(queryValue(once.first ?? "", "db") == "1", "paths: \(once.joined(separator: " "))")
        #expect(queryValue(once.first ?? "", "level") == nil)
        #expect(harness.model.status.volume == 41)
        #expect(harness.model.status.db == "-39")

        for step in 1...3 {
            let held = try keyEvent(.upArrow, window: window, flags: [.function, .numericPad], repeat: true, timestamp: 10 + Double(step))
            #expect(held.isARepeat)
            fader.keyDown(with: held)
            #expect(fader.sink?.level == 41 + step)
        }
        #expect(await harness.waitUntilStatus { $0.volume == 44 })
        let down = try keyEvent(.downArrow, window: window, flags: [.function, .numericPad], timestamp: 20)
        #expect(down.isARepeat == false)
        #expect(fader.performKeyEquivalent(with: down))
        fader.keyDown(with: down)
        #expect(fader.sink?.level == 43)
        #expect(await harness.waitUntilStatus { $0.volume == 43 })
        let paths = harness.volumePaths()
        #expect(paths.contains { queryValue($0, "db") == "3" }, "paths: \(paths.joined(separator: " "))")
        #expect(queryValue(paths.last ?? "", "db") == "-1", "paths: \(paths.joined(separator: " "))")
    }

    @Test func volumeFailureShowsOnTheStatusLine() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        #expect(harness.model.status.volume == 40)
        let arm = URL(string: "http://127.0.0.1:\(harness.mock.port)/_x?volfail=1")!
        _ = try await URLSession.shared.data(from: arm)
        let fader = try harness.mainFader()
        let window = try #require(fader.window)
        fader.keyDown(with: try keyEvent(.upArrow, window: window))
        let saw = await harness.waitUntilStatus { _ in
            harness.model.notice?.contains("Volume failed") == true && harness.model.status.volume == 40
        }
        #expect(saw, "notice=\(harness.model.notice ?? "") error=\(harness.model.lastError ?? "") volume=\(harness.model.status.volume)")
        #expect(harness.model.lastError?.contains("volume refused") == true)
        #expect(harness.volumePaths().contains { queryValue($0, "db") == "1" }, "paths: \(harness.volumePaths())")
        #expect(!harness.volumePaths().contains { queryValue($0, "level") != nil }, "paths: \(harness.volumePaths())")
        #expect(harness.model.notice == "Volume failed: volume refused")
    }

    @Test func faderSpansSeekToTransportAndStaysInsideAShortWindow() async throws {
        let harness = try await PlayerHarness.open(now: NSSize(width: 1100, height: 740))
        defer { harness.close() }
        try await harness.settle()
        try await harness.layout()
        try assertFader(in: harness.nowWindow, minTrack: 80)

        // Tighter than the 860×560 window after the 180 pt sidebar and the 28 pt padding.
        harness.resizeNow(NSSize(width: 600, height: 440))
        try await harness.layout()
        try assertFader(in: harness.nowWindow, minTrack: 48)
    }

    @Test func commandArrowsStepVolumeWithoutFaderFocus() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        #expect(harness.volumePaths().isEmpty)
        #expect(harness.model.status.volume == 40)
        let fader = try harness.mainFader()
        let window = try #require(fader.window)
        #expect(window.makeFirstResponder(window.contentView))
        #expect(window.firstResponder !== fader)

        let up = try keyEvent(.upArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 2)
        #expect(up.isARepeat == false)
        #expect(PlayerShortcuts.route(up, model: harness.model) == nil)
        #expect(await harness.waitUntilStatus { $0.volume == 41 && $0.db == "-39" })
        let once = harness.volumePaths()
        #expect(once.count == 1, "paths: \(once.joined(separator: " "))")
        #expect(queryValue(once.first ?? "", "db") == "1", "paths: \(once.joined(separator: " "))")
        #expect(queryValue(once.first ?? "", "level") == nil)

        for step in 1...3 {
            let held = try keyEvent(
                .upArrow,
                window: window,
                flags: [.command, .function, .numericPad],
                repeat: true,
                timestamp: 10 + Double(step)
            )
            #expect(held.isARepeat)
            #expect(PlayerShortcuts.route(held, model: harness.model) == nil)
        }
        #expect(await harness.waitUntilStatus { $0.volume == 44 })

        let down = try keyEvent(.downArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 20)
        #expect(PlayerShortcuts.route(down, model: harness.model) == nil)
        #expect(await harness.waitUntilStatus { $0.volume == 43 })
        #expect(harness.volumePaths().contains { queryValue($0, "db") == "-1" }, "paths: \(harness.volumePaths())")

        let plain = try keyEvent(.upArrow, window: window, flags: [.function, .numericPad], timestamp: 30)
        #expect(PlayerShortcuts.route(plain, model: harness.model) != nil)
        #expect(harness.model.status.volume == 43)
        let shifted = try keyEvent(
            .upArrow,
            window: window,
            flags: [.command, .shift, .function, .numericPad],
            timestamp: 31
        )
        #expect(PlayerShortcuts.route(shifted, model: harness.model) != nil)
        #expect(harness.model.status.volume == 43)

        harness.model.setVolume(100)
        #expect(await harness.waitUntilStatus { $0.volume == 100 })
        try await Task.sleep(nanoseconds: 400_000_000)
        let atTop = harness.volumePaths().count
        let capped = try keyEvent(.upArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 40)
        #expect(PlayerShortcuts.route(capped, model: harness.model) == nil)
        #expect(harness.model.status.volume == 100)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(harness.volumePaths().count == atTop, "paths: \(harness.volumePaths())")

        harness.model.setVolume(0)
        #expect(await harness.waitUntilStatus { $0.volume == 0 })
        try await Task.sleep(nanoseconds: 400_000_000)
        let atZero = harness.volumePaths().count
        let floored = try keyEvent(.downArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 50)
        #expect(PlayerShortcuts.route(floored, model: harness.model) == nil)
        #expect(harness.model.status.volume == 0)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(harness.volumePaths().count == atZero, "paths: \(harness.volumePaths())")

        let search = try editingWindow { NSSearchField(frame: NSRect(x: 8, y: 8, width: 200, height: 24)) }
        defer { search.window.close() }
        #expect(TextEditing.isTextInput(search.window.firstResponder))
        let overField = try keyEvent(
            .upArrow,
            window: search.window,
            flags: [.command, .function, .numericPad],
            timestamp: 60
        )
        #expect(PlayerShortcuts.route(overField, model: harness.model) == nil)
        #expect(await harness.waitUntilStatus { $0.volume == 1 })
        #expect(search.editor.string.isEmpty)
    }

    @Test func spaceAndTrackShortcutsUseThePlayerUnlessEditing() async throws {
        let harness = try await PlayerHarness.open()
        defer { harness.close() }
        try await harness.settle()
        #expect(harness.model.status.state == .play)
        let window = harness.nowWindow
        #expect(window.makeFirstResponder(window.contentView))
        #expect(TextEditing.isTextInput(window.firstResponder) == false)

        let space = try spaceEvent(window: window, timestamp: 1)
        #expect(PlayerShortcuts.route(space, model: harness.model) == nil)
        #expect(harness.model.status.state == .pause)
        #expect(await harness.waitFor { commandPath($0) == "/Pause" })

        let held = try spaceEvent(window: window, repeat: true, timestamp: 2)
        #expect(PlayerShortcuts.route(held, model: harness.model) == nil)
        #expect(harness.model.status.state == .pause)

        let right = try keyEvent(.rightArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 3)
        #expect(PlayerShortcuts.route(right, model: harness.model) == nil)
        #expect(await harness.waitFor { commandPath($0) == "/Skip" })
        let rightHeld = try keyEvent(
            .rightArrow,
            window: window,
            flags: [.command, .function, .numericPad],
            repeat: true,
            timestamp: 4
        )
        #expect(PlayerShortcuts.route(rightHeld, model: harness.model) == nil)

        let left = try keyEvent(.leftArrow, window: window, flags: [.command, .function, .numericPad], timestamp: 5)
        #expect(PlayerShortcuts.route(left, model: harness.model) == nil)
        #expect(await harness.waitFor { commandPath($0) == "/Back" })
        try await Task.sleep(nanoseconds: 250_000_000)
        let paths = harness.mock.loggedPaths()
        #expect(paths.filter { commandPath($0) == "/Pause" }.count == 1, "paths: \(paths.joined(separator: " "))")
        #expect(paths.filter { commandPath($0) == "/Skip" }.count == 1, "paths: \(paths.joined(separator: " "))")
        #expect(paths.filter { commandPath($0) == "/Back" }.count == 1, "paths: \(paths.joined(separator: " "))")

        let search = try editingWindow { NSSearchField(frame: NSRect(x: 8, y: 8, width: 200, height: 24)) }
        defer { search.window.close() }
        let typed = try spaceEvent(window: search.window, timestamp: 6)
        let pauses = harness.mock.loggedPaths().filter { commandPath($0) == "/Pause" }.count
        #expect(PlayerShortcuts.route(typed, model: harness.model) == nil)
        #expect(harness.model.status.state == .pause)
        #expect(search.editor.string == " ")
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(harness.mock.loggedPaths().filter { commandPath($0) == "/Pause" }.count == pauses)

        let field = try editingWindow {
            let box = NSTextField(frame: NSRect(x: 8, y: 8, width: 200, height: 24))
            box.stringValue = "ab"
            return box
        }
        defer { field.window.close() }
        field.editor.setSelectedRange(NSRange(location: 2, length: 0))
        let back = try keyEvent(
            .leftArrow,
            window: field.window,
            flags: [.command, .function, .numericPad],
            timestamp: 7
        )
        let backs = harness.mock.loggedPaths().filter { commandPath($0) == "/Back" }.count
        #expect(PlayerShortcuts.route(back, model: harness.model) == nil)
        #expect(field.editor.selectedRange().location == 0)
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(harness.mock.loggedPaths().filter { commandPath($0) == "/Back" }.count == backs)
    }
}

@Test @MainActor func commandLSelectsNowPlayingAndCommandFRequestsSearch() throws {
    let previous = ShellUI.shared.section
    defer { ShellUI.shared.section = previous }
    let model = AppModel()
    ShellUI.shared.section = .queue
    let show = try letterEvent("l", flags: .command)
    #expect(PlayerShortcuts.action(for: show, editingText: true) == .nowPlaying)
    #expect(PlayerShortcuts.route(show, model: model) == nil)
    #expect(ShellUI.shared.section == .now)

    let before = LibraryUI.shared.searchFocus
    let find = try letterEvent("f", flags: .command)
    #expect(PlayerShortcuts.action(for: find, editingText: true) == .search)
    #expect(PlayerShortcuts.route(find, model: model) == nil)
    #expect(ShellUI.shared.section == .library)
    #expect(LibraryUI.shared.searchFocus == before + 1)

    let typed = try letterEvent("f", flags: [])
    #expect(PlayerShortcuts.route(typed, model: model) != nil)
    #expect(LibraryUI.shared.searchFocus == before + 1)
    let shifted = try letterEvent("l", flags: [.command, .shift])
    #expect(PlayerShortcuts.route(shifted, model: model) != nil)
    #expect(ShellUI.shared.section == .library)
}

@Test @MainActor func sheetsAndWebViewsKeepSpaceAndCommandArrows() throws {
    _ = NSApplication.shared
    let model = AppModel()
    let parent = KeyTestWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 200),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    parent.isReleasedWhenClosed = false
    parent.orderFrontRegardless()
    parent.makeKey()
    let alert = NSAlert()
    alert.messageText = "Sign in"
    alert.informativeText = "Example"
    alert.beginSheetModal(for: parent) { _ in }
    defer {
        if let sheet = parent.attachedSheet { parent.endSheet(sheet) }
        parent.close()
    }
    let sheet = try #require(parent.attachedSheet)
    #expect(sheet.isSheet)
    let space = try spaceEvent(window: sheet)
    #expect(PlayerShortcuts.route(space, model: model) != nil)
    let arrows = try keyEvent(.rightArrow, window: sheet, flags: [.command, .function, .numericPad])
    #expect(PlayerShortcuts.route(arrows, model: model) != nil)

    let webWindow = KeyTestWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 320, height: 200),
        styleMask: [.titled],
        backing: .buffered,
        defer: false
    )
    webWindow.isReleasedWhenClosed = false
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    webWindow.contentView = web
    webWindow.orderFrontRegardless()
    webWindow.makeKey()
    defer { webWindow.close() }
    #expect(webWindow.makeFirstResponder(web))
    let typed = try spaceEvent(window: webWindow)
    #expect(PlayerShortcuts.route(typed, model: model) != nil)
    let webArrows = try keyEvent(.leftArrow, window: webWindow, flags: [.command, .function, .numericPad])
    #expect(PlayerShortcuts.route(webArrows, model: model) != nil)
}

@Test @MainActor func shortcutVolumeDoesNothingWhileDisconnected() {
    let model = AppModel()
    let before = model.status.volume
    VolumeCommand.step(1, model: model)
    VolumeCommand.step(-1, model: model)
    #expect(model.status.volume == before)
    #expect(model.notice == nil)
}

@Test func volumeLabelShowsDbWithoutPercentAndFallsBackWhenDbIsMissing() {
    let withDB = VolumeReadout.text(volume: 51, db: "-34")
    #expect(withDB == "-34 dB")
    #expect(!withDB.contains("%"))
    #expect(!withDB.contains("51"))
    #expect(!withDB.contains(" · "))
    #expect(VolumeReadout.text(volume: 40, db: "-40 dB") == "-40 dB")
    #expect(VolumeReadout.text(volume: 40, db: "-40 DB") == "-40 DB")

    #expect(VolumeReadout.text(volume: 40, db: "") == "40%")
    #expect(VolumeReadout.text(volume: 0, db: "") == "0%")

    #expect(VolumeReadout.text(volume: -1, db: "") == "Fixed")
    #expect(VolumeReadout.text(volume: -1, db: "-100") == "Fixed")
}

@Test func wheelNotchMapsToOneVolumeStep() {
    var scroll = VolumeScroll()
    let now = ContinuousClock.now
    scroll.note(deltaY: 1, precise: false, level: 40)
    #expect(scroll.take(now: now, flush: false) == nil)
    #expect(scroll.pending == 1)
    #expect(scroll.take(now: now.advanced(by: VolumeScroll.interval), flush: false) == 1)
    scroll.note(deltaY: -1, precise: false, level: 41)
    #expect(scroll.take(now: now.advanced(by: VolumeScroll.interval), flush: false) == nil)
    #expect(scroll.pending == -1)
    #expect(scroll.take(now: now.advanced(by: VolumeScroll.interval * 2), flush: false) == -1)
}

@Test func preciseDeltasAccumulateToOneStep() {
    var scroll = VolumeScroll()
    let now = ContinuousClock.now
    scroll.note(deltaY: VolumeScroll.pointsPerStep - 1, precise: true, level: 40)
    #expect(scroll.take(now: now, flush: true) == nil)
    scroll.note(deltaY: 1, precise: true, level: 40)
    #expect(scroll.take(now: now, flush: true) == 1)
}

@Test func discreteWheelNotchIsOneStep() {
    var scroll = VolumeScroll()
    let now = ContinuousClock.now
    scroll.note(deltaY: 0.1, precise: false, level: 40)
    #expect(scroll.take(now: now, flush: true) == 1)
    scroll.note(deltaY: -0.2, precise: false, level: 41)
    #expect(scroll.take(now: now, flush: false) == nil)
    #expect(scroll.pending == -1)
    #expect(scroll.take(now: now.advanced(by: VolumeScroll.interval), flush: false) == -1)

    var fast = VolumeScroll()
    fast.note(deltaY: 5, precise: false, level: 40)
    #expect(fast.take(now: now, flush: true) == 1)

    var mixed = VolumeScroll()
    mixed.note(deltaY: VolumeScroll.pointsPerStep - 1, precise: true, level: 40)
    #expect(mixed.pending == nil)
    mixed.note(deltaY: 0.1, precise: false, level: 40)
    #expect(mixed.take(now: now, flush: true) == 1)
    mixed.note(deltaY: VolumeScroll.pointsPerStep - 1, precise: true, level: 41)
    #expect(mixed.pending == nil)
}

@Test func statusCatchUpKeepsTheScrollThrottle() {
    var scroll = VolumeScroll()
    let now = ContinuousClock.now
    scroll.note(deltaY: 1, precise: false, level: 40)
    #expect(scroll.take(now: now, flush: true) == 1)
    var shown = 41
    scroll.reconcile(shown: &shown, incoming: 40, now: now)
    #expect(shown == 41)
    scroll.reconcile(shown: &shown, incoming: 41, now: now)
    scroll.reconcile(shown: &shown, incoming: 27, now: now)
    #expect(shown == 27)
    scroll.note(deltaY: 1, precise: false, level: shown)
    #expect(scroll.take(now: now, flush: false) == nil)
    #expect(scroll.pending == 1)

    var held = VolumeScroll()
    held.note(deltaY: 5, precise: false, level: 40)
    #expect(held.take(now: now, flush: true) == 1)
    var level = 41
    held.reconcile(shown: &level, incoming: 40, now: now)
    #expect(level == 41)
    held.reconcile(shown: &level, incoming: 18, now: now.advanced(by: VolumeScroll.hold))
    #expect(level == 18)
}

@Test func scrollClampsAndCoalescesABurst() {
    var up = VolumeScroll()
    let now = ContinuousClock.now
    up.note(deltaY: 8, precise: false, level: 97)
    #expect(up.take(now: now, flush: true) == 1)
    up.note(deltaY: 3, precise: false, level: 100)
    #expect(up.pending == nil)

    var preciseUp = VolumeScroll()
    preciseUp.note(deltaY: 8 * VolumeScroll.pointsPerStep, precise: true, level: 97)
    #expect(preciseUp.pending == 3)
    #expect(preciseUp.take(now: now, flush: true) == 3)
    preciseUp.note(deltaY: 3 * VolumeScroll.pointsPerStep, precise: true, level: 100)
    #expect(preciseUp.pending == nil)

    var down = VolumeScroll()
    down.note(deltaY: -9, precise: false, level: 4)
    #expect(down.take(now: now, flush: true) == -1)

    var preciseDown = VolumeScroll()
    preciseDown.note(deltaY: -9 * VolumeScroll.pointsPerStep, precise: true, level: 4)
    #expect(preciseDown.take(now: now, flush: true) == -4)

    var burst = VolumeScroll()
    for _ in 0..<3 {
        burst.note(deltaY: 1, precise: false, level: 40)
    }
    #expect(burst.pending == 3)
    #expect(burst.take(now: now, flush: false) == nil)
    #expect(burst.take(now: now.advanced(by: VolumeScroll.interval), flush: false) == 3)

    var downBurst = VolumeScroll()
    downBurst.note(deltaY: -1, precise: false, level: 40)
    downBurst.note(deltaY: -1, precise: false, level: 40)
    #expect(downBurst.take(now: now, flush: true) == -2)

    var many = VolumeScroll()
    var sent: [Int] = []
    for _ in 0..<30 {
        many.note(deltaY: 1, precise: false, level: 40)
        if let delta = many.take(now: now, flush: false) {
            sent.append(delta)
        }
    }
    #expect(sent.isEmpty)
    #expect(many.pending == 30)
    #expect(many.take(now: now, flush: false) == nil)
    #expect(many.take(now: now.advanced(by: VolumeScroll.interval), flush: false) == 30)
    #expect(many.pending == nil)
}

@Test func windowFaderHitSpansTheColumn() {
    let window = VolumeForm.metrics(compact: false, span: 400)
    #expect(window.hitWidth == window.column)
    #expect(window.column == VolumeForm.readoutWidth)
    #expect(window.trackWidth < window.hitWidth)

    let tight = VolumeForm.metrics(compact: false, span: 400, columnLimit: 80)
    #expect(tight.column == 80)
    #expect(tight.hitWidth == 80)

    let menu = VolumeForm.metrics(compact: true, span: 160)
    #expect(menu.hitWidth == 26)
    #expect(menu.column == VolumeForm.compactColumn)
    #expect(menu.hitWidth < menu.column)
}

@Test @MainActor func staleStatusDoesNotRewindScrollLevel() throws {
    let view = scrollFader(level: 40, host: "deck", port: 11000)
    let sink = try #require(view.sink)
    view.noteScroll(deltaY: 0.1, precise: false, phase: .ended)
    #expect(sink.level == 41)
    view.adoptReportedLevel(40, host: "deck", port: 11000)
    #expect(sink.level == 41)
    view.noteScroll(deltaY: 0.1, precise: false)
    #expect(sink.level == 41)
    #expect(sink.scroll.pending == 1)

    let caughtUp = scrollFader(level: 40, host: "deck", port: 11000)
    let caught = try #require(caughtUp.sink)
    caughtUp.noteScroll(deltaY: 0.1, precise: false, phase: .ended)
    #expect(caught.level == 41)
    caughtUp.adoptReportedLevel(40, host: "deck", port: 11000)
    #expect(caught.level == 41)
    caughtUp.adoptReportedLevel(41, host: "deck", port: 11000)
    caughtUp.adoptReportedLevel(27, host: "deck", port: 11000)
    #expect(caught.level == 27)

    let expired = scrollFader(level: 40, host: "deck", port: 11000)
    let late = try #require(expired.sink)
    expired.noteScroll(deltaY: 5, precise: false, phase: .ended)
    #expect(late.level == 41)
    expired.adoptReportedLevel(40, host: "deck", port: 11000)
    #expect(late.level == 41)
    let later = ContinuousClock.now.advanced(by: VolumeScroll.hold)
    expired.adoptReportedLevel(18, host: "deck", port: 11000, now: later)
    #expect(late.level == 18)

    let moved = scrollFader(level: 40, host: "deck", port: 11000)
    let next = try #require(moved.sink)
    moved.noteScroll(deltaY: 1, precise: false)
    moved.noteScroll(deltaY: 1, precise: false)
    #expect(next.scroll.pending == 2)
    moved.adoptReportedLevel(15, host: "other", port: 9)
    #expect(next.level == 15)
    #expect(next.scroll.pending == nil)
}

@Test @MainActor func momentumScrollDoesNotCoast() throws {
    let sent = VolumeLevels()
    let view = scrollFader(level: 40, host: "deck", port: 11000, sent: sent)
    let sink = try #require(view.sink)
    view.noteScroll(deltaY: 0.1, precise: false)
    view.noteScroll(deltaY: -0.2, precise: false)
    #expect(sink.level == 40)
    #expect(sink.scroll.pending == nil)
    view.noteScroll(deltaY: 8, precise: false, momentumPhase: .changed)
    #expect(sink.scroll.pending == nil)
    #expect(sent.steps.isEmpty)
    view.noteScroll(deltaY: 8, precise: false, phase: .ended, momentumPhase: .changed)
    #expect(sink.level == 40)
    #expect(sent.steps.isEmpty)

    view.noteScroll(deltaY: 1, precise: false)
    #expect(sink.scroll.pending == 1)
    #expect(sink.level == 40)
    view.noteScroll(deltaY: 8, precise: false, momentumPhase: .changed)
    #expect(sink.scroll.pending == 1)
    #expect(sent.steps.isEmpty)
    view.noteScroll(deltaY: 8, precise: false, phase: .ended, momentumPhase: .changed)
    #expect(sink.level == 41)
    #expect(sink.scroll.pending == nil)
    #expect(sent.steps == [1])
}

@MainActor
struct PlayerHarness {
    let mock: MockServer
    let model: AppModel
    let windows: [NSWindow]
    let logURL: URL

    static func open(now size: NSSize = NSSize(width: 1100, height: 740)) async throws -> PlayerHarness {
        let logURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nightdeck-\(UUID().uuidString).log")
        let mock = try await MockServer.launch(logURL: logURL)
        let model = AppModel()
        let ui = TransportUI.shared
        ui.adjustingVolume = false
        ui.seeking = false
        ui.volume = 0
        model.attachPreview(host: "127.0.0.1", port: mock.port)
        _ = NSApplication.shared
        let now = NSHostingView(rootView: NowPlayingView().environment(model).preferredColorScheme(.dark))
        let menu = NSHostingView(rootView: MenuBarView().environment(model).preferredColorScheme(.dark))
        let windows = [
            host(now, size: size),
            host(menu, size: NSSize(width: 340, height: 240)),
        ]
        return PlayerHarness(mock: mock, model: model, windows: windows, logURL: logURL)
    }

    var nowWindow: NSWindow { windows[0] }

    func volumePaths() -> [String] {
        mock.loggedPaths().filter { commandPath($0) == "/Volume" }
    }

    func mainFader() throws -> VolumeHitView {
        let found = windows.flatMap { findAll(VolumeHitView.self, in: $0.contentView) }
        guard let fader = found.max(by: { $0.bounds.height < $1.bounds.height }) else {
            throw VolumeTestError.missing("volume fader")
        }
        return fader
    }

    func layout() async throws {
        for _ in 0..<4 {
            for window in windows {
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            }
            try await Task.sleep(nanoseconds: 40_000_000)
        }
    }

    func resizeNow(_ size: NSSize) {
        guard let view = nowWindow.contentView else { return }
        nowWindow.setContentSize(size)
        view.frame = NSRect(origin: .zero, size: size)
        nowWindow.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
    }

    func settle() async throws {
        let connected = await waitUntil(seconds: 4) { model.connected }
        #expect(connected)
        for _ in 0..<8 {
            for window in windows {
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            }
            try await Task.sleep(nanoseconds: 60_000_000)
        }
    }

    func waitUntilStatus(_ match: @escaping (PlayerStatus) -> Bool) async -> Bool {
        await waitUntil(seconds: 3) { match(model.status) }
    }

    func waitFor(_ match: @escaping (String) -> Bool) async -> Bool {
        await waitUntil(seconds: 3) {
            mock.loggedPaths().contains(where: match)
        }
    }

    func labels() -> [String] {
        windows.flatMap { window in
            guard let view = window.contentView else { return [String]() }
            return accessibilityText(in: view)
        }
    }

    func close() {
        model.endPreview()
        mock.stop()
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        try? FileManager.default.removeItem(at: logURL)
    }

    private static func host(_ view: NSView, size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -8000, y: -8000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        return window
    }

    private func waitUntil(seconds: Double, _ ready: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if ready() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return ready()
    }

    private func accessibilityText(in root: NSView) -> [String] {
        var labels: [String] = []
        var pending: [NSObject] = [root]
        var seen = Set<ObjectIdentifier>()
        while let item = pending.popLast() {
            if !seen.insert(ObjectIdentifier(item)).inserted { continue }
            if let label = axString(item, "accessibilityLabel") { labels.append(label) }
            if let value = axString(item, "accessibilityValue") { labels.append(value) }
            if let title = axString(item, "title") { labels.append(title) }
            if let tip = axString(item, "toolTip") { labels.append(tip) }
            if let field = item as? NSTextField, !field.stringValue.isEmpty { labels.append(field.stringValue) }
            pending.append(contentsOf: axChildren(item))
            if let view = item as? NSView { pending.append(contentsOf: view.subviews) }
        }
        return labels
    }

    private func axString(_ object: NSObject, _ name: String) -> String? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        guard let value = object.perform(selector)?.takeUnretainedValue() as? String, !value.isEmpty else { return nil }
        return value
    }

    private func axChildren(_ object: NSObject) -> [NSObject] {
        let selector = NSSelectorFromString("accessibilityChildren")
        guard object.responds(to: selector) else { return [] }
        guard let children = object.perform(selector)?.takeUnretainedValue() as? [Any] else { return [] }
        return children.compactMap { $0 as? NSObject }
    }
}

func commandPath(_ line: String) -> String {
    guard let query = line.firstIndex(of: "?") else { return line }
    return String(line[..<query])
}

private func queryValue(_ line: String, _ name: String) -> String? {
    guard let query = line.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
    for item in query.split(separator: "&") {
        let pair = item.split(separator: "=", maxSplits: 1)
        if pair.first == Substring(name) {
            return pair.dropFirst().first.map(String.init)
        }
    }
    return nil
}

private enum VolumeTestError: Error, CustomStringConvertible {
    case missing(String)
    var description: String { "missing \(message)" }
    private var message: String {
        switch self {
        case .missing(let value): value
        }
    }
}

private final class VolumeLevels {
    var steps: [Int] = []
}

@MainActor
private func scrollFader(level: Int, host: String, port: Int, sent: VolumeLevels = VolumeLevels()) -> VolumeHitView {
    let sink = VolumeInteraction.Sink(onDrag: { _, _ in }, onNudge: { sent.steps.append($0) })
    sink.enabled = true
    sink.level = level
    sink.host = host
    sink.port = port
    let view = VolumeHitView()
    view.sink = sink
    return view
}

private func scrollEvent(lines: Int32) -> NSEvent {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0)
    return NSEvent(cgEvent: event!)!
}

@Test @MainActor func disconnectedVolumeIsReportedAndNotApplied() {
    let model = AppModel()
    model.setVolume(25)
    #expect(model.notice == "Volume was not sent")
    #expect(model.status.volume != 25)
}

@MainActor
private func gesture(on fader: VolumeHitView, window: NSWindow, from start: Double, to end: Double, drag: Bool) throws {
    let down = mouseEvent(type: .leftMouseDown, at: point(forFraction: start, on: fader), window: window)
    fader.mouseDown(with: down)
    if drag {
        let moved = mouseEvent(type: .leftMouseDragged, at: point(forFraction: (start + end) / 2, on: fader), window: window, number: 2)
        fader.mouseDragged(with: moved)
    }
    let up = mouseEvent(type: .leftMouseUp, at: point(forFraction: end, on: fader), window: window, number: 3)
    fader.mouseUp(with: up)
}

@MainActor
private func point(forFraction fraction: Double, on fader: VolumeHitView) -> NSPoint {
    let unit = fader.isFlipped ? 1 - fraction : fraction
    let local = NSPoint(x: fader.bounds.midX, y: fader.bounds.height * unit)
    return fader.convert(local, to: nil)
}

private final class KeyTestWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private struct EditingField {
    var window: NSWindow
    var field: NSTextField
    var editor: NSTextView
}

@MainActor
private func editingWindow(make: () -> NSTextField) throws -> EditingField {
    _ = NSApplication.shared
    let window = KeyTestWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 240, height: 80),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.isReleasedWhenClosed = false
    let field = make()
    window.contentView = field
    window.orderFrontRegardless()
    window.makeKey()
    #expect(window.makeFirstResponder(field))
    let editor = try #require(window.firstResponder as? NSTextView)
    #expect(TextEditing.isTextInput(editor))
    return EditingField(window: window, field: field, editor: editor)
}

@MainActor
private func spaceEvent(
    window: NSWindow,
    repeat isRepeat: Bool = false,
    timestamp: TimeInterval? = nil
) throws -> NSEvent {
    let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [],
        timestamp: timestamp ?? ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        characters: " ",
        charactersIgnoringModifiers: " ",
        isARepeat: isRepeat,
        keyCode: 49
    )
    return try #require(event)
}

@MainActor
private func letterEvent(_ letter: String, flags: NSEvent.ModifierFlags, window: NSWindow? = nil) throws -> NSEvent {
    let lower = letter.lowercased()
    let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: flags,
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window?.windowNumber ?? 0,
        context: nil,
        characters: lower,
        charactersIgnoringModifiers: lower,
        isARepeat: false,
        keyCode: lower == "l" ? 37 : 3
    )
    return try #require(event)
}

@MainActor
private func keyEvent(
    _ key: NSEvent.SpecialKey,
    window: NSWindow,
    flags: NSEvent.ModifierFlags = [],
    repeat isRepeat: Bool = false,
    timestamp: TimeInterval? = nil
) throws -> NSEvent {
    let scalar = UnicodeScalar(UInt32(key.rawValue))!
    let chars = String(scalar)
    let code: UInt16
    if key == .downArrow { code = 125 }
    else if key == .rightArrow { code = 124 }
    else if key == .leftArrow { code = 123 }
    else { code = 126 }
    let event = NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: flags,
        timestamp: timestamp ?? ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        characters: chars,
        charactersIgnoringModifiers: chars,
        isARepeat: isRepeat,
        keyCode: code
    )
    return try #require(event)
}

@MainActor
func mouseEvent(type: NSEvent.EventType, at point: NSPoint, window: NSWindow, number: Int = 1) -> NSEvent {
    NSEvent.mouseEvent(
        with: type,
        location: point,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: number,
        clickCount: 1,
        pressure: 1
    )!
}

@MainActor
private func assertFader(in window: NSWindow, minTrack: CGFloat) throws {
    guard let root = window.contentView else { throw VolumeTestError.missing("window") }
    root.layoutSubtreeIfNeeded()
    let faders = findAll(VolumeHitView.self, in: root)
    #expect(faders.count == 1)
    guard let fader = faders.first else { throw VolumeTestError.missing("fader") }
    let faderFrame = fader.convert(fader.bounds, to: root)
    let seek = try #require(findAll(SeekHitView.self, in: root).first)
    let seekFrame = seek.convert(seek.bounds, to: root)
    let transports = findAll(NowPlayingAnchor.self, in: root)
        .filter { $0.token == "transport" }
        .map { $0.convert($0.bounds, to: root) }
        .filter { $0.width > 1 && $0.height > 1 }
    let transport = try #require(transports.first)
    #expect(fader.bounds.height >= minTrack, "track height \(fader.bounds.height) frame \(faderFrame)")
    #expect(fader.bounds.width + 2 >= VolumeForm.readoutWidth, "hit width \(fader.bounds.width) should span the column")
    #expect(faderFrame.minX >= -1 && faderFrame.minY >= -1, "origin \(faderFrame)")
    #expect(faderFrame.maxX <= root.bounds.width + 1, "right \(faderFrame.maxX) of \(root.bounds.width)")
    #expect(faderFrame.maxY <= root.bounds.height + 1, "top \(faderFrame.maxY) of \(root.bounds.height)")
    #expect(faderFrame.midX > root.bounds.width * 0.62, "fader should sit on the right \(faderFrame)")
    let flipped = root.isFlipped
    let faderTop = flipped ? faderFrame.minY : root.bounds.height - faderFrame.maxY
    let seekTop = flipped ? seekFrame.minY : root.bounds.height - seekFrame.maxY
    let faderBottom = flipped ? faderFrame.maxY : root.bounds.height - faderFrame.minY
    let transportBottom = flipped ? transport.maxY : root.bounds.height - transport.minY
    #expect(abs(faderTop - seekTop) < 8, "fader top should match the seek bar \(faderFrame) seek \(seekFrame)")
    #expect(abs(faderBottom - transportBottom) < 8, "fader bottom should match the buttons \(faderFrame) transport \(transport)")
    #expect(!faderFrame.intersects(seekFrame.insetBy(dx: 2, dy: 2)), "fader overlaps seek \(faderFrame) \(seekFrame)")
    #expect(!faderFrame.intersects(transport.insetBy(dx: 2, dy: 2)), "fader overlaps transport \(faderFrame) \(transport)")
}

@MainActor
func findAll<T: NSView>(_ type: T.Type, in root: NSView?) -> [T] {
    guard let root else { return [] }
    var found: [T] = []
    func walk(_ view: NSView) {
        if let match = view as? T { found.append(match) }
        for child in view.subviews { walk(child) }
    }
    walk(root)
    return found
}
