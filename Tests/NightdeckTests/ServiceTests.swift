import Foundation
import Testing
@testable import Nightdeck
@testable import NightdeckCore

private func fixture(_ name: String) throws -> String {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("scripts/fixtures")
        .appendingPathComponent(name)
    return try String(contentsOf: url, encoding: .utf8)
}

private let homeXML = """
<screen id="screen-YTM" version="1" service="YTM" navigationTitle="YouTube Music" navigationIcon="/Sources/images/YTMIcon.png">
  <expiry seconds="3600" onExpiry="refreshWhileVisible"/>
  <selectorMenu menuTitle="Filter">
    <item text="All"><action type="player-link" URI="/ui/action?Cfilter=YTM-0~%40all" refreshScreen="true"/></item>
    <item text="Music" selected="true"><action type="player-link" URI="/ui/action?Cfilter=YTM-0~music" refreshScreen="true"/></item>
    <item text="Podcasts"><action type="player-link" URI="/ui/action?Cfilter=YTM-0~podcast" refreshScreen="true"/></item>
  </selectorMenu>
  <row id="first-0" title="Library">
    <action type="browse" URI="/ui/browseMenuGroup?service=YTM&amp;menuGroupId=YTM-Favourites" resultType="screen"/>
  </row>
  <row id="speed" title="Speed dial">
    <menuAction text="View All"><action type="browse" URI="/ui/BrowseObjects?service=YTM&amp;title=Speed+dial" resultType="screen"/></menuAction>
    <list>
      <item title="Example Track" image="https://i.ytimg.com/vi/track001/hqdefault.jpg" subTitle="Artist" duration="3:50">
        <action type="player-link" URI="/ui/prf?u=/Add?playnow=1&amp;file=YTM:tracks/track001"/>
      </item>
    </list>
  </row>
  <row id="mixed" title="Mixed for you" scrollable="true">
    <largeThumbnail image="https://music.youtube.com/image/mixart?r=example" title="Night mix" subTitle="Always updating.">
      <action type="browse" URI="/ui/browseContext?service=YTM&amp;type=Playlist" resultType="screen"/>
      <playAction type="player-link" URI="/ui/prf?u=/Load?service=YTM&amp;id=YTM:mix:playlists/example"/>
    </largeThumbnail>
  </row>
</screen>
"""

private let albumXML = """
<screen id="screen-YTM-Album" service="YTM" navigationTitle="YouTube Music">
  <header image="https://yt3.googleusercontent.com/example" title="Quiet Ocean" subTitle="Artist" subSubTitle="Single • 3:55">
    <button text="Play all"><action type="player-link" URI="/ui/prf?u=/Add?playnow=1&amp;service=YTM&amp;albumid=releases/abc&amp;shuffle=0"/></button>
    <button text="Shuffle"><action type="player-link" URI="/ui/prf?u=/Add?albumid=releases/abc&amp;playnow=1&amp;shuffle=1"/></button>
  </header>
  <list>
    <item track="1" title="Quiet Ocean" duration="3:55">
      <action type="player-link" URI="/ui/prf?u=/Add?playnow=1&amp;file=YTM:tracks/track002"/>
      <nowPlayingMatch key="fn" value="YTM:tracks/track002"/>
    </item>
  </list>
</screen>
"""

@Test func parsesYouTubeHomeScreen() {
    let screen = BluOSXML.parseScreen(homeXML)
    #expect(screen?.id == "screen-YTM")
    #expect(screen?.service == "YTM")
    #expect(screen?.navigationTitle == "YouTube Music")
    #expect(screen?.expirySeconds == 3600)
    #expect(screen?.filters.map(\.text) == ["All", "Music", "Podcasts"])
    #expect(screen?.filters.first { $0.selected }?.text == "Music")
    #expect(screen?.filters.first { $0.text == "All" }?.actionURI == "/ui/action?Cfilter=YTM-0~%40all")
    #expect(screen?.filters.first { $0.text == "All" }?.refreshScreen == true)
    let library = screen?.rows.first { $0.title == "Library" }
    #expect(library?.cards.isEmpty == true)
    #expect(library?.browseURI == "/ui/browseMenuGroup?service=YTM&menuGroupId=YTM-Favourites")
    let speed = screen?.rows.first { $0.id == "speed" }
    #expect(speed?.scrollable == false)
    #expect(speed?.viewAllURI == "/ui/BrowseObjects?service=YTM&title=Speed+dial")
    #expect(speed?.cards.first?.title == "Example Track")
    #expect(speed?.cards.first?.duration == "3:50")
    #expect(speed?.cards.first?.subtitle == "Artist")
    #expect(speed?.cards.first?.playURI == "/ui/prf?u=/Add?playnow=1&file=YTM:tracks/track001")
    #expect(speed?.cards.first?.image.hasPrefix("https://i.ytimg.com/") == true)
    let mixed = screen?.rows.first { $0.title == "Mixed for you" }
    #expect(mixed?.scrollable == true)
    #expect(mixed?.cards.first?.title == "Night mix")
    #expect(mixed?.cards.first?.subtitle == "Always updating.")
    #expect(mixed?.cards.first?.browseURI == "/ui/browseContext?service=YTM&type=Playlist")
    #expect(mixed?.cards.first?.playURI.contains("/Load?") == true)
}

@Test func parsesYouTubeAlbumScreen() {
    let screen = BluOSXML.parseScreen(albumXML)
    #expect(screen?.header?.title == "Quiet Ocean")
    #expect(screen?.header?.subtitle == "Artist")
    #expect(screen?.header?.subSubtitle == "Single • 3:55")
    #expect(screen?.header?.image.hasPrefix("https://yt3.googleusercontent.com/") == true)
    #expect(screen?.header?.buttons.map(\.text) == ["Play all", "Shuffle"])
    #expect(screen?.header?.buttons.first?.actionURI.contains("shuffle=0") == true)
    #expect(screen?.header?.buttons.last?.actionURI.contains("shuffle=1") == true)
    let track = screen?.rows.first?.cards.first
    #expect(track?.track == "1")
    #expect(track?.title == "Quiet Ocean")
    #expect(track?.duration == "3:55")
    #expect(track?.playURI == "/ui/prf?u=/Add?playnow=1&file=YTM:tracks/track002")
    #expect(track?.nowPlayingMatch == "YTM:tracks/track002")
}

@Test func parsesServiceCatalogEligibilityAndSearch() throws {
    let ytm = """
    <service name="YTM" displayname="YouTube Music" type="CloudService" icon="/Sources/images/YTMIcon.png">
      <menu><search prompt="Search YouTube Music..." parameterName="expr">
        <browseRequest url="/RadioBrowse"/>
      </search></menu>
    </service>
    """
    let xml = try fixture("services.xml").replacingOccurrences(of: "</services>", with: ytm + "</services>")
    let catalog = try #require(BluOSXML.parseServices(xml))
    #expect(catalog.sid == "8")
    #expect(catalog.sidebar.map(\.name) == ["RadioParadise", "TuneIn", "Qobuz", "Airable", "YTM"])
    #expect(catalog.sidebar.map(\.displayName) == ["Radio Paradise", "TuneIn", "Qobuz", "Radio", "YouTube Music"])
    for name in ["BluOS", "LocalMusic", "Alarms", "Capture"] {
        let service = try #require(catalog.services.first { $0.name == name })
        #expect(!service.showsInSidebar)
    }
    #expect(catalog.services.first { $0.name == "Alarms" }?.displayName == "Alarms")
    #expect(catalog.services.first { $0.name == "Capture" }?.displayName == "Capture")
    let qobuz = try #require(catalog.services.first { $0.name == "Qobuz" })
    #expect(qobuz.searchPath(expr: "miles") == "/Search?service=Qobuz&expr=miles")
    #expect(qobuz.searchPrompt == "Search Qobuz...")
    let tune = try #require(catalog.services.first { $0.name == "TuneIn" })
    #expect(tune.searchPath(expr: "news") == "/RadioBrowse?service=TuneIn&expr=news")
    let air = try #require(catalog.services.first { $0.name == "Airable" })
    #expect(air.searchPath(expr: "jazz") == "/Search?service=Airable&expr=jazz")
    let paradise = try #require(catalog.services.first { $0.name == "RadioParadise" })
    #expect(paradise.hasSearch == false)
    #expect(paradise.searchPath(expr: "x") == nil)
    let library = try #require(catalog.services.first { $0.name == "LocalMusic" })
    #expect(library.searchPath(expr: "a b") == "/library/v1/Search?service=LocalMusic&expr=a%20b")
    let youtube = try #require(catalog.services.first { $0.name == "YTM" })
    #expect(youtube.searchPath(expr: "tatry") == "/RadioBrowse?c=topresults&service=YTM&expr=tatry")
    #expect(BluOSXML.parseServices("<error><detail>no</detail></error>") == nil)
}

@Test func youtubeSearchWithoutADirectBrowseRequestUsesTopResults() {
    let xml = """
    <services>
      <service name="YTM" displayname="YouTube Music" type="CloudService">
        <menu><search prompt="Search YouTube Music..." parameterName="expr">
          <menuGroup><menuEntry displayName="Albums"><browseRequest url="/Albums"/></menuEntry></menuGroup>
        </search></menu>
      </service>
    </services>
    """
    let ytm = BluOSXML.parseServices(xml)?.services.first
    #expect(ytm?.hasSearch == true)
    #expect(ytm?.searchPath(expr: "tatry") == "/RadioBrowse?c=topresults&service=YTM&expr=tatry")
}

@Test func parsesTopLevelListsAndPlayAction() throws {
    let tune = try #require(BluOSXML.parseScreen(fixture("bmg-TuneIn.xml")))
    #expect(tune.rows.count == 1)
    #expect(tune.rows[0].title == "")
    #expect(tune.rows[0].id == "TuneIn")
    #expect(tune.rows[0].cards.first?.title == "For You")
    #expect(tune.rows[0].cards.first?.browseURI.contains("/ui/BrowseObjects") == true)
    #expect(tune.rows[0].cards.first?.playURI == "")
    let air = try #require(BluOSXML.parseScreen(fixture("bmg-Airable.xml")))
    #expect(air.navigationTitle == "Radio")
    #expect(air.rows.count == 1)
    #expect(air.rows[0].title == "")
    #expect(air.rows[0].cards.first?.title == "Most popular stations")
    let paradise = try #require(BluOSXML.parseScreen(fixture("bmg-RadioParadise.xml")))
    #expect(paradise.rows.map(\.title) == ["MQA", "CD Quality"])
    #expect(paradise.rows[0].cards.first?.title == "The Main Mix")
    #expect(paradise.rows[0].cards.first?.playURI.contains("/Play?url=RadioParadise") == true)
    #expect(paradise.rows[0].cards.first?.nowPlayingMatch.hasPrefix("RadioParadise:") == true)
    let qobuz = try #require(BluOSXML.parseScreen(fixture("bmg-Qobuz.xml")))
    let albums = try #require(qobuz.rows.first)
    #expect(albums.title == "New Albums")
    #expect(albums.scrollable == true)
    #expect(albums.viewAllURI.contains("/ui/BrowseObjects") == true)
    let card = try #require(albums.cards.first)
    #expect(card.title == "Example Album")
    #expect(card.playURI == "/Add?playnow=1&service=Qobuz&albumid=album001")
    #expect(card.browseURI == "/ui/browseContext?service=Qobuz&title=Example%20Album&type=Album&url=%2FAlbums%3Fservice%3DQobuz%26albumid%3Dalbum001")
    #expect(qobuz.rows.contains { $0.title == "Genres" && !$0.browseURI.isEmpty })
    #expect(qobuz.rows.contains { $0.title == "Favourites" && $0.browseURI.contains("Qobuz-Favourites") })
    #expect(BluOSXML.parseScreen(try fixture("bmg-Alarms.xml")) == nil)
    #expect(BluOSXML.parseScreen(try fixture("bmg-Capture.xml")) == nil)
}

@Test func credentialsAndManageServicesURLs() throws {
    let page = try #require(PlayerWeb.credentialsURL(host: "10.0.0.8", service: "Qobuz"))
    #expect(page.scheme == "http")
    #expect(page.host == "10.0.0.8")
    #expect(page.port == nil)
    #expect(page.path == "/credentials")
    #expect(page.query?.contains("service=Qobuz") == true)
    #expect(page.query?.contains("noheader=1") == true)
    #expect(page.query?.contains("schemaVersion=36") == true)
    #expect(page.query?.contains("playnum=1") == true)
    let catalog = try #require(BluOSXML.parseServices(fixture("services.xml")))
    let manage = try #require(PlayerWeb.manageServicesURL(host: "10.0.0.8", servicesURL: catalog.managePath))
    #expect(manage.scheme == "http")
    #expect(manage.host == "10.0.0.8")
    #expect(manage.port == nil)
    #expect(manage.path == "/services")
    #expect(manage.query?.contains("noheader=1") == true)
    #expect(manage.query?.contains("schemaVersion=35") == true)
    #expect(manage.query?.contains("playnum=1") == true)
    #expect(manage.absoluteString.contains("redirectToCp") == false)
    // No usable href (or a sovi:// one) falls back to the player's own services page.
    for bad in ["/redirectToCp", "/redirectToCp?href=sovi%3A%2F%2Fplayer%2Fservices"] {
        let fallback = try #require(PlayerWeb.manageServicesURL(host: "10.0.0.8", servicesURL: bad))
        #expect(fallback.scheme == "http")
        #expect(fallback.path == "/services")
        #expect(fallback.query?.contains("playnum=1") == true)
    }
}

@Test func statusParsesStreamFormatAndLoveAction() {
    let xml = """
    <status etag="c">
      <actions>
        <action name="love" url="/Action?service=YTM&amp;love=tracks%2Ftrack001" type="thumbs" state="-1" text="Love"/>
        <action name="ban" url="/Action?service=YTM&amp;ban=tracks%2Ftrack001" type="thumbs" state="-1" text="Ban"/>
      </actions>
      <fn>YTM:tracks/track001</fn>
      <quality>256</quality>
      <service>YTM</service>
      <state>play</state>
      <streamFormat>AAC 256\u{2009}kb/s</streamFormat>
    </status>
    """
    let status = BluOSXML.parseStatus(xml)
    #expect(status?.service == "YTM")
    #expect(status?.streamFormat == "AAC 256\u{2009}kb/s")
    #expect(status?.formatText == "AAC 256 kbps")
    #expect(status?.loveURL == "/Action?service=YTM&love=tracks%2Ftrack001")
    #expect(status?.loveState == "-1")
    #expect(status?.file == "YTM:tracks/track001")
    let plain = BluOSXML.parseStatus("<status etag=\"e\"><state>stop</state><streamFormat>FLAC 24/96</streamFormat><fn>/m/a.flac</fn></status>")
    #expect(plain?.loveURL == "")
    #expect(plain?.formatText == "FLAC 24 bit 96 kHz")
}

@Test func searchBrowseBecomesAScreen() {
    let xml = """
    <browse serviceName="YouTube Music"><item text="Example Track" text2="3:50" type="track" playURL="/Add?playnow=1&amp;file=YTM:tracks/track001" image="https://i.ytimg.com/vi/track001/hqdefault.jpg"/></browse>
    """
    let page = BluOSXML.parseBrowse(xml)
    let screen = BluOSXML.screen(from: page ?? BrowsePage(), title: page?.serviceName ?? "")
    #expect(screen.navigationTitle == "YouTube Music")
    #expect(screen.rows.first?.cards.first?.title == "Example Track")
    #expect(screen.rows.first?.cards.first?.playURI == "/Add?playnow=1&file=YTM:tracks/track001")
    #expect(BluOSXML.parseScreen(xml) == nil)
}

@Test func soviRedirectOpensDecodedHrefOnce() throws {
    let href = "https://accounts.google.com/o/oauth2/auth?client_id=example&scope=music"
    var parts = URLComponents()
    parts.scheme = "sovi"
    parts.host = "redirect"
    parts.queryItems = [
        URLQueryItem(name: "href", value: href),
        URLQueryItem(name: "external", value: "1"),
    ]
    let url = try #require(parts.url)
    guard case .external(let opened) = SoviURL.decision(for: url, playerHost: "192.168.1.50") else {
        Issue.record("expected an external href")
        return
    }
    #expect(opened.absoluteString == href)
    let encoded = try #require(URL(string: "sovi://redirect?href=https%3A%2F%2Faccounts.google.com%2Fo%2Foauth2%2Fauth%3Fclient_id%3Dexample&external=1"))
    guard case .external(let once) = SoviURL.decision(for: encoded, playerHost: "10.0.0.8") else {
        Issue.record("expected a decoded href")
        return
    }
    #expect(once.absoluteString == "https://accounts.google.com/o/oauth2/auth?client_id=example")
    let http = try #require(URL(string: "sovi://redirect?href=http://accounts.google.com/o/oauth2/auth&external=1"))
    #expect(SoviURL.decision(for: http, playerHost: "192.168.1.50") == .cancel)
}

@Test func soviPlayerCredentialsBecomePlayerHTTP() throws {
    let url = try #require(URL(string: "sovi://player/credentials?noheader=1&playnum=1&schemaVersion=0&service=YTM"))
    guard case .player(let page) = SoviURL.decision(for: url, playerHost: "192.168.1.50") else {
        Issue.record("expected a player page")
        return
    }
    #expect(page.scheme == "http")
    #expect(page.host == "192.168.1.50")
    #expect(page.port == nil)
    #expect(page.path == "/credentials")
    #expect(page.query?.contains("service=YTM") == true)
    #expect(page.query?.contains("noheader=1") == true)
    let plain = try #require(URL(string: "http://192.168.1.50/credentials?service=YTM"))
    #expect(SoviURL.decision(for: plain, playerHost: "192.168.1.50") == .allow)
    let other = try #require(URL(string: "sovi://nowhere"))
    #expect(SoviURL.decision(for: other, playerHost: "192.168.1.50") == .cancel)
}

@Test func authCallbackBecomesPlayerCredentialsPage() throws {
    let callback = try #require(URL(string: "sovi://player/credentials?noheader=1&playnum=1&schemaVersion=0&service=YTM"))
    let page = try #require(SoviURL.credentialsPage(for: callback, playerHost: "192.168.1.50"))
    #expect(page.scheme == "http")
    #expect(page.host == "192.168.1.50")
    #expect(page.port == nil)
    #expect(page.path == "/credentials")
    #expect(page.query?.contains("service=YTM") == true)
    #expect(page.query?.contains("noheader=1") == true)
    #expect(page.query?.contains("schemaVersion=0") == true)
    let redirect = try #require(URL(string: "sovi://redirect?href=https://accounts.google.com/o/oauth2/auth&external=1"))
    #expect(SoviURL.credentialsPage(for: redirect, playerHost: "192.168.1.50") == nil)
}

@Test func serviceClientPlaysLovesAndReadsFormat() async throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("svc-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        mock.stop()
        try? FileManager.default.removeItem(at: log)
    }
    let client = mock.client()
    let catalog = try await client.services()
    #expect(catalog.sidebar.map(\.name) == ["RadioParadise", "TuneIn", "Qobuz", "Airable", "YTM"])
    let ytm = try #require(catalog.services.first { $0.name == "YTM" })
    #expect(ytm.searchPath(expr: "tatry") == "/RadioBrowse?c=topresults&service=YTM&expr=tatry")
    let manage = try #require(PlayerWeb.manageServicesURL(host: "127.0.0.1", servicesURL: catalog.managePath))
    #expect(manage.path == "/services")
    #expect(manage.query?.contains("playnum=1") == true)

    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?ytm=0")!)
    let signedOut = try await client.services()
    #expect(signedOut.services.contains { $0.name == "YTM" } == false)
    #expect(signedOut.sidebar.map(\.name) == ["RadioParadise", "TuneIn", "Qobuz", "Airable"])
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?ytm=1")!)
    #expect(try await client.services().services.contains { $0.name == "YTM" })

    let home = try await client.fetchScreen(PlayerWeb.homePath(service: "YTM"))
    #expect(home.navigationTitle == "YouTube Music")
    #expect(home.filters.first { $0.selected }?.text == "Music")
    let play = try #require(home.rows.flatMap(\.cards).first { $0.playURI.contains("track001") }?.playURI)
    try await client.perform(play)
    let album = try await client.fetchScreen("/ui/browseContext?service=YTM&type=Album")
    #expect(album.header?.buttons.map(\.text) == ["Play all", "Shuffle"])
    #expect(album.rows.first?.cards.first?.nowPlayingMatch == "YTM:tracks/track002")
    let found = try await client.fetchScreen(try #require(ytm.searchPath(expr: "tatry")))
    #expect(found.rows.first?.cards.first?.title == "Example Track")
    #expect(found.rows.first?.cards.first?.playURI.contains("YTM%3Atracks%2Ftrack001") == true)

    let tune = try await client.fetchScreen(PlayerWeb.homePath(service: "TuneIn"))
    #expect(tune.rows.first?.title == "")
    #expect(tune.rows.first?.cards.first?.title == "For You")
    let qobuz = try await client.fetchScreen(PlayerWeb.homePath(service: "Qobuz"))
    #expect(qobuz.rows.first?.cards.first?.playURI.contains("/Add?playnow=1") == true)
    do {
        _ = try await client.fetchScreen(PlayerWeb.homePath(service: "Alarms"))
        Issue.record("alarms answered with a screen")
    } catch let error as BluOSError {
        #expect(error == .invalidResponse)
    }

    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?ytmplay=1")!)
    let status = try await client.status(timeout: nil, etag: nil)
    #expect(status.streamFormat == "AAC 256\u{2009}kb/s")
    #expect(status.formatText == "AAC 256 kbps")
    #expect(status.loveURL.contains("/Action?service=YTM"))
    #expect(status.loveURL.contains("love="))
    try await client.perform(status.loveURL)

    let paths = mock.loggedPaths()
    #expect(paths.contains { $0.hasPrefix("/Add") && $0.contains("file=YTM:tracks/track001") })
    #expect(!paths.contains { $0.contains("/ui/prf") })
    #expect(paths.contains { $0.hasPrefix("/Action") && $0.contains("love=") })
    try await client.perform("/ui/prf?a=1&t=1&u=%2FAdd%3Fplaynow%3D1%26file%3DYTM%253Atracks%252Ftrack099")
    #expect(mock.loggedPaths().contains { $0 == "/Add?playnow=1&file=YTM%3Atracks%2Ftrack099" })
    #expect(paths.contains { $0.hasPrefix("/Services") })
    #expect(paths.contains { $0.hasPrefix("/RadioBrowse") && $0.contains("expr=") && $0.contains("c=topresults") })
}

@Test func onlyHttpsSignInPagesMayLeaveTheApp() throws {
    let google = try #require(URL(string: "https://accounts.google.com/o/oauth2/auth?x=1"))
    #expect(SoviURL.browserURL(google) == google)
    for raw in ["sovi://player/credentials?service=YTM", "sovi://redirect?href=x", "http://192.168.1.50/credentials?service=YTM"] {
        #expect(SoviURL.browserURL(try #require(URL(string: raw))) == nil)
    }
    let nested = try #require(URL(string: "sovi://redirect?href=" + "sovi://player/credentials".addingPercentEncoding(withAllowedCharacters: .alphanumerics)! + "&external=1"))
    #expect(SoviURL.decision(for: nested, playerHost: "192.168.1.50") == .cancel)
}

@Test func albumAndPlaylistCardsOpenTheirBrowseContextAndEveryItemPlays() async throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("ctx-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        mock.stop()
        try? FileManager.default.removeItem(at: log)
    }
    let client = mock.client()
    let shelf = try await client.fetchScreen("/ui/BrowseObjects?type=BrowseMenu&service=YTM&title=Speed+dial")
    let cards = try #require(shelf.rows.first?.cards)
    #expect(cards.map(\.title) == ["Example Track", "Example DJ Mix", "Example Single", "Example Mix", "Example Episode"])

    // The raw context-browse target answers <albums>, which is not a screen: the old "Unexpected response".
    do {
        _ = try await client.fetchScreen("/Albums?service=YTM&albumid=releases%2Falbum001")
        Issue.record("/Albums answered with a screen")
    } catch let error as BluOSError {
        #expect(error == .invalidResponse)
    }

    let single = try #require(cards.first { $0.title == "Example Single" })
    #expect(single.playURI.isEmpty)
    #expect(single.subtitle == "Test Artist · 1 Tracks")
    #expect(single.browseURI == "/ui/browseContext?service=YTM&title=Example%20Single&type=Album&url=%2FAlbums%3Fservice%3DYTM%26albumid%3Dreleases%252Falbum001")
    let album = try await client.fetchScreen(single.browseURI)
    #expect(album.header?.buttons.map(\.text) == ["Play all", "Shuffle"])

    let mix = try #require(cards.first { $0.title == "Example Mix" })
    #expect(mix.browseURI.hasPrefix("/ui/browseContext?service=YTM&title=Example%20Mix&type=Playlist&url=%2FPlaylists%3F"))
    let playlist = try await client.fetchScreen(mix.browseURI)
    let playAll = try #require(playlist.header?.buttons.first { $0.text == "Play all" }?.actionURI)
    #expect(playAll.hasPrefix("/Load?service=YTM"))

    // Every playable kind is accepted: <playlist …> from /Add, <loaded> from /Load.
    for card in cards where !card.playURI.isEmpty { try await client.perform(card.playURI) }
    for button in (album.header?.buttons ?? []) + (playlist.header?.buttons ?? []) { try await client.perform(button.actionURI) }
    try await client.perform(try #require(playlist.rows.first?.cards.first?.playURI))

    let paths = mock.loggedPaths()
    for id in ["track001", "djmix0001", "episode001", "track003"] {
        #expect(paths.contains { $0.hasPrefix("/Add") && $0.contains(id) })
    }
    #expect(paths.contains { $0.hasPrefix("/Load") && $0.contains("service=YTM") })
    #expect(paths.contains { $0.hasPrefix("/Add") && $0.contains("playlistid=") })
}

@Test func homeWithTwoListsSharingAnIdGetsUniqueRowsAndOpens() async throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("lists-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        mock.stop()
        try? FileManager.default.removeItem(at: log)
    }
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?ytmlists=1")!)
    let client = mock.client()
    let home = try await client.fetchScreen(PlayerWeb.homePath(service: "YTM"))
    #expect(home.rows.count == 2)
    #expect(Set(home.rows.map(\.id)).count == home.rows.count)
    #expect(home.rows[0].cards.map(\.title) == ["Library"])
    let sections = home.rows[1].cards
    #expect(sections.map(\.title) == ["Speed dial", "Albums for you", "Mixed for you"])
    let shelf = try await client.fetchScreen(try #require(sections.first?.browseURI))
    let single = try #require(shelf.rows.first?.cards.first { $0.title == "Example Single" })
    let album = try await client.fetchScreen(single.browseURI)
    #expect(album.header?.buttons.first?.text == "Play all")
}

@Test func everyServiceListedWithAccessHints() async throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("svc-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        mock.stop()
        try? FileManager.default.removeItem(at: log)
    }
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?more=1")!)
    let catalog = try await mock.client().services()
    // Player order. BluOS, Alarms, Capture and LocalMusic are not browsable here.
    #expect(catalog.sidebar.map(\.name) == ["RadioParadise", "TuneIn", "Qobuz", "Airable", "YTM", "Tidal", "Deezer", "Amazon", "Spotify"])
    let hints = Dictionary(uniqueKeysWithValues: catalog.sidebar.map { ($0.name, $0.hint) })
    #expect(hints["Spotify"] == "Play from the Spotify app")
    for name in ["RadioParadise", "TuneIn", "Qobuz", "Airable", "YTM", "Tidal", "Deezer", "Amazon"] { #expect(hints[name] == "") }
    #expect(catalog.sidebar.first { $0.name == "Qobuz" }?.isUnverified == true)
    #expect(catalog.sidebar.first { $0.name == "YTM" }?.isUnverified == false)
    // Account services get Sign in on the player's credentials page, never sovi://.
    let page = try #require(PlayerWeb.credentialsURL(host: "127.0.0.1", service: "Tidal"))
    #expect(page.scheme == "http" && page.path == "/credentials" && page.query?.contains("service=Tidal") == true)
    // Add service opens the player's services page, unwrapped from /redirectToCp.
    let manage = try #require(PlayerWeb.manageServicesURL(host: "127.0.0.1", servicesURL: catalog.managePath))
    #expect(manage.scheme == "http" && manage.path == "/services" && !manage.absoluteString.contains("redirectToCp"))
}

@Test func uiHeadersCarryServiceHintAndSchema() throws {
    let url = try #require(URL(string: "http://127.0.0.1:11000/ui/browseMenuGroup?service=YTM"))
    var req = URLRequest(url: url)
    HTTPBluOSClient.addUIHeaders(&req, url: url)
    #expect(req.value(forHTTPHeaderField: "x-sovi-ui-schema-version") == "7")
    #expect(req.value(forHTTPHeaderField: "x-sovi-schema-version") == "35")
    #expect(req.value(forHTTPHeaderField: "x-sovi-tz") == TimeZone.current.identifier)
    let hint = try #require(req.value(forHTTPHeaderField: "x-sovi-ui-context").flatMap { Data(base64Encoded: $0) })
    #expect(String(decoding: hint, as: UTF8.self) == #"{"v":1,"Ss":"YTM"}"#)
    let bare = try #require(URL(string: "http://127.0.0.1:11000/ui/Sources"))
    var other = URLRequest(url: bare)
    HTTPBluOSClient.addUIHeaders(&other, url: bare)
    #expect(other.value(forHTTPHeaderField: "x-sovi-ui-context") == nil)
    let search = try #require(URL(string: "http://127.0.0.1:11000/ui/Search?forService=YTM&q=ocean"))
    var found = URLRequest(url: search)
    HTTPBluOSClient.addUIHeaders(&found, url: search)
    let searchHint = try #require(found.value(forHTTPHeaderField: "x-sovi-ui-context").flatMap { Data(base64Encoded: $0) })
    #expect(String(decoding: searchHint, as: UTF8.self) == #"{"v":1,"Ss":"YTM"}"#)
}

@Test func richHomeNeedsTheUIHeadersAndParsesShelvesCirclesAndMore() async throws {
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("rich-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        mock.stop()
        try? FileManager.default.removeItem(at: log)
    }
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?ytmrich=1")!)
    // A plain request (no official headers) gets the flat title list, as the real player does.
    let plain = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/ui/browseMenuGroup?service=YTM")!)
    #expect(BluOSXML.parseScreen(String(decoding: plain.0, as: UTF8.self))?.filters.isEmpty == true)

    let client = mock.client()
    let home = try await client.fetchScreen(PlayerWeb.homePath(service: "YTM"))
    #expect(home.filters.map(\.text) == ["All", "Music", "Podcasts"])
    #expect(home.rows.count == 6)
    let library = try #require(home.rows.first { $0.title == "Library" })
    #expect(library.cards.isEmpty && library.browseURI.contains("YTM-Favourites"))
    let speed = try #require(home.rows.first { $0.title == "Speed dial" })
    #expect(speed.scrollable == false && speed.cards.count == 4)
    #expect(speed.nextURI.hasPrefix("/ui/BrowseObjects?listContinuation=1"))
    let shelves = home.rows.filter(\.scrollable)
    #expect(shelves.count == 4 && shelves.allSatisfy { $0.cards.count == 4 })
    let big = try #require(shelves.first?.cards.first)
    #expect(!big.playURI.isEmpty && big.browseURI.contains("/ui/browseContext"))

    // `nextLink` answers a bare <list>, accepted as one more row of cards.
    let more = try await client.fetchScreen(speed.nextURI)
    #expect(more.rows.first?.cards.count == 1)
    #expect(more.rows.first?.nextURI == "")

    let lib = try await client.fetchScreen("/ui/browseMenuGroup?service=YTM&menuGroupId=YTM-Favourites")
    let artists = try #require(lib.rows.first { $0.title == "Artists" })
    #expect(artists.cards.count == 4 && artists.cards.allSatisfy { $0.circle && $0.image.hasPrefix("https://") })
    #expect(artists.cards.allSatisfy { $0.browseURI.contains("type=Artist") })
}

@Test func radioBrowseSearchIsRadiotimeNotBrowseOrScreen() throws {
    let xml = try fixture("ytm-search-radiotime.xml")
    #expect(BluOSXML.parseScreen(xml) == nil)
    #expect(BluOSXML.parseBrowse(xml) == nil)
    let screen = try #require(BluOSXML.parseRadiotime(xml))
    #expect(screen.service == "YTM")
    #expect(screen.rows.count == 1)
    let cards = try #require(screen.rows.first?.cards)
    #expect(cards.count == 2)
    #expect(cards[0].title == "Example Track")
    #expect(cards[0].subtitle == "Test Artist")
    #expect(cards[0].duration == "3:50")
    #expect(cards[0].playURI == "/Add?playnow=1&file=YTM%3Atracks%2Ftrack001")
    #expect(cards[0].browseURI.isEmpty)
    #expect(cards[0].nowPlayingMatch == "YTM:tracks/track001")
    #expect(cards[1].title == "Example Album")
    #expect(cards[1].playURI.isEmpty)
    #expect(cards[1].browseURI.hasPrefix("/ui/browseContext?"))
    #expect(cards[1].browseURI.contains("type=Album"))
    #expect(cards[1].browseURI.contains("albumid%3Dalbum001"))
    #expect(BluOSXML.parseRadiotime("<radiotime service=\"YTM\"/>")?.rows.first?.cards.isEmpty == true)
}

@Test func tuneInSearchGroupsStationsAndEncodesPlayLinks() throws {
    let screen = try #require(BluOSXML.parseRadiotime(try fixture("tunein-search-radiotime.xml")))
    #expect(screen.rows.map(\.title) == ["Stations", "Shows"])
    let station = try #require(screen.rows[0].cards.first)
    #expect(station.title == "Example Station")
    #expect(station.playURI == "/Play?url=TuneIn%3As1&title1=Example%20Station")
    let show = try #require(screen.rows[1].cards.first)
    #expect(show.playURI.isEmpty)
    #expect(show.browseURI.hasPrefix("/ui/BrowseObjects?type=BrowseMenu"))
    #expect(show.browseURI.contains("service=TuneIn"))
    #expect(show.browseURI.contains("url="))
}

@Test func searchOnQobuzStaysABrowsePage() {
    let xml = """
    <browse serviceName="Qobuz"><item text="Example Album" text2="Test Artist" type="album" browseKey="ALB:1" image="https://example.invalid/art/q.jpg"/></browse>
    """
    #expect(BluOSXML.parseRadiotime(xml) == nil)
    let page = BluOSXML.parseBrowse(xml)
    let screen = BluOSXML.screen(from: page ?? BrowsePage(), title: page?.serviceName ?? "")
    #expect(screen.navigationTitle == "Qobuz")
    #expect(screen.rows.first?.cards.first?.title == "Example Album")
}

@Test func uiSearchScreenParsesSectionsItemsAndViewAll() throws {
    let screen = try #require(BluOSXML.parseScreen(fixture("ytm-ui-search.xml")))
    #expect(screen.id == "screen-YTM-Search")
    #expect(screen.service == "YTM")
    #expect(screen.navigationTitle == "Search")
    #expect(screen.notice.isEmpty)
    #expect(screen.hasResults)
    #expect(screen.rows.map(\.title) == ["Top Results", "Albums", "Artists", "Playlists", "Songs", "Podcasts", "Episodes"])

    let top = try #require(screen.rows.first { $0.title == "Top Results" }?.cards.first)
    #expect(top.title == "Example Track")
    #expect(top.subtitle == "Test Artist")
    #expect(top.duration == "3:50")
    #expect(top.playURI == "/ui/prf?u=%2FAdd%3Fplaynow%3D1%26file%3DYTM%3Atracks%2Ftrack100")
    #expect(top.browseURI.isEmpty)
    #expect(top.nowPlayingMatch == "YTM:tracks/track100")

    let albums = try #require(screen.rows.first { $0.title == "Albums" })
    #expect(albums.viewAllURI == "/ui/BrowseObjects?service=YTM&title=Albums&type=Album&url=%2FAlbums%3Fexpr%3Docean%26service%3DYTM")
    let album = try #require(albums.cards.first)
    #expect(album.title == "Example Album")
    #expect(album.subtitle == "Test Artist · 10 Tracks")
    #expect(album.browseURI.contains("/ui/browseContext") && album.browseURI.contains("type=Album") && album.browseURI.contains("albumid%3Dalbum015"))
    #expect(album.playURI.contains("albumid%3Dalbum016"))

    let artist = try #require(screen.rows.first { $0.title == "Artists" })
    #expect(artist.viewAllURI.contains("%2FArtists%3Fexpr%3Docean"))
    #expect(artist.cards.first?.circle == true)
    #expect(artist.cards.first?.browseURI.contains("type=Artist") == true)
    #expect(artist.cards.first?.playURI.isEmpty == true)

    let playlist = try #require(screen.rows.first { $0.title == "Playlists" }?.cards.first)
    #expect(playlist.browseURI.contains("type=Playlist"))
    #expect(playlist.playURI.contains("%2FLoad%3F"))

    let songs = try #require(screen.rows.first { $0.title == "Songs" })
    #expect(songs.viewAllURI.contains("%2FSongs%3Fexpr%3Docean"))
    #expect(songs.cards.first?.duration == "8:56")
    #expect(songs.cards.first?.playURI.contains("track108") == true)

    #expect(screen.rows.first { $0.title == "Podcasts" }?.viewAllURI.contains("c%3Dpodcasts") == true)
    let episode = try #require(screen.rows.first { $0.title == "Episodes" })
    #expect(episode.viewAllURI.contains("c%3Depisodes"))
    #expect(episode.cards.first?.title == "Example Episode")
    #expect(episode.cards.first?.playURI.contains("track134") == true)

    let canceled = try #require(BluOSXML.parseScreen("""
    <screen screenTitle="Search" service="YTM">
      <infoPanel text="Get &quot;https://example.invalid/search&quot;: context canceled"/>
    </screen>
    """))
    #expect(canceled.isCanceledSearch)
    #expect(canceled.hasResults == false)
    #expect(canceled.notice.contains("context canceled"))
    #expect(Screen(rows: [ScreenRow(id: "results", title: "Results", scrollable: false, browseURI: "", viewAllURI: "", cards: [])]).hasResults == false)
}

@Test func serviceSearchTriesUIFirstAndFallsBack() {
    let ytm = MusicService(name: "YTM", hasSearch: true, searchBrowseURL: "/RadioBrowse", searchParameter: "expr")
    #expect(ytm.searchAttempts(expr: "a b") == [
        "/ui/Search?forService=YTM&q=a%20b",
        "/RadioBrowse?c=topresults&service=YTM&expr=a%20b",
    ])
    let qobuz = MusicService(name: "Qobuz", hasSearch: true, searchBrowseURL: "/Search")
    #expect(qobuz.searchAttempts(expr: "hello") == [
        "/ui/Search?forService=Qobuz&q=hello",
        "/Search?service=Qobuz&expr=hello",
    ])
    let paradise = MusicService(name: "RadioParadise", hasSearch: false, type: "RadioService")
    #expect(paradise.searchAttempts(expr: "x").isEmpty)
}

@Test @MainActor func serviceSearchUsesTheUIScreenUnlessItFailsOrIsEmpty() async throws {
    let ytm = MusicService(name: "YTM", hasSearch: true, searchBrowseURL: "/RadioBrowse", searchParameter: "expr")
    let qobuz = MusicService(name: "Qobuz", hasSearch: true, searchBrowseURL: "/Search")
    let hit = Screen(id: "screen-YTM-Search", navigationTitle: "Search", rows: [
        ScreenRow(id: "songs", title: "Songs", scrollable: false, browseURI: "", viewAllURI: "/ui/BrowseObjects?songs=1", cards: [
            ScreenCard(title: "Example Song", playURI: "/Add?file=1"),
        ]),
    ])
    let catalog = Screen(rows: [
        ScreenRow(id: "results", title: "Results", scrollable: false, browseURI: "", viewAllURI: "", cards: [
            ScreenCard(title: "Fallback"),
        ]),
    ])
    let log = PathLog()

    let found = try await ServiceSearch.search(ytm, expr: "ocean", pause: .zero) { path in
        log.paths.append(path)
        return hit
    }
    #expect(log.paths == ["/ui/Search?forService=YTM&q=ocean"])
    #expect(found.path.hasPrefix("/ui/Search"))
    #expect(found.screen.rows.first?.viewAllURI.contains("/ui/BrowseObjects") == true)
    #expect(found.screen.rows.first?.cards.first?.title == "Example Song")

    log.paths = []
    let empty = try await ServiceSearch.search(ytm, expr: "ocean", pause: .zero) { path in
        log.paths.append(path)
        return path.hasPrefix("/ui/Search") ? Screen(id: "screen-YTM-Search", navigationTitle: "Search") : catalog
    }
    #expect(log.paths.count == 2)
    #expect(log.paths[0].hasPrefix("/ui/Search"))
    #expect(log.paths[1].hasPrefix("/RadioBrowse"))
    #expect(empty.screen.rows.first?.cards.first?.title == "Fallback")

    log.paths = []
    let failed = try await ServiceSearch.search(qobuz, expr: "hello", pause: .zero) { path in
        log.paths.append(path)
        if path.hasPrefix("/ui/Search") { throw BluOSError.player("not supported") }
        return catalog
    }
    #expect(failed.path == "/Search?service=Qobuz&expr=hello")
    #expect(log.paths == [
        "/ui/Search?forService=Qobuz&q=hello",
        "/Search?service=Qobuz&expr=hello",
    ])

    log.paths = []
    var tries = 0
    let retried = try await ServiceSearch.search(ytm, expr: "ocean", pause: .zero) { path in
        log.paths.append(path)
        tries += 1
        if tries == 1 { return Screen(notice: "Get example: context canceled") }
        return hit
    }
    #expect(retried.screen.rows.first?.cards.first?.title == "Example Song")
    #expect(log.paths == ["/ui/Search?forService=YTM&q=ocean", "/ui/Search?forService=YTM&q=ocean"])

    log.paths = []
    let shown = try await ServiceSearch.search(ytm, expr: "ocean", pause: .zero) { path in
        log.paths.append(path)
        return Screen(notice: "context canceled")
    }
    #expect(shown.screen.isCanceledSearch)
    #expect(log.paths.allSatisfy { $0.hasPrefix("/ui/Search") })
    #expect(log.paths.count == 2)
}

@Test @MainActor func serviceViewSearchesThroughUIThenCatalogOnTheMock() async throws {
    await SharedUIGate.shared.acquire()
    defer { Task { await SharedUIGate.shared.release() } }
    let log = FileManager.default.temporaryDirectory.appendingPathComponent("svc-search-\(UUID().uuidString).log")
    let mock = try await MockServer.launch(logURL: log)
    defer {
        ServiceUI.shared.drop()
        ServiceUI.shared.query = ""
        ShellUI.shared.select(.now)
        try? FileManager.default.removeItem(at: log)
        mock.stop()
    }
    let model = AppModel()
    defer { model.endPreview() }
    model.attachPreview(host: "127.0.0.1", port: mock.port)
    #expect(await waitForService { model.connected })
    let services = await model.refreshServices()
    #expect(services.contains { $0.name == "YTM" })
    ShellUI.shared.pick = .service("YTM")
    let ui = ServiceUI.shared
    ui.drop()
    ui.query = "ocean"
    await ui.search(model)

    let screen = try #require(ui.screen)
    #expect(screen.navigationTitle == "Search")
    #expect(screen.rows.map(\.title) == ["Top Results", "Albums", "Artists", "Playlists", "Songs", "Podcasts", "Episodes"])
    let albums = try #require(screen.rows.first { $0.title == "Albums" })
    #expect(albums.viewAllURI.contains("%2FAlbums%3Fexpr%3Docean"))
    let song = try #require(screen.rows.first { $0.title == "Songs" }?.cards.first)
    #expect(song.playURI.contains("track108"))
    let artist = try #require(screen.rows.first { $0.title == "Artists" }?.cards.first)
    #expect(artist.circle)
    #expect(artist.browseURI.contains("type=Artist"))
    #expect(mock.loggedPaths().contains { $0.hasPrefix("/ui/Search?forService=YTM&q=ocean") })
    #expect(mock.loggedPaths().contains { $0.hasPrefix("/RadioBrowse") && $0.contains("expr=") } == false)

    model.performPlayerLink(song.playURI)
    let played = await waitForService { mock.loggedPaths().contains { $0.hasPrefix("/Add") && $0.contains("track108") } }
    #expect(played)

    await ui.open(model, albums.viewAllURI)
    #expect(ui.screen?.rows.first?.cards.contains { $0.title == "Example Single" } == true)
    let album = try #require(albums.cards.first)
    await ui.open(model, album.browseURI)
    #expect(ui.screen?.header?.buttons.map(\.text) == ["Play all", "Shuffle"])

    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?uisearch=empty")!)
    ui.drop()
    ui.query = "ocean"
    let beforeEmpty = mock.loggedPaths().count
    await ui.search(model)
    let emptyPaths = Array(mock.loggedPaths().dropFirst(beforeEmpty))
    let uiAt = try #require(emptyPaths.firstIndex { $0.hasPrefix("/ui/Search?forService=YTM") })
    let radioAt = try #require(emptyPaths.firstIndex { $0.hasPrefix("/RadioBrowse") && $0.contains("expr=") })
    #expect(uiAt < radioAt)
    #expect(ui.screen?.rows.first?.cards.first?.title == "Example Track")

    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?uisearch=fail")!)
    ui.drop()
    ui.query = "ocean"
    let beforeFail = mock.loggedPaths().count
    await ui.search(model)
    let failPaths = Array(mock.loggedPaths().dropFirst(beforeFail))
    #expect(failPaths.contains { $0.hasPrefix("/ui/Search?forService=YTM") })
    #expect(failPaths.contains { $0.hasPrefix("/RadioBrowse") && $0.contains("c=topresults") })
    #expect(ui.screen?.rows.first?.cards.first?.title == "Example Track")
    #expect(ui.error == nil)

    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(mock.port)/_x?uisearch=ok")!)
    ShellUI.shared.pick = .service("Qobuz")
    ui.drop()
    ui.query = "miles"
    let beforeQ = mock.loggedPaths().count
    await ui.search(model)
    let qPaths = Array(mock.loggedPaths().dropFirst(beforeQ))
    let qUI = try #require(qPaths.firstIndex { $0.hasPrefix("/ui/Search?forService=Qobuz&q=miles") })
    let qCatalog = try #require(qPaths.firstIndex { $0.hasPrefix("/Search?service=Qobuz&expr=miles") })
    #expect(qUI < qCatalog)
    #expect(ui.screen?.rows.first?.cards.first?.title == "Hit")
    #expect(ui.screen?.rows.first?.cards.first?.playURI == "/Play?url=1")
}

private final class PathLog: @unchecked Sendable {
    var paths: [String] = []
}

@MainActor
private func waitForService(_ ready: @MainActor () -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(5)
    while Date() < deadline {
        if ready() { return true }
        try? await Task.sleep(nanoseconds: 40_000_000)
    }
    return ready()
}
