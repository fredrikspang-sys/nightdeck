import Foundation
import Testing
@testable import NightdeckCore

@Test func repeatCyclesOffQueueTrack() {
    #expect(RepeatMode.off.next == .queue)
    #expect(RepeatMode.queue.next == .track)
    #expect(RepeatMode.track.next == .off)
    #expect(RepeatMode.unknown.next == .queue)
    #expect(RepeatMode.queue.label == "Queue")
}

@Test func seekableNeedsDurationAndPermission() {
    #expect(PlayerStatus(total: 200, canSeek: true).seekable)
    #expect(!PlayerStatus(total: 200, canSeek: false).seekable)
    #expect(!PlayerStatus(total: 0, canSeek: true).seekable)
    #expect(!PlayerStatus().seekable)
}

@Test func progressInterpolatesOnlyWhilePlaying() {
    let start = Date(timeIntervalSince1970: 100)
    var status = PlayerStatus(state: .play, seconds: 10, total: 30, receivedAt: start)
    #expect(status.interpolatedSeconds(at: start.addingTimeInterval(4)) == 14)
    #expect(status.interpolatedSeconds(at: start.addingTimeInterval(100)) == 30)
    status.state = .pause
    #expect(status.interpolatedSeconds(at: start.addingTimeInterval(4)) == 10)
}

@Test func queueURLRewritesMatchBluplay() {
    let play = "/Add?playnow=1&file=a"
    #expect(QueueActions.playNowURL(play) == "/Add?playnow=1&file=a&clear=0&where=next")
    #expect(QueueActions.addLastURL(play) == "/Add?playnow=-1&file=a&where=last")
    #expect(queueMoveDestination(from: 0, toOffset: 3) == 2)
    #expect(queueMoveDestination(from: 3, toOffset: 1) == 1)
}

@Test func formatLabelParsesStreamFormat() {
    #expect(bluosFormatText(file: "/m/a.flac", streamFormat: "FLAC 16/44.1", quality: "cd") == "FLAC 16 bit 44.1 kHz")
    #expect(bluosFormatText(file: "", streamFormat: "AAC 128 kb/s", quality: "") == "AAC 128 kbps")
    #expect(bluosFormatText(file: "/m/a.mp3", streamFormat: "", quality: "320") == "MP3 320 kbps")
}

@Test func browseKeyKeepsPercentEscapesAndPlus() {
    let key = "LocalMusic:Song/%2Flibrary/v1?expr=a+b"
    let path = BluOSURL.browsePath(key: key, query: "C++")
    let url = BluOSURL.resolve(host: "127.0.0.1", port: 11000, pathOrURL: path)
    let absolute = url?.absoluteString ?? ""
    let raw = absolute.split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
    #expect(!raw.contains("+"))
    #expect(raw.contains("%2B"))
    #expect(raw.contains("%252F"))
    func once(_ pair: String) -> String {
        let value = pair.split(separator: "=", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
        return value.removingPercentEncoding ?? value
    }
    let parts = raw.split(separator: "&").map(String.init)
    #expect(parts.contains { once($0) == key })
    #expect(parts.contains { once($0) == "C++" })
}

@Test func playPathUnwrapsOfficialPrfLinksAndLeavesOthersAlone() {
    let official = "/ui/prf?a=1&t=1&u=%2FAdd%3Fplaynow%3D1%26file%3DYTM%253Atracks%252Ftrack001"
    #expect(BluOSURL.playPath(official) == "/Add?playnow=1&file=YTM%3Atracks%2Ftrack001")
    let mock = "/ui/prf?u=/Add?playnow=1&file=YTM:tracks/track001"
    #expect(BluOSURL.playPath(mock) == "/Add?playnow=1&file=YTM:tracks/track001")
    let load = "/ui/prf?u=%2FLoad%3Fservice%3DYTM%26id%3DYTM%253Amix%253Aplaylists%252Fexample"
    #expect(BluOSURL.playPath(load) == "/Load?service=YTM&id=YTM%3Amix%3Aplaylists%2Fexample")
    let plain = "/Add?playnow=1&file=YTM%3Atracks%2Ftrack001"
    #expect(BluOSURL.playPath(plain) == plain)
    let action = "/ui/action?Cfilter=YTM-0~music"
    #expect(BluOSURL.playPath(action) == action)
    #expect(BluOSURL.playPath("/Play") == "/Play")
    #expect(BluOSURL.playPath("/ui/prf") == "/ui/prf")
}

@Test func resolvesArtworkAndActionURLs() {
    let action = BluOSURL.resolve(host: "127.0.0.1", port: 11000, pathOrURL: "/Add?playnow=-1&file=%2Fsong.flac")
    #expect(action?.absoluteString == "http://127.0.0.1:11000/Add?playnow=-1&file=%2Fsong.flac")
    let space = BluOSURL.resolve(host: "10.0.0.2", port: 11000, pathOrURL: "/Artwork?fn=a b")
    #expect(space?.absoluteString.contains("a%20b") == true)
    let same = BluOSURL.resolve(host: "10.0.0.8", port: 11000, pathOrURL: "http://10.0.0.8:11004/art")
    #expect(same?.host == "10.0.0.8")
    #expect(same?.port == 11004)
    let foreign = BluOSURL.resolve(host: "10.0.0.2", port: 11000, pathOrURL: "http://10.0.0.8:11004/art")
    #expect(foreign == nil)
    let artwork = BluOSURL.resolve(
        host: "10.0.0.2",
        port: 11000,
        pathOrURL: "https://i.ytimg.com/vi/x.jpg",
        remoteHTTPS: true
    )
    #expect(artwork?.host == "i.ytimg.com")
    let remoteAction = BluOSURL.resolve(host: "10.0.0.2", port: 11000, pathOrURL: "https://i.ytimg.com/vi/x.jpg")
    #expect(remoteAction == nil)
    let tagged = BluOSURL.resolve(host: "10.0.0.8", port: 11000, pathOrURL: "http://user:secret@10.0.0.8/art")
    #expect(tagged?.user == nil)
    #expect(tagged?.host == "10.0.0.8")
}
