import AppKit
import SwiftUI

/// Keeps a scroll view's vertical offset and applies a one-shot restore after Back.
struct ScrollOffsetBridge: NSViewRepresentable {
    @Binding var offset: CGFloat?
    @Binding var pending: CGFloat?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.offset = $offset
        context.coordinator.pending = $pending
        context.coordinator.install(view)
        context.coordinator.restore(from: view)
    }

    @MainActor
    final class Coordinator: NSObject {
        var offset: Binding<CGFloat?>?
        var pending: Binding<CGFloat?>?
        private weak var clip: NSClipView?

        func install(_ view: NSView) {
            if let scroll = view.enclosingScrollView {
                bind(scroll)
                return
            }
            Task { @MainActor [weak self, weak view] in
                guard let self, let view, let scroll = view.enclosingScrollView else { return }
                self.bind(scroll)
            }
        }

        func restore(from view: NSView) {
            guard pending?.wrappedValue != nil else { return }
            Task { @MainActor [weak self, weak view] in
                guard let self, let view else { return }
                if let scroll = view.enclosingScrollView {
                    self.bind(scroll)
                }
                guard let scroll = view.enclosingScrollView ?? self.clip?.enclosingScrollView,
                      let y = self.pending?.wrappedValue else { return }
                self.pending?.wrappedValue = nil
                scroll.contentView.scroll(to: NSPoint(x: scroll.documentVisibleRect.origin.x, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                self.offset?.wrappedValue = scroll.documentVisibleRect.origin.y
            }
        }

        private func bind(_ scroll: NSScrollView) {
            let clip = scroll.contentView
            if self.clip === clip { return }
            if self.clip != nil {
                NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: self.clip)
            }
            self.clip = clip
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification,
                object: clip
            )
            offset?.wrappedValue = scroll.documentVisibleRect.origin.y
        }

        @objc private func scrolled(_ notification: Notification) {
            let clip = (notification.object as? NSClipView) ?? self.clip
            guard let scroll = clip?.enclosingScrollView else { return }
            offset?.wrappedValue = scroll.documentVisibleRect.origin.y
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }
    }
}
