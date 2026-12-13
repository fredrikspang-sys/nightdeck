import Foundation

/// One BluOS `<screen>` (a service home, an album, or a browse page adapted to the same shape).
public struct Screen: Sendable, Equatable {
    public var id: String
    public var service: String
    public var navigationTitle: String
    public var navigationIcon: String
    /// Seconds from `<expiry>`. Zero means the screen does not expire.
    public var expirySeconds: Int
    public var filters: [ScreenFilter]
    public var rows: [ScreenRow]
    public var header: ScreenHeader?
    /// `<infoPanel text>`. A search that says "context canceled" is retried once.
    public var notice: String

    public init(
        id: String = "",
        service: String = "",
        navigationTitle: String = "",
        navigationIcon: String = "",
        expirySeconds: Int = 0,
        filters: [ScreenFilter] = [],
        rows: [ScreenRow] = [],
        header: ScreenHeader? = nil,
        notice: String = ""
    ) {
        self.id = id
        self.service = service
        self.navigationTitle = navigationTitle
        self.navigationIcon = navigationIcon
        self.expirySeconds = expirySeconds
        self.filters = filters
        self.rows = rows
        self.header = header
        self.notice = notice
    }

    /// A shelf, a track, a header action, or a link to open. An empty radiotime is not a result.
    public var hasResults: Bool {
        if let header, !header.buttons.isEmpty { return true }
        return rows.contains { !$0.cards.isEmpty || !$0.browseURI.isEmpty || !$0.viewAllURI.isEmpty }
    }

    public var isCanceledSearch: Bool {
        notice.range(of: "context canceled", options: .caseInsensitive) != nil
    }
}

public struct ScreenFilter: Sendable, Equatable, Identifiable {
    public var text: String
    public var selected: Bool
    public var actionURI: String
    public var refreshScreen: Bool
    public var id: String { text }

    public init(text: String, selected: Bool, actionURI: String, refreshScreen: Bool) {
        self.text = text
        self.selected = selected
        self.actionURI = actionURI
        self.refreshScreen = refreshScreen
    }
}

public struct ScreenRow: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var scrollable: Bool
    public var browseURI: String
    public var viewAllURI: String
    public var cards: [ScreenCard]
    /// `<nextLink>` of the row's list. A GET returns a bare `<list>` with the next cards.
    public var nextURI: String

    public init(
        id: String,
        title: String,
        scrollable: Bool,
        browseURI: String,
        viewAllURI: String,
        cards: [ScreenCard],
        nextURI: String = ""
    ) {
        self.nextURI = nextURI
        self.id = id
        self.title = title
        self.scrollable = scrollable
        self.browseURI = browseURI
        self.viewAllURI = viewAllURI
        self.cards = cards
    }
}

public struct ScreenCard: Sendable, Equatable, Identifiable {
    public var title: String
    public var subtitle: String
    public var image: String
    public var duration: String
    public var track: String
    public var playURI: String
    public var browseURI: String
    public var nowPlayingMatch: String
    /// `iconShape="circle"` or `imageShape="circle"` (artists).
    public var circle: Bool

    public var id: String { "\(track)|\(title)|\(playURI)|\(browseURI)|\(image)" }

    public init(
        title: String = "",
        subtitle: String = "",
        image: String = "",
        duration: String = "",
        track: String = "",
        playURI: String = "",
        browseURI: String = "",
        nowPlayingMatch: String = "",
        circle: Bool = false
    ) {
        self.circle = circle
        self.title = title
        self.subtitle = subtitle
        self.image = image
        self.duration = duration
        self.track = track
        self.playURI = playURI
        self.browseURI = browseURI
        self.nowPlayingMatch = nowPlayingMatch
    }
}

public struct ScreenHeader: Sendable, Equatable {
    public var image: String
    public var title: String
    public var subtitle: String
    public var subSubtitle: String
    public var buttons: [ScreenButton]

    public init(image: String, title: String, subtitle: String, subSubtitle: String, buttons: [ScreenButton]) {
        self.image = image
        self.title = title
        self.subtitle = subtitle
        self.subSubtitle = subSubtitle
        self.buttons = buttons
    }
}

public struct ScreenButton: Sendable, Equatable, Identifiable {
    public var text: String
    public var actionURI: String
    public var id: String { text + "|" + actionURI }

    public init(text: String, actionURI: String) {
        self.text = text
        self.actionURI = actionURI
    }
}

/// One entry from `/Services`. `showsInSidebar` is cloud and radio only.
public struct MusicService: Sendable, Equatable, Identifiable {
    public var name: String
    public var displayName: String
    public var type: String
    public var icon: String
    /// False when the service element has no `<search>` child. `searchRequest` does not count.
    public var hasSearch: Bool
    public var searchPrompt: String
    /// Direct `<browseRequest url>` under `<search>`. Empty falls back to `/Search` (YouTube Music excepted).
    public var searchBrowseURL: String
    public var searchParameter: String

    public var id: String { name }
    public var showsInSidebar: Bool { type == "CloudService" || type == "RadioService" }
    public var isCloud: Bool { type == "CloudService" }
    /// Spotify on BluOS is Connect-only: the player has no browse catalog for it.
    public var isSpotify: Bool { name.caseInsensitiveCompare("Spotify") == .orderedSame || type.caseInsensitiveCompare("Spotify") == .orderedSame }
    /// /Services does not say whether an account service is signed in. YouTube Music is listed only when it is.
    public var isUnverified: Bool { isCloud && !isSpotify && name != "YTM" }
    public var hint: String { isSpotify ? "Play from the Spotify app" : "" }
    public var symbol: String {
        type == "RadioService" ? "dot.radiowaves.left.and.right" : "music.note"
    }

    public func searchPath(expr: String) -> String? {
        guard hasSearch else { return nil }
        var path = searchBrowseURL
        if path.isEmpty {
            // YouTube Music publishes per-category browses and no single search URL.
            path = name == "YTM" ? "/RadioBrowse?c=topresults" : "/Search"
        } else if name == "YTM", path == "/RadioBrowse" || (path.hasPrefix("/RadioBrowse?") && !path.contains("c=")) {
            path += path.contains("?") ? "&c=topresults" : "?c=topresults"
        }
        let parameter = searchParameter.isEmpty ? "expr" : searchParameter
        let join = path.contains("?") ? "&" : "?"
        return path + join + "service=" + BluOSURL.queryEncode(name) + "&" + parameter + "=" + BluOSURL.queryEncode(expr)
    }

    /// `/ui/Search?forService=` first (the player's own search), then `searchPath`. Empty when the service has no search.
    public func searchAttempts(expr: String) -> [String] {
        guard hasSearch else { return [] }
        let ui = "/ui/Search?forService=" + BluOSURL.queryEncode(name) + "&q=" + BluOSURL.queryEncode(expr)
        guard let catalog = searchPath(expr: expr), catalog != ui else { return [ui] }
        return [ui, catalog]
    }

    public init(
        name: String,
        displayName: String = "",
        type: String = "",
        icon: String = "",
        hasSearch: Bool = false,
        searchPrompt: String = "",
        searchBrowseURL: String = "",
        searchParameter: String = "expr"
    ) {
        self.name = name
        self.displayName = displayName.isEmpty ? name : displayName
        self.type = type
        self.icon = icon
        self.hasSearch = hasSearch
        self.searchPrompt = searchPrompt
        self.searchBrowseURL = searchBrowseURL
        self.searchParameter = searchParameter.isEmpty ? "expr" : searchParameter
    }
}

public struct ServiceCatalog: Sendable, Equatable {
    public var sid: String
    public var managePath: String
    public var services: [MusicService]

    public var sidebar: [MusicService] { services.filter(\.showsInSidebar) }

    public init(sid: String = "", managePath: String = "", services: [MusicService] = []) {
        self.sid = sid
        self.managePath = managePath
        self.services = services
    }
}

public enum PlayerWeb {
    public static func homePath(service: String) -> String {
        "/ui/browseMenuGroup?service=" + BluOSURL.queryEncode(service)
    }

    /// Port 80 credentials page. The player stores the account; Nightdeck does not.
    public static func credentialsURL(host: String, service: String) -> URL? {
        guard let host = lanHost(host), !service.isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = host
        parts.path = "/credentials"
        parts.queryItems = [
            URLQueryItem(name: "service", value: service),
            URLQueryItem(name: "noheader", value: "1"),
            URLQueryItem(name: "schemaVersion", value: "36"),
            URLQueryItem(name: "playnum", value: "1"),
        ]
        return parts.url
    }

    /// `/Services` root `url` is `/redirectToCp?href=…`. Load that href on port 80, not `/redirectToCp`.
    public static func manageServicesURL(host: String, servicesURL: String) -> URL? {
        guard let host = lanHost(host) else { return nil }
        let href = decodedHref(servicesURL).flatMap { $0.hasPrefix("/services") ? $0 : nil }
            ?? "/services?noheader=1&schemaVersion=36"
        guard var parts = URLComponents(string: "http://placeholder" + href) else { return nil }
        parts.scheme = "http"
        parts.host = host
        parts.port = nil
        parts.user = nil
        parts.password = nil
        var items = parts.queryItems ?? []
        if !items.contains(where: { $0.name == "playnum" }) {
            items.append(URLQueryItem(name: "playnum", value: "1"))
        }
        parts.queryItems = items
        return parts.url
    }

    private static func decodedHref(_ servicesURL: String) -> String? {
        let raw = servicesURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let absolute = raw.hasPrefix("http://") || raw.hasPrefix("https://")
            ? raw
            : "http://placeholder" + (raw.hasPrefix("/") ? raw : "/" + raw)
        guard let parts = URLComponents(string: absolute), parts.path == "/redirectToCp" else { return nil }
        let href = parts.queryItems?.first { $0.name == "href" }?.value ?? ""
        return href.hasPrefix("/") ? href : nil
    }

    private static func lanHost(_ host: String) -> String? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), !trimmed.contains("@"), !trimmed.contains(" ") else { return nil }
        return trimmed
    }
}

/// `sovi://` hand-off from the player's credentials page. Pure: no AppKit.
public enum SoviURL {
    public enum Decision: Equatable {
        case allow
        case cancel
        /// `sovi://redirect?href=<url>&external=1` — the decoded `href` (Google).
        case external(URL)
        /// `sovi://player/credentials?…` — load the same path on the player over HTTP.
        case player(URL)
    }

    /// The only URL Nightdeck may hand to the system browser: an https sign-in page, never `sovi://` or the player.
    public static func browserURL(_ url: URL) -> URL? {
        url.scheme?.lowercased() == "https" ? url : nil
    }

    /// Auth callback `sovi://player/credentials?…` as `http://<playerHost>/credentials?…`.
    public static func credentialsPage(for callback: URL, playerHost: String) -> URL? {
        guard case .player(let page) = decision(for: callback, playerHost: playerHost) else { return nil }
        return page
    }

    public static func decision(for url: URL, playerHost: String) -> Decision {
        guard url.scheme?.caseInsensitiveCompare("sovi") == .orderedSame else { return .allow }
        let host = (url.host ?? "").lowercased()
        if host == "redirect" {
            // External sign-in is https only. http, sovi, and anything else stay in the app.
            guard let href = queryValue("href", in: url),
                  let target = URL(string: href),
                  target.scheme?.lowercased() == "https",
                  let targetHost = target.host, !targetHost.isEmpty else {
                return .cancel
            }
            return .external(target)
        }
        if host == "player" {
            let trimmed = playerHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                return .cancel
            }
            parts.scheme = "http"
            parts.host = trimmed
            parts.port = nil
            parts.user = nil
            parts.password = nil
            guard let page = parts.url else { return .cancel }
            return .player(page)
        }
        return .cancel
    }

    /// One decode. `URLComponents` percent-decodes query values a single time.
    private static func queryValue(_ name: String, in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == name }?
            .value
    }
}

/// Service search: `/ui/Search?forService=` first, then the catalog `searchPath`.
/// An infoPanel "context canceled" (common on the player's Google call) is retried once, then shown.
@MainActor
public enum ServiceSearch {
    public static let retryDelay: Duration = .milliseconds(300)

    public static func search(
        _ service: MusicService,
        expr: String,
        pause: Duration = retryDelay,
        using load: (String) async throws -> Screen
    ) async throws -> (path: String, screen: Screen) {
        let paths = service.searchAttempts(expr: expr)
        guard !paths.isEmpty else { throw BluOSError.player("No search") }
        var blank: (path: String, screen: Screen)?
        var last: Error?
        for path in paths {
            do {
                var screen = try await load(path)
                if screen.isCanceledSearch {
                    if pause > .zero { try await Task.sleep(for: pause) }
                    screen = try await load(path)
                    if screen.isCanceledSearch { return (path, screen) }
                }
                if screen.hasResults { return (path, screen) }
                blank = (path, screen)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                last = error
            }
        }
        if let blank { return blank }
        throw last ?? BluOSError.invalidResponse
    }
}
