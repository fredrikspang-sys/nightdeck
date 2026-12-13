import AppKit
import SwiftUI
import WebKit

/// One step from the Controls menu. Same rules as the fader: only while
/// connected and not fixed, and no command when the level is already at the end.
/// The step is relative; a drag in progress only moves the thumb.
@MainActor
enum VolumeCommand {
    static func step(_ delta: Int, model: AppModel) {
        guard delta != 0, model.connected, model.status.volume >= 0 else { return }
        let ui = TransportUI.shared
        if ui.adjustingVolume {
            ui.volume = min(100, max(0, ui.volume + Double(delta)))
            return
        }
        let current = model.status.volume
        let applied = min(100, max(0, current + delta)) - current
        guard applied != 0 else { return }
        model.nudgeVolume(steps: applied)
    }
}

/// The first responder is a field the user is typing into. Space and the
/// command-arrow line keys belong to that field.
@MainActor
enum TextEditing {
    static func isTextInput(_ responder: NSResponder?) -> Bool {
        guard let responder else { return false }
        if let text = responder as? NSText { return text.isEditable }
        if let field = responder as? NSTextField { return field.isEditable }
        return false
    }

    /// Unmodified space, and ⌘← / ⌘→, which move the caret.
    static func wants(_ event: NSEvent) -> Bool {
        if PlayerShortcuts.isBareSpace(event) { return true }
        guard PlayerShortcuts.modifiers(of: event) == .command else { return false }
        switch PlayerShortcuts.arrow(of: event) {
        case .left, .right: return true
        default: return false
        }
    }

    static func deliver(_ event: NSEvent, to responder: NSResponder?) {
        responder?.keyDown(with: event)
    }
}

/// Holds the key event across the main-actor hop inside the local monitor.
private final class EventBox: @unchecked Sendable {
    var event: NSEvent?
    init(_ event: NSEvent) { self.event = event }
}

/// Controls menu actions. The menu shows the shortcuts. A local monitor
/// performs them and swallows the event, because a menu equivalent does not
/// repeat and would take Space away from a text field.
@MainActor
enum PlayerShortcuts {
    enum Action: Equatable {
        case volume(Int)
        case playPause
        case next
        case previous
        case nowPlaying
        case search
    }

    private static var monitor: Any?
    private static var routing = false

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // NSEvent is not Sendable. The box keeps it on this call, which is the main thread.
            let box = EventBox(event)
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    if let event = box.event {
                        box.event = route(event, model: AppModel.shared, reveal: true)
                    }
                }
            }
            return box.event
        }
    }

    static func perform(
        _ action: Action,
        model: AppModel,
        openWindow: OpenWindowAction? = nil,
        reveal: Bool = false
    ) {
        switch action {
        case .volume(let delta):
            VolumeCommand.step(delta, model: model)
        case .playPause:
            model.togglePlayPause()
        case .next:
            model.next()
        case .previous:
            model.previous()
        case .nowPlaying:
            ShellUI.shared.section = .now
        case .search:
            ShellUI.shared.section = .library
            LibraryUI.shared.focusSearchField()
        }
        if reveal, action == .nowPlaying || action == .search {
            MainWindowController.shared.reopen(using: openWindow)
        }
    }

    /// Nil when Controls owns the event. The same event when the focused
    /// control, including the volume fader, should see it.
    static func route(_ event: NSEvent, model: AppModel, reveal: Bool = false) -> NSEvent? {
        guard event.type == .keyDown else { return event }
        if routing { return nil }
        if blocked(event) { return event }
        routing = true
        defer { routing = false }

        let responder = responder(for: event)
        let editing = TextEditing.isTextInput(responder)
        if let action = action(for: event, editingText: editing) {
            perform(action, model: model, reveal: reveal)
            return nil
        }
        // Space and ⌘← / ⌘→ stay with the field. Repeats of those transport
        // keys are swallowed so a focused fader does not turn them into volume.
        if editing, TextEditing.wants(event) {
            TextEditing.deliver(event, to: responder)
            return nil
        }
        if isBareSpace(event) || (modifiers(of: event) == .command && arrow(of: event) != nil) {
            return nil
        }
        return event
    }

    static func action(for event: NSEvent, editingText: Bool) -> Action? {
        guard event.type == .keyDown else { return nil }
        let mods = modifiers(of: event)
        if mods.isEmpty {
            guard isBareSpace(event), !event.isARepeat, !editingText else { return nil }
            return .playPause
        }
        guard mods == .command else { return nil }
        switch arrow(of: event) {
        case .up:
            return .volume(1)
        case .down:
            return .volume(-1)
        case .right, .left:
            if event.isARepeat || editingText { return nil }
            return arrow(of: event) == .right ? .next : .previous
        case nil:
            break
        }
        guard !event.isARepeat else { return nil }
        switch letter(of: event) {
        case "l": return .nowPlaying
        case "f": return .search
        default: return nil
        }
    }

    static func modifiers(of event: NSEvent) -> NSEvent.ModifierFlags {
        event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
    }

    static func isBareSpace(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, modifiers(of: event).isEmpty else { return false }
        if event.keyCode == 49 { return true }
        return event.charactersIgnoringModifiers == " "
    }

    enum Arrow: Equatable {
        case up, down, left, right
    }

    static func arrow(of event: NSEvent) -> Arrow? {
        switch event.specialKey {
        case .upArrow: return .up
        case .downArrow: return .down
        case .leftArrow: return .left
        case .rightArrow: return .right
        default:
            switch event.keyCode {
            case 126: return .up
            case 125: return .down
            case 123: return .left
            case 124: return .right
            default: return nil
            }
        }
    }

    private static func letter(of event: NSEvent) -> String? {
        guard let raw = event.charactersIgnoringModifiers?.lowercased(), raw.count == 1 else { return nil }
        return raw
    }

    private static func responder(for event: NSEvent) -> NSResponder? {
        if let window = event.window { return window.firstResponder }
        return NSApplication.shared.keyWindow?.firstResponder
    }

    /// A dialog or a web view owns Space and the arrows. The main menu is not in that loop.
    /// The sheet's own window has `isSheet` set; `attachedSheet` is only on the parent.
    private static func blocked(_ event: NSEvent) -> Bool {
        let app = NSApplication.shared
        if app.modalWindow != nil { return true }
        let window = event.window ?? app.keyWindow
        if window?.isSheet == true || window?.attachedSheet != nil { return true }
        if responderIsWebView(responder(for: event)) { return true }
        return false
    }

    private static func responderIsWebView(_ responder: NSResponder?) -> Bool {
        var current = responder
        while let responder = current {
            if responder is WKWebView { return true }
            let name = NSStringFromClass(type(of: responder))
            if name.contains("WKContentView") || name.contains("WKWebView") { return true }
            current = responder.nextResponder
        }
        return false
    }
}
