import AppKit
import Testing
@testable import Nightdeck

@Suite
@MainActor
struct NowPlayingCoverFitTests {
    private let spacing: CGFloat = 28
    private let aspect: CGFloat = 16.0 / 9.0

    @Test func wideCoverBesideClearsTheHeadlineColumn() {
        let contentW: CGFloat = 1000
        let art = NowPlayingCoverFit.box(side: 280, aspect: aspect, limit: contentW)
        let beside = NowPlayingCoverFit.fitsBeside(
            contentW: contentW,
            coverWidth: art.width,
            columnSpacing: spacing,
            title: "Blue Monk",
            artist: "Thelonious Monk",
            subtitle: "Monk's Dream"
        )
        #expect(beside)
        let linesX = NowPlayingCoverFit.linesX(coverWidth: art.width, columnSpacing: spacing, beside: beside)
        #expect(linesX >= art.width + spacing)
        #expect(linesX < contentW)
        #expect(art.width <= contentW)
        #expect(abs(art.side - 280) < 0.01)
        #expect(abs(art.width - 280 * aspect) < 0.01)
        #expect(abs(art.width / art.side - aspect) < 0.01)
    }

    @Test func wideCoverStacksWhenTheSlotBesideItIsTooNarrow() {
        // A square 280 pt cover still leaves a readable slot. 16:9 at the same height does not.
        let contentW: CGFloat = 560
        let square = NowPlayingCoverFit.box(side: 280, aspect: 1, limit: contentW)
        let wide = NowPlayingCoverFit.box(side: 280, aspect: aspect, limit: contentW)
        #expect(wide.width <= contentW + 0.01)
        #expect(wide.width > square.width + 100)
        #expect(NowPlayingCoverFit.fitsBeside(
            contentW: contentW,
            coverWidth: square.width,
            columnSpacing: spacing,
            title: "Blue Monk",
            artist: "Thelonious Monk",
            subtitle: "Monk's Dream"
        ))
        #expect(!NowPlayingCoverFit.fitsBeside(
            contentW: contentW,
            coverWidth: wide.width,
            columnSpacing: spacing,
            title: "Blue Monk",
            artist: "Thelonious Monk",
            subtitle: "Monk's Dream"
        ))
        let linesX = NowPlayingCoverFit.linesX(coverWidth: wide.width, columnSpacing: spacing, beside: false)
        #expect(linesX == 0)
    }

    @Test func wideCoverShrinksToStayInsideTheContentWidth() {
        let capped = NowPlayingCoverFit.box(side: 280, aspect: aspect, limit: 320)
        #expect(abs(capped.width - 320) < 0.01)
        #expect(abs(capped.side - 320 / aspect) < 0.01)
        #expect(capped.width <= 320)
        #expect(!NowPlayingCoverFit.fitsBeside(
            contentW: 320,
            coverWidth: capped.width,
            columnSpacing: spacing,
            title: "Blue Monk",
            artist: "Thelonious Monk",
            subtitle: "Monk's Dream"
        ))
        let square = NowPlayingCoverFit.box(side: 280, aspect: 1, limit: 900)
        #expect(square.side == 280)
        #expect(square.width == 280)
        let portrait = NowPlayingCoverFit.box(side: 280, aspect: 2.0 / 3.0, limit: 900)
        #expect(portrait.side == 280)
        #expect(portrait.width == 280)
        let broken = NowPlayingCoverFit.box(side: 280, aspect: .nan, limit: 900)
        #expect(broken.width == 280)
        #expect(broken.side == 280)
    }
}
