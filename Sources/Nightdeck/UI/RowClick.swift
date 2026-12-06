import AppKit
import SwiftUI

/// Ignores a second play of the same row inside the system double-click interval,
/// so a row that already plays on a single click is not started twice.
@MainActor
enum ClickGate {
    static var interval = NSEvent.doubleClickInterval
    private static var stamp: TimeInterval = 0
    private static var token = ""

    static func reset() {
        stamp = 0
        token = ""
        interval = NSEvent.doubleClickInterval
    }

    static func play(id: String, _ action: () -> Void) {
        let now = ProcessInfo.processInfo.systemUptime
        if token == id, now - stamp < interval { return }
        token = id
        stamp = now
        action()
    }
}

extension View {
    /// Does not consume the first click, so list selection and existing buttons stay as they are.
    func onRowDoubleClick(enabled: Bool, _ action: @escaping () -> Void) -> some View {
        simultaneousGesture(TapGesture(count: 2).onEnded {
            if enabled { action() }
        })
    }
}
