import AppKit
import AuthenticationServices
import NightdeckCore
import SwiftUI
import WebKit

enum ServiceSheet: String, Identifiable {
    case manage
    case credentials
    var id: String { rawValue }
}

private struct BrowseFrame {
    var path: String
    var screen: Screen
    var loadedAt: Date
    var scrollOffset: CGFloat?
}

@MainActor
@Observable
final class ServiceUI {
    static let shared = ServiceUI()

    var query = ""
    var loading = false
    var error: String?
    var sheet: ServiceSheet?
    var credentialService = ""
    /// True after the credentials service has been seen absent, so the next appearance closes the sheet.
    var credentialWasAbsent = false
    /// Id of the row whose `<nextLink>` page is loading.
    var loadingMore: String?
    var scrollOffset: CGFloat?
    var pendingScrollOffset: CGFloat?

    private var stack: [BrowseFrame] = []
    private var generation = 0
    private var loadedEndpoint = ""

    var screen: Screen? { stack.last?.screen }
    var depth: Int { stack.count }

    func prepare(_ model: AppModel, service: String) {
        let endpoint = "\(model.host):\(model.port):\(service)"
        guard endpoint != loadedEndpoint else { return }
        loadedEndpoint = endpoint
        drop()
        query = ""
    }

    func drop() {
        generation += 1
        stack = []
        error = nil
        loading = false
        scrollOffset = nil
        pendingScrollOffset = nil
    }

    func reloadAfterReconnect(_ model: AppModel) async {
        guard let name = ShellUI.shared.serviceName,
              model.streamingServices.contains(where: { $0.name == name && model.canBrowse($0) }),
              let path = stack.last?.path else { return }
        await load(model, path: path, mode: .replace)
    }

    func showHomeIfNeeded(_ model: AppModel) async {
        guard model.connected, let name = ShellUI.shared.serviceName else { return }
        if model.services != nil, !model.streamingServices.contains(where: { $0.name == name && model.canBrowse($0) }) { return }
        let home = PlayerWeb.homePath(service: name)
        if stack.isEmpty {
            await load(model, path: home, mode: .root)
            return
        }
        guard stack.count == 1, let frame = stack.first, frame.path == home else { return }
        let expiry = frame.screen.expirySeconds
        guard expiry > 0, Date().timeIntervalSince(frame.loadedAt) >= Double(expiry) else { return }
        await load(model, path: home, mode: .replace)
    }

    func search(_ model: AppModel) async {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let service = current(model), service.hasSearch else { return }
        await load(model, mode: .push) {
            try await ServiceSearch.search(service, expr: text) { path in
                try await model.fetchScreen(path)
            }
        }
    }

    func open(_ model: AppModel, _ path: String) async {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await load(model, path: trimmed, mode: .push)
    }

    func activate(_ model: AppModel, _ card: ScreenCard) async {
        if !card.browseURI.isEmpty {
            await open(model, card.browseURI)
        } else if !card.playURI.isEmpty {
            model.playServiceItem(card)
        }
    }

    /// Follows a row's `<nextLink>` and appends the bare `<list>` it returns to that row.
    func more(_ model: AppModel, rowID: String) async {
        guard loadingMore == nil, let top = stack.indices.last,
              let at = stack[top].screen.rows.firstIndex(where: { $0.id == rowID }) else { return }
        let uri = stack[top].screen.rows[at].nextURI
        guard !uri.isEmpty else { return }
        loadingMore = rowID
        defer { loadingMore = nil }
        let token = generation
        do {
            let page = try await model.fetchScreen(uri)
            guard token == generation, top < stack.count,
                  let now = stack[top].screen.rows.firstIndex(where: { $0.id == rowID }) else { return }
            let next = page.rows.first
            stack[top].screen.rows[now].cards += next?.cards ?? []
            stack[top].screen.rows[now].nextURI = next?.nextURI ?? ""
        } catch is CancellationError {
            return
        } catch {
            guard token == generation else { return }
            self.error = PlayerMessages.describe(error, host: model.host)
        }
    }

    func back(_ model: AppModel) {
        guard stack.count > 1 else { return }
        generation += 1
        loading = false
        stack.removeLast()
        error = nil
        pendingScrollOffset = stack.last?.scrollOffset
        Task { await showHomeIfNeeded(model) }
    }

    func beginManage() {
        credentialService = ""
        credentialWasAbsent = false
        sheet = .manage
    }

    func beginAccount(_ name: String, listed: Bool) {
        credentialService = name
        credentialWasAbsent = !listed
        sheet = .credentials
    }

    /// Closes a per-service sign-in once that service is listed. The manage-services sheet stays open.
    func noteServices(_ names: [String]) -> Bool {
        guard sheet == .credentials, !credentialService.isEmpty else { return false }
        if names.contains(credentialService) {
            if credentialWasAbsent {
                sheet = nil
                return true
            }
        } else {
            credentialWasAbsent = true
        }
        return false
    }

    private func current(_ model: AppModel) -> MusicService? {
        guard let name = ShellUI.shared.serviceName else { return nil }
        return model.streamingServices.first { $0.name == name }
    }

    private enum Mode { case root, push, replace }

    private func load(_ model: AppModel, path: String, mode: Mode) async {
        await load(model, mode: mode) { (path: path, screen: try await model.fetchScreen(path)) }
    }

    private func load(
        _ model: AppModel,
        mode: Mode,
        fetch: () async throws -> (path: String, screen: Screen)
    ) async {
        generation += 1
        let token = generation
        loading = true
        defer { if token == generation { loading = false } }
        do {
            let found = try await fetch()
            guard token == generation else { return }
            error = found.screen.isCanceledSearch ? found.screen.notice : nil
            let frame = BrowseFrame(path: found.path, screen: found.screen, loadedAt: Date())
            switch mode {
            case .root:
                stack = [frame]
                pendingScrollOffset = nil
            case .push:
                if !stack.isEmpty {
                    stack[stack.count - 1].scrollOffset = scrollOffset
                }
                stack.append(frame)
                pendingScrollOffset = nil
            case .replace:
                if stack.isEmpty { stack = [frame] } else { stack[stack.count - 1] = frame }
                pendingScrollOffset = nil
            }
        } catch is CancellationError {
            return
        } catch {
            guard token == generation else { return }
            self.error = PlayerMessages.describe(error, host: model.host)
        }
    }
}

struct ServiceView: View {
    var serviceName: String
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var ui = ServiceUI.shared
        Group {
            if model.host.isEmpty {
                note("Choose a player")
            } else if !model.connected {
                note(model.lastError ?? "Connecting to \(model.host)…", danger: model.lastError != nil)
            } else if model.services == nil {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Loading…").foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let service = service(model) {
                if service.isSpotify {
                    note("Play from the Spotify app. BluOS receives Spotify Connect, but Nightdeck cannot browse Spotify.")
                } else if !model.canBrowse(service) {
                    unverified(ui, service)
                } else {
                    browser(ui)
                }
            } else {
                note("This service is not signed in on this player.")
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .task(id: "\(model.host):\(model.port):\(model.connected):\(serviceName):\(model.browseAnyway.contains(serviceName))") {
            ui.prepare(model, service: serviceName)
            guard model.connected else { return }
            await ui.showHomeIfNeeded(model)
        }
    }

    private func note(_ text: String, danger: Bool = false) -> some View {
        Text(text)
            .foregroundStyle(danger ? Theme.danger : Theme.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func unverified(_ ui: ServiceUI, _ service: MusicService) -> some View {
        VStack(spacing: 12) {
            Text("Sign in to \(service.displayName)")
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("Sign in") { ui.beginAccount(serviceName, listed: true) }
                Button("Browse anyway") { model.allowBrowse(serviceName) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func service(_ model: AppModel) -> MusicService? {
        model.streamingServices.first { $0.name == serviceName }
    }

    private func searchPrompt(_ service: MusicService?) -> String {
        let prompt = service?.searchPrompt ?? ""
        return prompt.isEmpty ? "Search" : prompt
    }

    private func browser(_ ui: ServiceUI) -> some View {
        @Bindable var ui = ui
        let service = service(model)
        let heading: String = {
            if let title = ui.screen?.navigationTitle, !title.isEmpty { return title }
            return service?.displayName ?? "Music"
        }()
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if ui.depth > 1 {
                    SymbolButton(systemName: DeckSymbol.back, help: "Back") { ui.back(model) }
                }
                Text(heading)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if ui.loading, service?.hasSearch != true { ProgressView().controlSize(.small) }
                if service?.isCloud == true {
                    Button("Account") { ui.beginAccount(serviceName, listed: true) }
                        .help("Account")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            if service?.hasSearch == true {
                HStack(spacing: 8) {
                    TextField(searchPrompt(service), text: $ui.query)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await ui.search(model) } }
                    SymbolButton(systemName: DeckSymbol.search, help: "Search", bordered: true) {
                        Task { await ui.search(model) }
                    }
                    if ui.loading { ProgressView().controlSize(.small) }
                }
                .padding(16)
            }
            if let error = ui.error {
                Text(error).font(.callout).foregroundStyle(Theme.danger).padding(.horizontal, 16)
            }
            if let note = model.serviceNote {
                Text(note.text)
                    .font(.footnote)
                    .foregroundStyle(note.isFailure ? Theme.danger : Theme.fader)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(note.text)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let screen = ui.screen {
                        if let header = screen.header {
                            headerView(header)
                        }
                        ForEach(screen.rows) { row in
                            rowView(ui, row)
                        }
                    } else if !ui.loading {
                        Text("Nothing here").foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .padding(.top, service?.hasSearch == true ? 0 : 16)
                .background {
                    ScrollOffsetBridge(offset: $ui.scrollOffset, pending: $ui.pendingScrollOffset)
                }
            }
        }
    }

    private func headerView(_ header: ScreenHeader) -> some View {
        HStack(alignment: .top, spacing: 16) {
            art(header.image, side: 140)
            VStack(alignment: .leading, spacing: 6) {
                Text(header.title.isEmpty ? " " : header.title)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                if !header.subtitle.isEmpty {
                    Text(header.subtitle).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                if !header.subSubtitle.isEmpty {
                    Text(header.subSubtitle).font(.caption).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    ForEach(header.buttons) { button in
                        Button(button.text) { model.performPlayerLink(button.actionURI) }
                            .buttonStyle(.bordered)
                            .disabled(!model.connected || button.actionURI.isEmpty)
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func rowView(_ ui: ServiceUI, _ row: ScreenRow) -> some View {
        if row.cards.isEmpty {
            if !row.title.isEmpty {
                Button {
                    Task { await ui.open(model, row.browseURI.isEmpty ? row.viewAllURI : row.browseURI) }
                } label: {
                    HStack {
                        Text(row.title).font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(row.browseURI.isEmpty && row.viewAllURI.isEmpty)
            }
        } else if row.scrollable {
            VStack(alignment: .leading, spacing: 6) {
                rowTitle(ui, row)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 8) {
                        ForEach(Array(row.cards.enumerated()), id: \.offset) { _, card in
                            carouselCard(ui, card).frame(width: Self.tile)
                        }
                        moreButton(ui, row)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                rowTitle(ui, row)
                ForEach(Array(row.cards.enumerated()), id: \.offset) { _, card in
                    trackRow(ui, card)
                }
                moreButton(ui, row)
            }
        }
    }

    @ViewBuilder
    private func rowTitle(_ ui: ServiceUI, _ row: ScreenRow) -> some View {
        if !row.title.isEmpty || !row.viewAllURI.isEmpty {
            HStack(spacing: 8) {
                Text(row.title).font(.headline).lineLimit(1)
                Spacer(minLength: 8)
                if !row.viewAllURI.isEmpty {
                    Button("View All") { Task { await ui.open(model, row.viewAllURI) } }
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private static let tile: CGFloat = 120

    @ViewBuilder
    private func moreButton(_ ui: ServiceUI, _ row: ScreenRow) -> some View {
        if !row.nextURI.isEmpty {
            Button {
                Task { await ui.more(model, rowID: row.id) }
            } label: {
                if ui.loadingMore == row.id { ProgressView().controlSize(.small) } else { Text("More") }
            }
            .buttonStyle(.borderless)
            .disabled(ui.loadingMore != nil)
            .padding(.vertical, 4)
        }
    }

    private func carouselCard(_ ui: ServiceUI, _ card: ScreenCard) -> some View {
        let cue = model.servicePlayCue(for: card)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                Button { Task { await ui.activate(model, card) } } label: {
                    art(card.image, side: Self.tile, circle: card.circle)
                }
                .buttonStyle(.plain)
                if !card.playURI.isEmpty && (!card.browseURI.isEmpty || cue != .idle) {
                    playBadge(card).padding(4)
                }
            }
            Button { Task { await ui.activate(model, card) } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.title.isEmpty ? " " : card.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(cue == .playing ? Theme.fader : Theme.text)
                        .lineLimit(1)
                        .multilineTextAlignment(card.circle ? .center : .leading)
                    if !card.subtitle.isEmpty {
                        Text(card.subtitle)
                            .font(.caption2)
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: card.circle ? .center : .leading)
            }
            .buttonStyle(.plain)
        }
    }

    private func trackRow(_ ui: ServiceUI, _ card: ScreenCard) -> some View {
        let cue = model.servicePlayCue(for: card)
        let title = HStack(spacing: 10) {
            art(card.image, side: 36, circle: card.circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(trackTitle(card))
                    .lineLimit(1)
                    .foregroundStyle(cue == .playing ? Theme.fader : Theme.text)
                if !card.subtitle.isEmpty {
                    Text(card.subtitle).font(.caption).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !card.duration.isEmpty {
                Text(card.duration).font(.caption.monospacedDigit()).foregroundStyle(Theme.tertiary)
            }
            if !card.playURI.isEmpty, card.browseURI.isEmpty {
                playMark(cue)
            }
        }
        .contentShape(Rectangle())
        return HStack(spacing: 10) {
            trackTitleClicks(ui, card, title)
            if !card.playURI.isEmpty, !card.browseURI.isEmpty {
                playBadge(card)
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(cue == .playing ? Theme.fader.opacity(0.16) : Color.clear)
        }
    }

    /// Single click stays activate (play or open). Double-click plays when a play link exists.
    @ViewBuilder
    private func trackTitleClicks(_ ui: ServiceUI, _ card: ScreenCard, _ title: some View) -> some View {
        let activate: () -> Void = { Task { await ui.activate(model, card) } }
        let play: () -> Void = { model.playServiceItem(card) }
        if card.playURI.isEmpty {
            Button(action: activate) { title }.buttonStyle(.plain)
        } else if card.browseURI.isEmpty {
            Button { ClickGate.play(id: card.id, activate) } label: { title }
                .buttonStyle(.plain)
                .onRowDoubleClick(enabled: true) { ClickGate.play(id: card.id, play) }
        } else {
            title.gesture(
                TapGesture(count: 2).onEnded(play)
                    .exclusively(before: TapGesture().onEnded(activate))
            )
        }
    }

    private func trackTitle(_ card: ScreenCard) -> String {
        if card.track.isEmpty { return card.title.isEmpty ? " " : card.title }
        return "\(card.track)  \(card.title)"
    }

    private func playBadge(_ card: ScreenCard) -> some View {
        let cue = model.servicePlayCue(for: card)
        return Button { model.playServiceItem(card) } label: {
            ZStack {
                if cue == .pending {
                    ProgressView()
                        .controlSize(.mini)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(cue == .playing ? Color.black.opacity(0.85) : Theme.text)
                        .accessibilityHidden(true)
                }
            }
            .padding(6)
            .frame(width: 26, height: 26)
            .background(cue == .playing ? Theme.fader : Color.black.opacity(0.55))
            .clipShape(Circle())
        }
        .buttonStyle(.borderless)
        .disabled(!model.connected || cue == .pending)
        .help(cue == .playing ? "Playing" : "Play")
        .accessibilityLabel(cue == .playing ? "Playing" : "Play")
    }

    @ViewBuilder
    private func playMark(_ cue: LibraryCue) -> some View {
        if cue == .pending {
            ProgressView()
                .controlSize(.small)
                .frame(width: 22, height: 22)
                .accessibilityLabel("Play")
        } else if cue == .playing {
            Image(systemName: "play.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.fader)
                .frame(width: 22, height: 22)
                .accessibilityLabel("Playing")
        }
    }

    private func art(_ path: String, side: CGFloat, circle: Bool = false) -> some View {
        RemoteArt(path: path)
            .frame(width: side, height: side)
            .background(Theme.panel)
            .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: side > 80 ? 6 : 4)))
    }
}

private struct RemoteArt: View {
    var path: String
    @Environment(AppModel.self) private var model

    var body: some View {
        let key = ArtCache.key(host: model.host, port: model.port, path: path)
        let image = ShownArt.shared.image(key)
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if path.isEmpty {
                Image(systemName: "music.note").foregroundStyle(Theme.tertiary)
            } else {
                Theme.panel
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: ShownArt.shared.loadID(host: model.host, port: model.port, path: path)) {
            let host = model.host
            let port = model.port
            let key = ArtCache.key(host: host, port: port, path: path)
            guard !key.isEmpty, ShownArt.shared.image(key) == nil else { return }
            let loaded = await ArtCache.shared.image(host: host, port: port, path: path) { await model.artwork(path: $0) }
            guard !Task.isCancelled, model.host == host, model.port == port, let loaded else { return }
            ShownArt.shared.store(key, loaded)
        }
    }
}

struct ServiceSignInSheet: View {
    var host: String
    var page: URL?
    var waiting: Bool
    var note: String
    var dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(note)
                .font(.callout)
                .foregroundStyle(Theme.secondary)
            Group {
                if let page {
                    ServiceWebView(host: host, url: page)
                } else if waiting {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("This player did not offer a services page.")
                        .foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            HStack {
                Spacer()
                Button("Done", action: dismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 480)
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }
}

private struct ServiceWebView: NSViewRepresentable {
    var host: String
    var url: URL

    func makeCoordinator() -> Coordinator { Coordinator(host: host) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        context.coordinator.attach(web, host: host)
        context.coordinator.loaded = url
        web.load(URLRequest(url: url))
        return web
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.attach(webView, host: host)
        guard url != context.coordinator.loaded else { return }
        context.coordinator.loaded = url
        webView.load(URLRequest(url: url))
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.endSignIn()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, ASWebAuthenticationPresentationContextProviding {
        var host: String
        var loaded: URL?
        private weak var webView: WKWebView?
        /// Held for the life of the system sign-in sheet. The session does not retain its presenter.
        private var signInSession: ASWebAuthenticationSession?

        init(host: String) { self.host = host }

        func attach(_ webView: WKWebView, host: String) {
            self.webView = webView
            self.host = host
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let decision = SoviURL.decision(for: url, playerHost: host)
            switch decision {
            case .allow:
                decisionHandler(.allow)
            case .cancel, .external, .player:
                decisionHandler(.cancel)
                follow(decision, webView: webView)
            }
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
            guard let url = soviURL(from: error) else { return }
            follow(SoviURL.decision(for: url, playerHost: host), webView: webView)
        }

        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            webView?.window ?? NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        }

        func endSignIn() {
            let session = signInSession
            signInSession = nil
            session?.cancel()
        }

        private func follow(_ decision: SoviURL.Decision, webView: WKWebView) {
            switch decision {
            case .allow, .cancel:
                break
            case .external(let href):
                beginSignIn(href, webView: webView)
            case .player(let page):
                webView.load(URLRequest(url: page))
            }
        }

        /// Google runs in the system sign-in sheet, which takes the final `sovi://` callback itself.
        private func beginSignIn(_ href: URL, webView: WKWebView) {
            self.webView = webView
            guard SoviURL.browserURL(href) != nil, signInSession == nil else { return }
            let session = ASWebAuthenticationSession(url: href, callbackURLScheme: "sovi") { [weak self] callback, error in
                Task { @MainActor in
                    self?.finishSignIn(callback: callback, error: error)
                }
            }
            session.prefersEphemeralWebBrowserSession = false
            session.presentationContextProvider = self
            signInSession = session
            if !session.start() {
                signInSession = nil
                if let page = SoviURL.browserURL(href) { NSWorkspace.shared.open(page) }
            }
        }

        private func finishSignIn(callback: URL?, error: Error?) {
            signInSession = nil
            if callback != nil || isCanceledLogin(error) {
                Task { await AppModel.shared.refreshServices() }
            }
            guard let callback, let page = SoviURL.credentialsPage(for: callback, playerHost: host) else { return }
            webView?.load(URLRequest(url: page))
        }

        private func isCanceledLogin(_ error: Error?) -> Bool {
            guard let error else { return false }
            let ns = error as NSError
            return ns.domain == ASWebAuthenticationSessionErrorDomain
                && ns.code == ASWebAuthenticationSessionError.Code.canceledLogin.rawValue
        }

        private func soviURL(from error: Error) -> URL? {
            let info = (error as NSError).userInfo
            let url = (info[NSURLErrorFailingURLErrorKey] as? URL)
                ?? (info[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:))
            guard let url, url.scheme?.caseInsensitiveCompare("sovi") == .orderedSame else { return nil }
            return url
        }
    }
}
