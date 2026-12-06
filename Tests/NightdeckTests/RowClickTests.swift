import AppKit
import Foundation
import Testing
@testable import Nightdeck
@testable import NightdeckCore

@Test func libraryTracksPlayOnDoubleClickAndFoldersDoNot() {
    let track = BrowseItem(type: "track", text: "Song", playURL: "/Add?playnow=1&file=a")
    #expect(track.playsOnDoubleClick)
    #expect(!track.opensInBrowser)

    let bare = BrowseItem(type: "track", text: "Song")
    #expect(bare.playsOnDoubleClick)

    let album = BrowseItem(type: "album", text: "Alpha", browseKey: "ALB:0")
    #expect(!album.playsOnDoubleClick)
    #expect(album.opensInBrowser)

    let artist = BrowseItem(type: "artist", text: "Artist", browseKey: "ART:0")
    #expect(!artist.playsOnDoubleClick)

    let section = BrowseItem(type: "section", text: "A")
    #expect(!section.playsOnDoubleClick)

    let station = BrowseItem(type: "radio", text: "Station", playURL: "/Play?url=s")
    #expect(station.playsOnDoubleClick)
}

@Test @MainActor func clickGateIgnoresASecondPlayOfTheSameRow() {
    ClickGate.reset()
    defer { ClickGate.reset() }
    ClickGate.interval = 5
    var plays: [String] = []
    ClickGate.play(id: "a") { plays.append("a1") }
    ClickGate.play(id: "a") { plays.append("a2") }
    #expect(plays == ["a1"])
    ClickGate.play(id: "b") { plays.append("b") }
    #expect(plays == ["a1", "b"])
    ClickGate.interval = 0
    ClickGate.play(id: "b") { plays.append("b2") }
    #expect(plays == ["a1", "b", "b2"])
}
