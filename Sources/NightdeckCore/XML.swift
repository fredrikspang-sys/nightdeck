import Foundation

public enum BluOSXML {
    public static func parseStatus(_ xml: String, receivedAt: Date = Date()) -> PlayerStatus? {
        guard let root = parseRoot(xml), root.name == "status" else { return nil }
        func text(_ name: String) -> String { root.directText(name) }
        let title1 = text("title1")
        let name = text("name")
        let title2 = text("title2")
        let artist = text("artist")
        let title3 = text("title3")
        let album = text("album")
        let repeatText = text("repeat")
        var mode: RepeatMode = repeatText.isEmpty ? .unknown : (RepeatMode(rawValue: Int(repeatText) ?? -1) ?? .unknown)
        if mode.rawValue > 2 { mode = .unknown }
        let file = text("fn")
        let stream = text("streamFormat")
        let quality = text("quality")
        let canSeek = truthy(text("canSeek")) || truthy(text("canMovePlayback"))
        var sleep = Int(text("sleep")) ?? 0
        if sleep < 0 { sleep = 0 }
        var indexing = Int(text("indexing")) ?? 0
        if indexing < 0 { indexing = 0 }
        let love = root.children.first { $0.name == "actions" }?
            .children.first { $0.name == "action" && $0.attrs["name"] == "love" }
        return PlayerStatus(
            etag: root.attrs["etag"] ?? "",
            state: PlaybackState(raw: text("state")),
            title: title1.isEmpty ? name : title1,
            artist: title2.isEmpty ? artist : title2,
            album: title3.isEmpty ? album : title3,
            volume: Int(text("volume")) ?? 0,
            db: text("db"),
            seconds: Int(text("secs")) ?? 0,
            total: Int(text("totlen")) ?? 0,
            song: text("song").isEmpty ? -1 : (Int(text("song")) ?? -1),
            playlistID: text("pid"),
            streamFormat: stream,
            quality: quality,
            formatText: bluosFormatText(file: file, streamFormat: stream, quality: quality),
            file: file,
            streamURL: text("streamUrl"),
            service: text("service"),
            imagePath: text("image"),
            shuffle: truthy(text("shuffle")),
            repeatMode: mode,
            mute: truthy(text("mute")),
            muteDB: text("muteDb"),
            sleepMinutes: sleep,
            indexing: indexing,
            canSeek: canSeek,
            loveURL: love?.attrs["url"] ?? "",
            loveState: love?.attrs["state"] ?? "",
            receivedAt: receivedAt
        )
    }

    public static func parsePlaylist(_ xml: String) -> Playlist? {
        guard let root = parseRoot(xml), root.name == "playlist" else { return nil }
        let id = root.attrs["id"].flatMap({ $0.isEmpty ? nil : $0 }) ?? root.directText("id")
        var songs: [QueueSong] = []
        songs.reserveCapacity(root.children.count)
        for node in root.children where node.name == "song" {
            guard let idText = node.attrs["id"], let sid = Int(idText) else { continue }
            let title = node.directText("title")
            let seconds = Int(node.directText("time")) ?? 0
            songs.append(QueueSong(
                id: sid,
                title: title.isEmpty ? "?" : title,
                artist: node.directText("art"),
                album: node.directText("alb"),
                file: node.directText("fn"),
                seconds: seconds
            ))
        }
        return Playlist(id: id, songs: songs)
    }

    public static func parseBrowse(_ xml: String) -> BrowsePage? {
        guard let root = parseRoot(xml) else { return nil }
        if root.name == "error" { return nil }
        guard root.name == "browse" else { return nil }
        var items: [BrowseItem] = []
        items.reserveCapacity(root.children.count)
        for node in root.children where node.name == "item" {
            items.append(item(from: node))
        }
        return BrowsePage(
            serviceName: root.attrs["serviceName"] ?? "",
            searchKey: root.attrs["searchKey"] ?? "",
            nextKey: root.attrs["nextKey"] ?? "",
            type: root.attrs["type"] ?? "",
            items: items
        )
    }

    /// `/Services`. Order is the player's order. A missing display name becomes the service name.
    public static func parseServices(_ xml: String) -> ServiceCatalog? {
        guard let root = parseRoot(xml), root.name == "services" else { return nil }
        let services = root.children.compactMap { node -> MusicService? in
            guard node.name == "service" else { return nil }
            let name = attr(node, "name")
            guard !name.isEmpty else { return nil }
            let search = findSearch(node)
            let browse = search?.children.first { $0.name == "browseRequest" }?.attrs["url"] ?? ""
            return MusicService(
                name: name,
                displayName: attr(node, "displayname"),
                type: attr(node, "type"),
                icon: attr(node, "icon"),
                hasSearch: search != nil,
                searchPrompt: search.map { attr($0, "prompt") } ?? "",
                searchBrowseURL: browse,
                searchParameter: search.map { attr($0, "parameterName") } ?? ""
            )
        }
        return ServiceCatalog(sid: attr(root, "sid"), managePath: attr(root, "url"), services: services)
    }

    public static func parseScreen(_ xml: String) -> Screen? {
        guard let root = parseRoot(xml), root.name == "screen" || root.name == "list" else { return nil }
        // A `<nextLink>` GET answers a bare `<list>`: one row the caller appends to the row it came from.
        if root.name == "list" {
            return Screen(rows: [ScreenRow(
                id: "more", title: "", scrollable: false, browseURI: "", viewAllURI: "",
                cards: items(in: root), nextURI: nextLink(root)
            )])
        }
        var filters: [ScreenFilter] = []
        var rows: [ScreenRow] = []
        var header: ScreenHeader?
        var expiry = 0
        var listIndex = 0
        var notice = ""
        for child in root.children {
            switch child.name {
            case "expiry":
                expiry = Int(child.attrs["seconds"] ?? "") ?? 0
            case "selectorMenu":
                filters = child.children.compactMap { node in
                    node.name == "item" ? filter(from: node) : nil
                }
            case "infoPanel":
                let text = attr(child, "text")
                notice = text.isEmpty ? child.text.trimmingCharacters(in: .whitespacesAndNewlines) : text
            case "header":
                header = screenHeader(from: child)
            case "row":
                rows.append(row(from: child, index: rows.count))
            case "list":
                rows.append(listRow(from: child, index: listIndex))
                listIndex += 1
            default:
                break
            }
        }
        // The YTM home has two `<list id="YTM-">`. Duplicate ids break SwiftUI's ForEach on first render.
        var seen = Set<String>()
        for i in rows.indices where !seen.insert(rows[i].id).inserted {
            rows[i].id += "-\(i)"
            seen.insert(rows[i].id)
        }
        let navigation = attr(root, "navigationTitle")
        let screenTitle = attr(root, "screenTitle")
        return Screen(
            id: attr(root, "id"),
            service: attr(root, "service"),
            navigationTitle: navigation.isEmpty ? screenTitle : navigation,
            navigationIcon: attr(root, "navigationIcon"),
            expirySeconds: expiry,
            filters: filters,
            rows: rows,
            header: header,
            notice: notice
        )
    }

    /// Classic `<browse>` search results, shown with the same screen UI.
    public static func screen(from page: BrowsePage, title: String) -> Screen {
        let name = title.isEmpty ? (page.serviceName.isEmpty ? "Results" : page.serviceName) : title
        let cards = page.items.map { item in
            let play = !item.playURL.isEmpty ? item.playURL : (item.type == "track" ? item.actionURL : "")
            let browse = item.browseKey.isEmpty ? "" : BluOSURL.browsePath(key: item.browseKey, query: nil)
            return ScreenCard(
                title: item.text,
                subtitle: item.text2,
                image: item.image,
                playURI: play,
                browseURI: browse
            )
        }
        return Screen(
            id: "browse",
            navigationTitle: name,
            rows: [ScreenRow(id: "results", title: "Results", scrollable: false, browseURI: "", viewAllURI: "", cards: cards)]
        )
    }

    /// `/RadioBrowse` search (YouTube Music, TuneIn, …) answers `<radiotime>`, not `<browse>`.
    public static func parseRadiotime(_ xml: String) -> Screen? {
        guard let root = parseRoot(xml), root.name == "radiotime" else { return nil }
        let service = attr(root, "service")
        var rows: [ScreenRow] = []
        var loose: [ScreenCard] = []
        var index = 0
        for node in root.children where node.name == "item" {
            let kids = node.children.filter { $0.name == "item" }
            if kids.isEmpty {
                loose.append(radiotimeCard(node, service: service))
                continue
            }
            rows.append(ScreenRow(
                id: "group-\(index)",
                title: attr(node, "text"),
                scrollable: false,
                browseURI: "",
                viewAllURI: "",
                cards: kids.map { radiotimeCard($0, service: service) }
            ))
            index += 1
        }
        if rows.isEmpty || !loose.isEmpty {
            rows.insert(
                ScreenRow(
                    id: "results", title: "Results", scrollable: false,
                    browseURI: "", viewAllURI: "", cards: loose
                ),
                at: 0
            )
        }
        return Screen(
            id: "radiotime",
            service: service,
            navigationTitle: service.isEmpty ? "Results" : service,
            rows: rows
        )
    }

    private static func radiotimeCard(_ node: Node, service: String) -> ScreenCard {
        let kind = attr(node, "type")
        let title = attr(node, "text")
        let file = attr(node, "filename")
        let rawURL = attr(node, "URL")
        var play = ""
        var browse = ""
        if !file.isEmpty {
            play = "/Add?playnow=1&file=" + BluOSURL.queryEncode(file)
        } else if kind == "audio", !rawURL.isEmpty {
            play = "/Play?url=" + BluOSURL.queryEncode(BluOSURL.queryUnquote(rawURL))
            if !title.isEmpty { play += "&title1=" + BluOSURL.queryEncode(title) }
        }
        switch kind {
        case "album":
            browse = radiotimeContext(service: service, title: title, type: "Album", path: "/Albums", idName: "albumid", id: attr(node, "albumid"))
        case "artist":
            browse = radiotimeContext(service: service, title: title, type: "Artist", path: "/Artists", idName: "artistid", id: attr(node, "artistid"))
        case "playlist":
            browse = radiotimeContext(service: service, title: title, type: "Playlist", path: "/Playlists", idName: "playlistid", id: attr(node, "playlistid").isEmpty ? attr(node, "id") : attr(node, "playlistid"))
        case "link":
            if !rawURL.isEmpty {
                let inner = "/RadioBrowse?url=" + BluOSURL.queryEncode(BluOSURL.queryUnquote(rawURL))
                browse = "/ui/BrowseObjects?type=BrowseMenu&service=" + BluOSURL.queryEncode(service)
                    + "&title=" + BluOSURL.queryEncode(title)
                    + "&url=" + BluOSURL.queryEncode(inner)
            }
        default:
            break
        }
        return ScreenCard(
            title: title,
            subtitle: attr(node, "subtext"),
            image: attr(node, "image"),
            duration: radiotimeClock(attr(node, "duration")),
            playURI: play,
            browseURI: browse,
            nowPlayingMatch: file
        )
    }

    private static func radiotimeContext(service: String, title: String, type: String, path: String, idName: String, id: String) -> String {
        let url = path + "?service=" + BluOSURL.queryEncode(service) + "&" + idName + "=" + BluOSURL.queryEncode(id)
        return "/ui/browseContext?service=" + BluOSURL.queryEncode(service)
            + "&title=" + BluOSURL.queryEncode(title)
            + "&type=" + BluOSURL.queryEncode(type)
            + "&url=" + BluOSURL.queryEncode(url)
    }

    private static func radiotimeClock(_ raw: String) -> String {
        guard let total = Int(raw), total > 0 else { return raw == "0" ? "" : raw }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func parsePresets(_ xml: String) -> [Preset] {
        guard let root = parseRoot(xml) else { return [] }
        return root.children.compactMap { node in
            guard node.name == "preset" else { return nil }
            let id = node.attrs["id"] ?? node.directText("id")
            guard !id.isEmpty else { return nil }
            let name = node.attrs["name"] ?? node.directText("name")
            return Preset(id: id, name: name.isEmpty ? id : name)
        }
    }

    public static func parseSyncStatus(_ xml: String) -> SyncStatus? {
        guard let root = parseRoot(xml), root.name == "SyncStatus" else { return nil }
        var slaves: [GroupSlave] = []
        slaves.reserveCapacity(root.children.count)
        for node in root.children where node.name == "slave" {
            let host = (node.attrs["id"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if host.isEmpty { continue }
            let rawPort = (node.attrs["port"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let port: Int
            if let parsed = Int(rawPort), (1...65535).contains(parsed) {
                port = parsed
            } else {
                port = 11000
            }
            slaves.append(GroupSlave(host: host, port: port))
        }
        return SyncStatus(
            name: root.attrs["name"] ?? "",
            modelName: root.attrs["modelName"] ?? "",
            slaves: slaves
        )
    }

    public static func parseVolume(_ xml: String) -> VolumeState? {
        guard let root = parseRoot(xml), root.name == "volume" else { return nil }
        let mute = (root.attrs["mute"] ?? "") == "1"
        var level = Int(root.text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        if mute, let mv = root.attrs["muteVolume"], let n = Int(mv) { level = n }
        return VolumeState(
            level: level,
            db: root.attrs["db"] ?? "",
            mute: mute,
            muteDB: root.attrs["muteDb"] ?? ""
        )
    }

    /// Detail string when the document root is `<error>`, otherwise nil.
    public static func errorDetail(_ xml: String) -> String? {
        guard let root = parseRoot(xml), root.name == "error" else { return nil }
        // Most calls answer <error><detail>; the share form (/cp/AddShare) answers <error><message>.
        let detail = root.directText("detail")
        if !detail.isEmpty { return detail }
        let message = root.directText("message")
        return message.isEmpty ? "error" : message
    }

    public static func elementText(_ xml: String, named: String) -> String? {
        guard let root = parseRoot(xml) else { return nil }
        if root.name == named {
            return root.text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if root.children.contains(where: { $0.name == named }) {
            return root.directText(named)
        }
        return nil
    }

    private static func item(from node: Node) -> BrowseItem {
        BrowseItem(
            type: node.attrs["type"] ?? "",
            text: node.attrs["text"] ?? "",
            text2: node.attrs["text2"] ?? "",
            browseKey: node.attrs["browseKey"] ?? "",
            contextMenuKey: node.attrs["contextMenuKey"] ?? "",
            playURL: node.attrs["playURL"] ?? "",
            actionURL: node.attrs["actionURL"] ?? "",
            image: node.attrs["image"] ?? ""
        )
    }

    /// First `<search>` under a service. `<searchRequest>` is a "search this on another service" action, not search.
    private static func findSearch(_ node: Node) -> Node? {
        for child in node.children {
            if child.name == "search" { return child }
            if child.name == "searchRequest" { continue }
            if let found = findSearch(child) { return found }
        }
        return nil
    }

    private static func attr(_ node: Node, _ key: String) -> String {
        node.attrs[key] ?? ""
    }

    private static func flag(_ value: String?) -> Bool {
        value == "true" || value == "1"
    }

    private static func filter(from node: Node) -> ScreenFilter? {
        let text = attr(node, "text")
        guard !text.isEmpty else { return nil }
        let action = node.children.first { $0.name == "action" }
        return ScreenFilter(
            text: text,
            selected: flag(node.attrs["selected"]),
            actionURI: action?.attrs["URI"] ?? "",
            refreshScreen: flag(action?.attrs["refreshScreen"])
        )
    }

    private static func screenHeader(from node: Node) -> ScreenHeader {
        var buttons: [ScreenButton] = []
        for child in node.children where child.name == "button" {
            buttons.append(ScreenButton(text: attr(child, "text"), actionURI: link(child, type: "player-link")))
        }
        return ScreenHeader(
            image: attr(node, "image"),
            title: attr(node, "title"),
            subtitle: attr(node, "subTitle"),
            subSubtitle: attr(node, "subSubTitle"),
            buttons: buttons
        )
    }

    /// A top-level `<list>` is a search shelf or a home section. View All is its `<menuAction>`.
    private static func listRow(from node: Node, index: Int) -> ScreenRow {
        var browse = ""
        var viewAll = ""
        for child in node.children {
            switch child.name {
            case "action":
                if browse.isEmpty { browse = rowBrowse(child, title: attr(node, "title")) }
            case "menuAction":
                if viewAll.isEmpty {
                    viewAll = child.children.first { $0.name == "action" }?.attrs["URI"] ?? ""
                }
            default:
                break
            }
        }
        let cards = items(in: node)
        if viewAll.isEmpty, !browse.isEmpty, !attr(node, "title").isEmpty, !cards.isEmpty {
            viewAll = browse
        }
        let id = attr(node, "id")
        return ScreenRow(
            id: id.isEmpty ? "list-\(index)" : id,
            title: attr(node, "title"),
            scrollable: flag(node.attrs["scrollable"]),
            browseURI: browse,
            viewAllURI: viewAll,
            cards: cards,
            nextURI: nextLink(node)
        )
    }

    private static func rowBrowse(_ action: Node, title: String) -> String {
        let kind = action.attrs["type"] ?? ""
        if kind == "browse" { return action.attrs["URI"] ?? "" }
        if kind == "context-browse" { return contextBrowse(action, title: title) }
        return ""
    }

    private static func row(from node: Node, index: Int) -> ScreenRow {
        var browse = ""
        var viewAll = ""
        var cards: [ScreenCard] = []
        var next = ""
        for child in node.children {
            switch child.name {
            case "action":
                if browse.isEmpty { browse = rowBrowse(child, title: attr(node, "title")) }
            case "menuAction":
                if viewAll.isEmpty {
                    viewAll = child.children.first { $0.name == "action" }?.attrs["URI"] ?? ""
                }
            case "list":
                cards.append(contentsOf: items(in: child))
                next = nextLink(child)
            case "largeThumbnail", "smallThumbnail", "item":
                cards.append(card(from: child))
            default:
                break
            }
        }
        let id = attr(node, "id")
        return ScreenRow(
            id: id.isEmpty ? "row-\(index)" : id,
            title: attr(node, "title"),
            scrollable: flag(node.attrs["scrollable"]),
            browseURI: browse,
            viewAllURI: viewAll,
            cards: cards,
            nextURI: next
        )
    }

    private static func nextLink(_ list: Node) -> String {
        list.directText("nextLink")
    }

    private static func items(in list: Node) -> [ScreenCard] {
        list.children.compactMap { node in
            node.name == "item" ? card(from: node) : nil
        }
    }

    private static func card(from node: Node) -> ScreenCard {
        let subtitle = [attr(node, "subTitle"), attr(node, "subSubTitle")]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        let match = node.children.first { $0.name == "nowPlayingMatch" }?.attrs["value"] ?? ""
        // `<smallThumbnail>` carries `icon` instead of `image`.
        let image = attr(node, "image").isEmpty ? attr(node, "icon") : attr(node, "image")
        return ScreenCard(
            title: attr(node, "title"),
            subtitle: subtitle,
            image: image,
            duration: attr(node, "duration"),
            track: attr(node, "track"),
            playURI: link(node, type: "player-link"),
            browseURI: link(node, type: "browse"),
            nowPlayingMatch: match,
            circle: attr(node, "iconShape") == "circle" || attr(node, "imageShape") == "circle"
        )
    }

    /// First `<action>` or `<playAction>` of `type` with a URI. Album and playlist cards use `context-browse`.
    private static func link(_ node: Node, type: String) -> String {
        for child in node.children where child.name == "action" || child.name == "playAction" {
            let kind = child.attrs["type"] ?? ""
            guard let uri = child.attrs["URI"], !uri.isEmpty else { continue }
            if kind == type { return uri }
            if type == "browse", kind == "context-browse" { return contextBrowse(child, title: attr(node, "title")) }
        }
        return ""
    }

    /// `context-browse` URIs (`/Albums?…`, `/Playlists?…`) answer `<albums>`/`<playlists>`, not a screen.
    /// The player renders the detail screen (header, Play all, tracks) at `/ui/browseContext`.
    private static func contextBrowse(_ action: Node, title fallback: String) -> String {
        let uri = attr(action, "URI")
        var service = attr(action, "service")
        if service.isEmpty {
            service = URLComponents(string: uri)?.queryItems?.first { $0.name == "service" }?.value ?? ""
        }
        let title = attr(action, "title").isEmpty ? fallback : attr(action, "title")
        let kind = attr(action, "resultType")
        return "/ui/browseContext?service=" + BluOSURL.queryEncode(service)
            + "&title=" + BluOSURL.queryEncode(title)
            + "&type=" + BluOSURL.queryEncode(kind)
            + "&url=" + BluOSURL.queryEncode(uri)
    }

    private static func truthy(_ text: String) -> Bool {
        text == "1" || text == "true" || text == "True"
    }

    private static func parseRoot(_ xml: String) -> Node? {
        guard xml.utf8.count <= 8_000_000 else { return nil }
        if xml.range(of: "<!DOCTYPE", options: .caseInsensitive) != nil { return nil }
        if xml.range(of: "<!ENTITY", options: .caseInsensitive) != nil { return nil }
        let collector = Collector()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = collector
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), let root = collector.root else { return nil }
        return root
    }
}

private final class Node {
    var name: String
    var attrs: [String: String]
    var text: String = ""
    var children: [Node] = []

    init(name: String, attrs: [String: String]) {
        self.name = name
        self.attrs = attrs
    }

    func directText(_ name: String) -> String {
        children.first { $0.name == name }?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}

private final class Collector: NSObject, XMLParserDelegate {
    var stack: [Node] = []
    var root: Node?

    func parser(
        _ parser: XMLParser,
        didStartElement name: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        stack.append(Node(name: name, attrs: attributeDict))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement name: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard let node = stack.popLast() else { return }
        if let parent = stack.last {
            parent.children.append(node)
        } else {
            root = node
        }
    }
}
