import AppKit
import CoreText
import NightdeckCore
import SwiftUI

@MainActor
@Observable
final class TransportUI {
    static let shared = TransportUI()
    var seeking = false
    var seek = 0.0
    var adjustingVolume = false
    var volume = 0.0
    var cover: NSImage?
    var coverPath = ""

    /// Level and player captured when a drag starts. Mouse-up compares against this,
    /// not against a volume the model may already have stored optimistically.
    var volumeBaseline: Int?
    var volumeHost = ""
    var volumePort = 0

    /// Playhead and player captured when a scrub starts. Mouse-up compares against this.
    var seekBaseline: Double?
    var seekHost = ""
    var seekPort = 0
    /// Time under the pointer. Nil when the pointer is elsewhere.
    var seekHover: Double?

    /// Drop a drag, a seek, and the previous player's cover. Does not send a command.
    func resetTransient() {
        seeking = false
        adjustingVolume = false
        volumeBaseline = nil
        volumeHost = ""
        volumePort = 0
        seekBaseline = nil
        seekHost = ""
        seekPort = 0
        seekHover = nil
        seek = 0
        volume = 0
        cover = nil
        coverPath = ""
    }
}

/// Banner, cover, the song lines, and the controls. The lines sit beside the cover when the
/// title fits in the slot between the art and the volume column. Artist and the album line
/// are one row each, so play and stop do not move that choice.
/// Otherwise they sit under the cover. The cover is at most 280 pt tall. Wide artwork is
/// wider than that, and the lines start after its real width. It shrinks when the column
/// is short or narrow, and it does not grow to fill a tall window. The volume column is
/// the last child. Mute and the level sit above the fader, whose top lines up with the
/// seek bar and whose bottom lines up with the transport buttons.
private struct NowPlayingColumn: Layout {
    var title: String
    var artist: String
    var subtitle: String
    /// Width / height of the cover. Square and portrait art use 1.
    var coverAspect: CGFloat = 1
    var spacing: CGFloat = 22
    var maxSide: CGFloat = 280
    var columnSpacing: CGFloat = 28
    var volumeGap: CGFloat = 16

    private struct Plan {
        var beside: Bool
        var bannerH: CGFloat
        var side: CGFloat
        var coverW: CGFloat
        var linesW: CGFloat
        var headH: CGFloat
        var seekH: CGFloat
        var controlsW: CGFloat
        var controlsH: CGFloat
        var volumeW: CGFloat
        var volumeH: CGFloat
        var volumeY: CGFloat
        var yCover: CGFloat
        var yHeadline: CGFloat
        var ySeek: CGFloat
        var yControls: CGFloat
        var total: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 6 else {
            return CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
        }
        let width = proposal.width ?? 860
        let offered = proposal.height.map { $0.isFinite ? $0 : 4_000 } ?? 4_000
        let plan = arrange(width: width, limit: offered, subviews: subviews)
        if let limit = proposal.height, limit.isFinite, limit < plan.total {
            return CGSize(width: width, height: limit)
        }
        return CGSize(width: width, height: plan.total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 6, bounds.width > 1, bounds.height > 1 else { return }
        let plan = arrange(width: bounds.width, limit: bounds.height, subviews: subviews)
        let x = bounds.minX
        if plan.bannerH > 0.5 {
            subviews[0].place(
                at: CGPoint(x: x, y: bounds.minY),
                proposal: ProposedViewSize(width: bounds.width, height: plan.bannerH)
            )
        }
        let yCover = bounds.minY + plan.yCover
        subviews[1].place(
            at: CGPoint(x: x, y: yCover),
            proposal: ProposedViewSize(width: plan.coverW, height: plan.side)
        )
        let linesX = x + NowPlayingCoverFit.linesX(
            coverWidth: plan.coverW,
            columnSpacing: columnSpacing,
            beside: plan.beside
        )
        subviews[2].place(
            at: CGPoint(x: linesX, y: bounds.minY + plan.yHeadline),
            proposal: ProposedViewSize(width: plan.linesW, height: plan.headH)
        )
        subviews[3].place(
            at: CGPoint(x: linesX, y: bounds.minY + plan.ySeek),
            proposal: ProposedViewSize(width: plan.linesW, height: plan.seekH)
        )
        subviews[4].place(
            at: CGPoint(x: x, y: bounds.minY + plan.yControls),
            proposal: ProposedViewSize(width: plan.controlsW, height: plan.controlsH)
        )
        subviews[5].place(
            at: CGPoint(x: bounds.maxX - plan.volumeW, y: bounds.minY + plan.volumeY),
            proposal: ProposedViewSize(width: plan.volumeW, height: plan.volumeH)
        )
    }

    /// Two passes: the fader column depends on its height, and that height depends on the text width.
    private func arrange(width: CGFloat, limit: CGFloat, subviews: Subviews) -> Plan {
        let seed = VolumeForm.metrics(compact: false, span: VolumeForm.windowTrackCap).column
        let draft = measure(width: width, limit: limit, volumeW: seed, subviews: subviews)
        let fitted = VolumeForm.metrics(compact: false, span: draft.volumeH).column
        let second = measure(width: width, limit: limit, volumeW: fitted, subviews: subviews)
        let need = VolumeForm.metrics(compact: false, span: second.volumeH).column
        if need <= second.volumeW + 0.5 { return second }
        return measure(width: width, limit: limit, volumeW: need, subviews: subviews)
    }

    private func measure(width: CGFloat, limit: CGFloat, volumeW: CGFloat, subviews: Subviews) -> Plan {
        let bannerH = height(of: subviews[0], width: width)
        let bannerGap: CGFloat = bannerH > 0.5 ? spacing : 0
        let contentW = max(0, width - volumeW - volumeGap)
        let beside = fitsBeside(contentW: contentW)
        if !beside {
            return stacked(contentW: contentW, volumeW: volumeW, bannerH: bannerH, bannerGap: bannerGap, limit: limit, subviews: subviews)
        }
        return sideBySide(contentW: contentW, volumeW: volumeW, bannerH: bannerH, bannerGap: bannerGap, limit: limit, subviews: subviews)
    }

    /// Title and artist under the cover, then the seek bar and album line. Same stack as before the fit check.
    private func stacked(
        contentW: CGFloat,
        volumeW: CGFloat,
        bannerH: CGFloat,
        bannerGap: CGFloat,
        limit: CGFloat,
        subviews: Subviews
    ) -> Plan {
        let width = max(contentW, 1)
        let headH = height(of: subviews[2], width: width)
        let seekH = height(of: subviews[3], width: width)
        let linesGap: CGFloat = headH > 0.5 && seekH > 0.5 ? spacing : 0
        let linesH = headH + linesGap + seekH
        let controlsH = height(of: subviews[4], width: width)
        let between: CGFloat = linesH > 0.5 && controlsH > 0.5 ? spacing : 0
        let bodyH = linesH + between + controlsH
        let room = max(0, limit - bannerH - bannerGap)
        // The lines under the cover keep their height. A short window shrinks the art first.
        let sideRoom = max(0, room - bodyH - (bodyH > 0.5 ? spacing : 0))
        let art = coverBox(side: min(maxSide, sideRoom, contentW), limit: contentW)
        let side = art.side
        let gap: CGFloat = side > 0.5 && bodyH > 0.5 ? spacing : 0
        let yCover = bannerH + bannerGap
        let yHeadline = yCover + side + gap
        let ySeek = yHeadline + headH + linesGap
        let yControls = ySeek + seekH + between
        let placed = volumeSlot(yCover: yCover, ySeek: ySeek, yBottom: yControls + controlsH)
        return Plan(
            beside: false,
            bannerH: bannerH,
            side: side,
            coverW: art.width,
            linesW: contentW,
            headH: headH,
            seekH: seekH,
            controlsW: contentW,
            controlsH: controlsH,
            volumeW: volumeW,
            volumeH: placed.height,
            volumeY: placed.y,
            yCover: yCover,
            yHeadline: yHeadline,
            ySeek: ySeek,
            yControls: yControls,
            total: yControls + controlsH
        )
    }

    /// Headline and seek in the slot to the right of a full-size cover. The controls stay underneath.
    private func sideBySide(
        contentW: CGFloat,
        volumeW: CGFloat,
        bannerH: CGFloat,
        bannerGap: CGFloat,
        limit: CGFloat,
        subviews: Subviews
    ) -> Plan {
        let full = coverBox(side: min(maxSide, contentW), limit: contentW)
        let linesW = max(0, contentW - full.width - columnSpacing)
        let slot = max(linesW, 1)
        let headH = height(of: subviews[2], width: slot)
        let seekH = height(of: subviews[3], width: slot)
        let linesGap: CGFloat = headH > 0.5 && seekH > 0.5 ? spacing : 0
        let linesH = headH + linesGap + seekH
        let controlsH = height(of: subviews[4], width: max(contentW, 1))
        let controlsGap: CGFloat = controlsH > 0.5 ? spacing : 0
        let room = max(0, limit - bannerH - bannerGap - controlsGap - controlsH)
        let aspect = full.side > 0.5 ? full.width / full.side : 1
        let widthBudget = max(0, contentW - columnSpacing - linesW)
        let sideCap = widthBudget / max(aspect, 1)
        var side = min(maxSide, room, max(0, sideCap))
        let row = min(room, max(side, linesH))
        side = min(side, row)
        let art = coverBox(side: side, limit: max(widthBudget, 0))
        let yCover = bannerH + bannerGap
        let yControls = yCover + row + controlsGap
        let placed = volumeSlot(yCover: yCover, ySeek: yCover + headH + linesGap, yBottom: yControls + controlsH)
        return Plan(
            beside: true,
            bannerH: bannerH,
            side: art.side,
            coverW: art.width,
            linesW: max(0, contentW - art.width - columnSpacing),
            headH: headH,
            seekH: seekH,
            controlsW: contentW,
            controlsH: controlsH,
            volumeW: volumeW,
            volumeH: placed.height,
            volumeY: placed.y,
            yCover: yCover,
            yHeadline: yCover,
            ySeek: yCover + headH + linesGap,
            yControls: yControls,
            total: yControls + controlsH
        )
    }

    /// Mute and the level sit just above the seek bar. The fader runs from the
    /// seek bar down to the transport row. If the space above the seek bar is
    /// tight, the column starts at the cover and the fader may start a little low.
    private func volumeSlot(yCover: CGFloat, ySeek: CGFloat, yBottom: CGFloat) -> (y: CGFloat, height: CGFloat) {
        let chrome = VolumeForm.windowChrome
        let y = max(yCover, ySeek - chrome)
        return (y, max(0, yBottom - y))
    }

    /// The slot is the width left beside the cover's real width, between the art and the fader.
    /// Wide art leaves less room than a square, so the lines move under the cover instead of overlapping it.
    private func fitsBeside(contentW: CGFloat) -> Bool {
        let cover = coverBox(side: min(maxSide, max(contentW, 0)), limit: max(contentW, 0))
        return NowPlayingCoverFit.fitsBeside(
            contentW: contentW,
            coverWidth: cover.width,
            columnSpacing: columnSpacing,
            title: title,
            artist: artist,
            subtitle: subtitle
        )
    }

    private func coverBox(side: CGFloat, limit: CGFloat) -> NowPlayingCoverBox {
        NowPlayingCoverFit.box(side: side, aspect: coverAspect, limit: limit)
    }

    private func height(of subview: LayoutSubview, width: CGFloat) -> CGFloat {
        subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }
}

/// Height and width of one cover. `side` is the height. Square art has `width == side`.
struct NowPlayingCoverBox: Equatable {
    var side: CGFloat
    var width: CGFloat
}

/// Cover size for the now-playing column. Wide art grows sideways and never past `limit`.
enum NowPlayingCoverFit {
    /// `aspect` is width/height. Ratios at or below 1 stay square.
    static func box(side: CGFloat, aspect: CGFloat, limit: CGFloat) -> NowPlayingCoverBox {
        let ratio = (aspect.isFinite && aspect > 1) ? aspect : 1
        let room = max(0, limit)
        let requested = max(0, side)
        let width = min(requested * ratio, room)
        let fitted = ratio > 0 ? width / ratio : 0
        return NowPlayingCoverBox(side: fitted, width: width)
    }

    /// False when the slot beside a cover this wide cannot show the title.
    static func fitsBeside(
        contentW: CGFloat,
        coverWidth: CGFloat,
        columnSpacing: CGFloat,
        title: String,
        artist: String,
        subtitle: String
    ) -> Bool {
        let slot = contentW - coverWidth - columnSpacing
        return NowPlayingFit.readable(title: title, artist: artist, subtitle: subtitle, slot: slot)
    }

    /// Origin of the title and seek column. Beside the cover this is `coverWidth + columnSpacing`.
    static func linesX(coverWidth: CGFloat, columnSpacing: CGFloat, beside: Bool) -> CGFloat {
        beside ? coverWidth + columnSpacing : 0
    }
}

/// Whether the beside-cover slot can show the title without ellipsis.
/// Artist and the album line are one truncated row, so their text cannot move the column.
private enum NowPlayingFit {
    /// Two lines, matching the title. A third line would ellipsize.
    static let maxLines = 2
    /// Below this the seek bar and a 28 pt title are too narrow to read beside the art.
    static let minSlot: CGFloat = 240

    static func readable(title: String, artist: String, subtitle: String, slot: CGFloat) -> Bool {
        guard slot + 0.5 >= minSlot else { return false }
        // Kept so callers can pass the lines. They no longer choose beside versus stacked.
        _ = (artist, subtitle)
        let titleFont = NSFont.systemFont(ofSize: 28, weight: .semibold)
        return fits(title, font: titleFont, width: slot)
    }

    private static func fits(_ text: String, font: NSFont, width: CGFloat) -> Bool {
        if text.isEmpty { return true }
        guard width > 1 else { return false }
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let setter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
        let path = CGPath(rect: CGRect(x: 0, y: 0, width: width, height: 10_000), transform: nil)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: attributed.length), path, nil)
        let raw = CTFrameGetLines(frame)
        let count = CFArrayGetCount(raw)
        guard count <= maxLines else { return false }
        for index in 0..<count {
            let line = Unmanaged<CTLine>.fromOpaque(CFArrayGetValueAtIndex(raw, index)).takeUnretainedValue()
            let used = CTLineGetTypographicBounds(line, nil, nil, nil)
            if used > width + 1 { return false }
        }
        return true
    }
}

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = model.status
        let ratio = playingAspect()
        VStack(alignment: .leading, spacing: 22) {
            NowPlayingColumn(
                title: shownTitle(status),
                artist: status.artist,
                subtitle: subtitle(status),
                coverAspect: ratio > 1 ? ratio : 1
            ) {
                banner
                cover(ratio)
                headline(status)
                seekLines(status)
                controls(status)
                volumeSlot(status)
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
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
            ui.cover = nil
            let image = await ArtCache.shared.image(host: host, port: port, path: path) { await model.artwork(path: $0) }
            guard !Task.isCancelled, model.status.imagePath == path, model.host == host, model.port == port else { return }
            guard let image else { return }
            ui.coverPath = path
            ui.cover = image
        }
    }

    private var banner: some View {
        // VStack stays one layout child when the message is absent. Group would disappear.
        VStack(alignment: .leading, spacing: 0) {
            if model.host.isEmpty {
                Text("Choose a player")
                    .font(.callout)
                    .foregroundStyle(Theme.secondary)
            } else if !model.connected {
                Text(model.lastError ?? "Connecting to \(model.host)…")
                    .font(.callout)
                    .foregroundStyle(model.lastError == nil ? Theme.secondary : Theme.danger)
            } else if let error = model.lastError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shownTitle(_ status: PlayerStatus) -> String {
        status.title.isEmpty ? "Nothing playing" : status.title
    }

    /// Title and one artist line. The artist row stays when the name is empty, so play and stop
    /// do not change this height.
    private func headline(_ status: PlayerStatus) -> some View {
        let artist = status.artist
        return VStack(alignment: .leading, spacing: 8) {
            Text(shownTitle(status))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(NowPlayingAnchorMark(token: "title"))
            Text(artist.isEmpty ? "\u{00A0}" : artist)
                .font(.title3)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(artist.isEmpty)
                .background(NowPlayingAnchorMark(token: "artist"))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Seek bar and one album/format line. The line stays one row tall when the album
    /// or format is empty, short, or long, so play and stop do not move the cover or the window.
    private func seekLines(_ status: PlayerStatus) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SeekBlock(status: status, connected: model.connected)
            notes(status)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(NowPlayingAnchorMark(token: "seekLines"))
    }

    private func controls(_ status: PlayerStatus) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            transport(status)
                .background(NowPlayingAnchorMark(token: "transport"))
            if let notice = model.notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .accessibilityLabel(notice)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func subtitle(_ status: PlayerStatus) -> String {
        [status.album, status.formatText].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func notes(_ status: PlayerStatus) -> some View {
        let line = subtitle(status)
        return VStack(alignment: .leading, spacing: 6) {
            Text(line.isEmpty ? "\u{00A0}" : line)
                .font(.callout)
                .foregroundStyle(Theme.subtitle)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(line.isEmpty)
                .background(NowPlayingAnchorMark(token: "subtitle"))
            if !model.groupCaption.isEmpty {
                Text(model.groupCaption)
                    .font(.callout)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .accessibilityLabel("Group \(model.groupCaption)")
            }
            if status.indexing > 0 {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Indexing library…")
                        .font(.caption)
                        .foregroundStyle(Theme.accent)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Indexing library")
            }
            if let caption = model.sleepCaption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
                    .lineLimit(2)
                    .truncationMode(.tail)
            }
        }
    }

    private func transport(_ status: PlayerStatus) -> some View {
        HStack(spacing: 14) {
            SymbolButton(systemName: DeckSymbol.previous, help: "Previous", scale: .transport, prominent: true, bordered: true, enabled: model.connected, action: model.previous)
            SymbolButton(
                systemName: status.state.isPlaying ? DeckSymbol.pause : DeckSymbol.play,
                help: status.state.isPlaying ? "Pause" : "Play",
                scale: .transport,
                prominent: true,
                bordered: true,
                enabled: model.connected,
                action: model.togglePlayPause
            )
            SymbolButton(
                systemName: DeckSymbol.stop,
                help: "Stop",
                scale: .transport,
                prominent: true,
                bordered: true,
                enabled: model.connected && status.state != .stop,
                action: model.stopPlayback
            )
            SymbolButton(systemName: DeckSymbol.next, help: "Next", scale: .transport, prominent: true, bordered: true, enabled: model.connected, action: model.next)
            loveButton(status)
            Spacer()
            SymbolButton(
                systemName: DeckSymbol.shuffle,
                help: status.shuffle ? "Shuffle on" : "Shuffle",
                active: status.shuffle,
                bordered: true,
                enabled: model.connected,
                action: model.toggleShuffle
            )
            SymbolButton(
                systemName: status.repeatMode == .track ? DeckSymbol.repeatOne : DeckSymbol.repeatAll,
                help: "Repeat \(status.repeatMode.label)",
                active: status.repeatMode == .queue || status.repeatMode == .track,
                bordered: true,
                enabled: model.connected,
                action: model.cycleRepeat
            )
            SymbolButton(
                systemName: DeckSymbol.sleep,
                help: status.sleepMinutes > 0 ? "Sleep \(status.sleepMinutes)m" : "Sleep",
                caption: status.sleepMinutes > 0 ? "\(status.sleepMinutes)m" : nil,
                active: status.sleepMinutes > 0,
                bordered: true,
                enabled: model.connected,
                action: model.cycleSleep
            )
        }
    }

    /// The love control stays in the row. A stream that gains it on play does not widen the buttons.
    private func loveButton(_ status: PlayerStatus) -> some View {
        let available = !status.loveURL.isEmpty
        let loved = available && (status.loveState == "1" || status.loveState == "true")
        return SymbolButton(
            systemName: loved ? "heart.fill" : "heart",
            help: "Love",
            active: loved,
            bordered: true,
            enabled: model.connected && available,
            action: model.love
        )
        .opacity(available ? 1 : 0)
        .accessibilityHidden(!available)
        .allowsHitTesting(available)
    }

    /// Pixel width/height. Missing art stays square. Reads the shared cover so a new image lays out again.
    private func playingAspect() -> CGFloat {
        let _ = TransportUI.shared.cover
        guard let image = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath) else {
            return 1
        }
        let pixels = MenuBarForm.coverPixels(of: image)
        guard pixels.width > 1, pixels.height > 1 else { return 1 }
        let ratio = pixels.width / pixels.height
        guard ratio.isFinite, ratio > 0 else { return 1 }
        return ratio
    }

    private func cover(_ aspect: CGFloat) -> some View {
        Group {
            let _ = TransportUI.shared.cover
            if let image = ArtCache.shared.displayed(host: model.host, port: model.port, path: model.status.imagePath) {
                let ratio: CGFloat? = aspect > 1 ? aspect : nil
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(ratio, contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 48))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .background(NowPlayingAnchorMark(token: "cover"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Album art")
    }

    private func volumeSlot(_ status: PlayerStatus) -> some View {
        GeometryReader { geo in
            VolumeBlock(
                status: status,
                connected: model.connected,
                span: geo.size.height,
                columnLimit: geo.size.width
            )
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topTrailing)
        }
    }
}

/// Invisible frame used by layout tests. It does not take clicks.
final class NowPlayingAnchor: NSView {
    var token = ""
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private struct NowPlayingAnchorMark: NSViewRepresentable {
    var token: String

    func makeNSView(context: Context) -> NowPlayingAnchor {
        let view = NowPlayingAnchor()
        view.token = token
        return view
    }

    func updateNSView(_ view: NowPlayingAnchor, context: Context) {
        view.token = token
    }
}

enum Clock {
    static func text(_ seconds: Double) -> String {
        let whole = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
