import AppKit
import SwiftUI

/// Packed popover. Width hugs the cover, a tight gap, and the volume column.
enum MenuBarForm {
    static let pad: CGFloat = 4
    static let stackGap: CGFloat = 3
    static let columnGap: CGFloat = 4
    static let buttonGap: CGFloat = 2
    /// Max cover side; also the packed prev/play/next row (3×26 + 2 gaps).
    static let cover: CGFloat = 26 * 3 + buttonGap * 2
    static let width: CGFloat = pad * 2 + cover + columnGap + VolumeForm.compactColumn
    /// Space between the two title copies in the loop (~3–4 em at the title size).
    static let marqueeGap: CGFloat = 40
    /// Points per second. Steady, leftward, no pause at the loop point.
    static let marqueeSpeed: CGFloat = 24

    /// Horizontal offset for the looping title. Travel is `textWidth + gap`;
    /// the value is always in `(-travel, 0]` so a second copy at `textWidth + gap`
    /// lines up when the first copy has left. Short titles do not move.
    static func marqueeOffset(
        elapsed: TimeInterval,
        textWidth: CGFloat,
        slotWidth: CGFloat,
        gap: CGFloat = marqueeGap,
        speed: CGFloat = marqueeSpeed
    ) -> CGFloat {
        guard textWidth > slotWidth + 1, speed > 0 else { return 0 }
        let travel = textWidth + gap
        guard travel > 0 else { return 0 }
        let period = TimeInterval(travel / speed)
        var phase = elapsed.truncatingRemainder(dividingBy: period)
        if phase < 0 { phase += period }
        return -CGFloat(phase) * speed
    }

    /// Pixel size of the artwork, not `NSImage.size`, which can be square (or in points)
    /// even when the bitmap is wide and would otherwise be letterboxed in the frame.
    static func coverPixels(of image: NSImage) -> CGSize {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
           cg.width > 0, cg.height > 0 {
            return CGSize(width: cg.width, height: cg.height)
        }
        if let rep = image.representations.first(where: { $0.pixelsWide > 0 && $0.pixelsHigh > 0 }) {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    /// Aspect-fit size inside a `cover`×`cover` box. The frame hugs the image;
    /// a missing cover stays square. Portrait art shrinks width, not height past `cover`.
    static func coverSize(for image: NSImage?) -> CGSize {
        let maxSide = cover
        guard let image else { return CGSize(width: maxSide, height: maxSide) }
        let pixels = coverPixels(of: image)
        let iw = pixels.width
        let ih = pixels.height
        guard iw > 0, ih > 0 else { return CGSize(width: maxSide, height: maxSide) }
        let scale = min(maxSide / iw, maxSide / ih)
        return CGSize(width: iw * scale, height: ih * scale)
    }

    /// Cover and transport only; the seek bar sits under the fader.
    static func volumeSpan(for image: NSImage?) -> CGFloat {
        coverSize(for: image).height + stackGap + 26
    }
    static let titleFont = Font.subheadline.weight(.semibold)
    static var titleNSFont: NSFont {
        .systemFont(
            ofSize: NSFont.preferredFont(forTextStyle: .subheadline).pointSize,
            weight: .semibold
        )
    }
}

struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let _ = TransportUI.shared.cover
        let art = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath)
        return VStack(alignment: .leading, spacing: MenuBarForm.stackGap) {
            Button {
                MainWindowController.shared.reopen(using: openWindow)
            } label: {
                MarqueeTitle(
                    text: title,
                    font: MenuBarForm.titleFont,
                    color: titleIsError ? Theme.danger : Theme.text
                )
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
            }
            .buttonStyle(.plain)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .accessibilityLabel("Open Nightdeck, \(title)")
            if let alert {
                Text(alert)
                    .font(.caption2)
                    .foregroundStyle(Theme.danger)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            HStack(alignment: .top, spacing: MenuBarForm.columnGap) {
                VStack(alignment: .leading, spacing: MenuBarForm.stackGap) {
                    MiniCover(side: MenuBarForm.cover)
                    HStack(spacing: MenuBarForm.buttonGap) {
                        SymbolButton(
                            systemName: DeckSymbol.previous,
                            help: "Previous",
                            scale: .compact,
                            prominent: true,
                            enabled: model.connected,
                            action: model.previous
                        )
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.22)))
                        SymbolButton(
                            systemName: model.status.state.isPlaying ? DeckSymbol.pause : DeckSymbol.play,
                            help: model.status.state.isPlaying ? "Pause" : "Play",
                            scale: .compact,
                            prominent: true,
                            enabled: model.connected,
                            action: model.togglePlayPause
                        )
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.22)))
                        SymbolButton(
                            systemName: DeckSymbol.next,
                            help: "Next",
                            scale: .compact,
                            prominent: true,
                            enabled: model.connected,
                            action: model.next
                        )
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.22)))
                    }
                    .controlSize(.small)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(alignment: .topLeading)
                VolumeBlock(
                    status: model.status,
                    connected: model.connected,
                    compact: true,
                    span: MenuBarForm.volumeSpan(for: art)
                )
            }
            SeekBlock(status: model.status, connected: model.connected, compact: true)
        }
        .preferredColorScheme(.dark)
        .padding(MenuBarForm.pad)
        .frame(width: MenuBarForm.width, alignment: .leading)
        .clipped()
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }

    private var title: String {
        if !model.status.title.isEmpty { return model.status.title }
        if let error = model.lastError { return error }
        if model.host.isEmpty { return "Choose a player" }
        if !model.connected { return "Connecting to \(model.host)…" }
        return "Nothing playing"
    }

    /// The title slot is the error only when nothing is playing. Otherwise the error is its own line.
    private var titleIsError: Bool {
        guard let error = model.lastError else { return false }
        return model.status.title.isEmpty && title == error
    }

    /// One line, and only while a title is showing and a command failed. Not the artist or the host.
    private var alert: String? {
        guard let error = model.lastError, !model.status.title.isEmpty else { return nil }
        return error
    }
}

/// Reuses the Now Playing cover cache. No extra polling. The frame hugs the
/// artwork's aspect ratio so the whole image is visible, with no crop or letterbox.
private struct MiniCover: View {
    var side: CGFloat
    @Environment(AppModel.self) private var model

    var body: some View {
        let _ = TransportUI.shared.cover
        let image = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath)
        let size = MenuBarForm.coverSize(for: image)
        Group {
            if let image {
                let pixels = MenuBarForm.coverPixels(of: image)
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(pixels.width / max(pixels.height, 1), contentMode: .fit)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.45, weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .fixedSize()
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .accessibilityLabel("Album art")
        .task(id: "\(model.host):\(model.port)|\(model.status.imagePath)") {
            let path = model.status.imagePath
            let host = model.host
            let port = model.port
            let ui = TransportUI.shared
            guard path != ui.coverPath else { return }
            if path.isEmpty {
                ui.coverPath = ""
                ui.cover = nil
                return
            }
            let image = await ArtCache.shared.image(host: host, port: port, path: path) { await model.artwork(path: $0) }
            guard !Task.isCancelled, model.status.imagePath == path, model.host == host, model.port == port else { return }
            guard let image else { return }
            ui.coverPath = path
            ui.cover = image
        }
    }
}

/// Continuous leftward marquee. Two copies of the title (text + gap + text)
/// roll at a steady speed with no pause or bounce. The offset is `time` modulo
/// `(textWidth + gap)`, so a Core Animation repeat cannot leave the first copy
/// off-screen. A 30 fps timer runs only while the popover is visible; short
/// titles stay still.
private struct MarqueeTitle: NSViewRepresentable {
    var text: String
    var font: Font
    var color: Color

    func makeNSView(context: Context) -> MarqueeField {
        MarqueeField()
    }

    func updateNSView(_ view: MarqueeField, context: Context) {
        view.apply(text: text, font: MenuBarForm.titleNSFont, color: NSColor(color))
    }

    /// Use the title slot's proposed width, not the natural text width, so the
    /// field clips to the popover and the loop distance stays `text + gap`.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarqueeField, context: Context) -> CGSize {
        let height = nsView.intrinsicContentSize.height
        if let width = proposal.width, width.isFinite, width > 0 {
            return CGSize(width: width, height: height)
        }
        return CGSize(width: max(nsView.bounds.width, 0), height: height)
    }
}

private final class MarqueeField: NSView {
    private let scroller = NSView()
    private let first = NSTextField(labelWithString: "")
    private let second = NSTextField(labelWithString: "")
    private var observer: NSObjectProtocol?
    private var visibleObservation: NSKeyValueObservation?
    private var timer: Timer?
    private var startTime: TimeInterval = 0
    private var wasShown = false
    private var textWidth: CGFloat = 0
    private var token = ""
    private let gap = MenuBarForm.marqueeGap
    private let tickInterval: TimeInterval = 1.0 / 30.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        scroller.wantsLayer = true
        addSubview(scroller)
        for label in [first, second] {
            label.drawsBackground = false
            label.isBordered = false
            label.isEditable = false
            label.isSelectable = false
            label.lineBreakMode = .byClipping
            scroller.addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override var intrinsicContentSize: NSSize {
        let font = MenuBarForm.titleNSFont
        return NSSize(width: NSView.noIntrinsicMetric, height: ceil(font.ascender - font.descender))
    }

    func apply(text: String, font: NSFont, color: NSColor) {
        for label in [first, second] {
            if label.stringValue != text { label.stringValue = text }
            label.font = font
            label.textColor = color
        }
        first.sizeToFit()
        let measured = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        textWidth = max(measured, ceil(first.frame.width)) + 6
        needsLayout = true
        syncRunning()
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        first.frame = NSRect(x: 0, y: 0, width: textWidth, height: height)
        second.frame = NSRect(x: textWidth + gap, y: 0, width: textWidth, height: height)
        scroller.frame.size = NSSize(width: textWidth * 2 + gap, height: height)
        syncRunning()
        applyOffset()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        visibleObservation = nil
        if let window {
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                DispatchQueue.main.async { self?.syncRunning() }
            }
            visibleObservation = window.observe(\.isVisible, options: [.initial, .new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.syncRunning() }
            }
        }
        if window == nil {
            stopTimer()
        }
        token = ""
        wasShown = false
        syncRunning()
    }

    /// Animate only while the popover window is showing.
    private var isShown: Bool {
        window?.isVisible == true
    }

    private var overflows: Bool {
        bounds.width > 1 && textWidth > bounds.width + 1
    }

    private func syncRunning() {
        let shown = isShown
        let next = "\(first.stringValue)|\(Int(textWidth))|\(Int(bounds.width))"
        guard shown, overflows else {
            stopTimer()
            startTime = 0
            wasShown = false
            token = next
            second.isHidden = true
            applyOffset()
            return
        }
        second.isHidden = false
        let titleChanged = token != next
        token = next
        if !wasShown || titleChanged {
            startTime = CACurrentMediaTime()
            wasShown = true
        }
        startTimerIfNeeded()
        applyOffset()
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.applyOffset() }
        }
        timer.tolerance = tickInterval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func applyOffset() {
        let elapsed = startTime == 0 ? 0 : CACurrentMediaTime() - startTime
        let x = MenuBarForm.marqueeOffset(
            elapsed: elapsed,
            textWidth: textWidth,
            slotWidth: bounds.width
        )
        if scroller.frame.origin != NSPoint(x: x, y: 0) {
            scroller.frame.origin = NSPoint(x: x, y: 0)
        }
    }
}
