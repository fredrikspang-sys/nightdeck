import AppKit
import Testing
@testable import Nightdeck
@testable import NightdeckCore

@Suite
@MainActor
struct FormatTextMergeTests {
    @Test func mergeKeepsFormatTextWhenTheSameTrackRebuffers() {
        let model = AppModel()
        defer { model.endPreview() }
        let playing = track(album: "Example Album", seconds: 12, volume: 40)
        model.previewStatus(playing)

        var seek = playing
        seek.streamFormat = ""
        seek.quality = ""
        seek.formatText = ""
        seek.album = ""
        seek.seconds = 80
        seek.volume = 15
        seek.etag = "rebuffer"

        let merged = model.merge(seek)
        #expect(merged.formatText == "AAC 256 kbps")
        #expect(merged.streamFormat == "AAC 256\u{2009}kb/s")
        #expect(merged.quality == "256")
        #expect(merged.album == "")
        #expect(merged.seconds == 80)
        #expect(merged.volume == 15)
        #expect(merged.etag == "rebuffer")
        #expect(merged.file == playing.file)
        #expect(merged.title == playing.title)
    }

    @Test func mergeTakesANewFormatForTheSameTrack() {
        let model = AppModel()
        defer { model.endPreview() }
        model.previewStatus(track())

        var updated = track()
        updated.streamFormat = "AAC 128 kb/s"
        updated.quality = "128"
        updated.formatText = "AAC 128 kbps"
        updated.seconds = 90

        let merged = model.merge(updated)
        #expect(merged.formatText == "AAC 128 kbps")
        #expect(merged.streamFormat == "AAC 128 kb/s")
        #expect(merged.quality == "128")
        #expect(merged.seconds == 90)
    }

    @Test func mergeDropsFormatTextWhenTheTrackChangesOrStops() {
        let model = AppModel()
        defer { model.endPreview() }
        let playing = track()
        model.previewStatus(playing)

        var retitled = playing
        retitled.title = "Other Track"
        retitled.formatText = ""
        retitled.streamFormat = ""
        retitled.quality = ""
        let otherTitle = model.merge(retitled)
        #expect(otherTitle.formatText == "")
        #expect(otherTitle.streamFormat == "")
        #expect(otherTitle.quality == "")

        var skipped = playing
        skipped.song = 4
        skipped.file = "YTM:tracks/track004"
        skipped.title = "Next"
        skipped.formatText = "FLAC 16 bit 44.1 kHz"
        skipped.streamFormat = "FLAC 16/44.1"
        skipped.quality = "cd"
        let nextSong = model.merge(skipped)
        #expect(nextSong.formatText == "FLAC 16 bit 44.1 kHz")
        #expect(nextSong.streamFormat == "FLAC 16/44.1")
        #expect(nextSong.quality == "cd")

        model.previewStatus(playing)
        var otherFile = playing
        otherFile.file = "YTM:tracks/track009"
        otherFile.formatText = ""
        otherFile.streamFormat = ""
        otherFile.quality = ""
        #expect(model.merge(otherFile).formatText == "")

        var otherPlaylist = playing
        otherPlaylist.playlistID = "10"
        otherPlaylist.formatText = ""
        otherPlaylist.streamFormat = ""
        otherPlaylist.quality = ""
        #expect(model.merge(otherPlaylist).formatText == "")

        var stopped = playing
        stopped.state = .stop
        stopped.formatText = ""
        stopped.streamFormat = ""
        stopped.quality = ""
        let stop = model.merge(stopped)
        #expect(stop.formatText == "")
        #expect(stop.streamFormat == "")
        #expect(stop.quality == "")

        var empty = playing
        empty.title = ""
        empty.song = -1
        empty.file = ""
        empty.state = .stop
        empty.formatText = ""
        empty.streamFormat = ""
        empty.quality = ""
        #expect(model.merge(empty).formatText == "")

        model.previewStatus(PlayerStatus())
        var first = playing
        first.formatText = ""
        first.streamFormat = ""
        first.quality = ""
        #expect(model.merge(first).formatText == "")
    }
}

private func track(album: String = "", seconds: Int = 12, volume: Int = 40) -> PlayerStatus {
    PlayerStatus(
        etag: "e1",
        state: .play,
        title: "Example Track",
        artist: "Example Artist",
        album: album,
        volume: volume,
        seconds: seconds,
        total: 230,
        song: 0,
        playlistID: "9",
        streamFormat: "AAC 256\u{2009}kb/s",
        quality: "256",
        formatText: "AAC 256 kbps",
        file: "YTM:tracks/track001",
        service: "YTM",
        canSeek: true
    )
}
