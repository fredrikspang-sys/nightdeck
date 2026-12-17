import NightdeckCore
import SwiftUI

enum DeckSection: String, CaseIterable, Identifiable {
    case now = "Now Playing"
    case library = "Library"
    case queue = "Queue"
    case playlists = "Playlists"
    case local = "Local Files"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .now: "music.note"
        case .library: "square.stack"
        case .queue: "list.number"
        case .playlists: "music.note.list"
        case .local: "folder"
        }
    }
}

enum SidebarPick: Hashable {
    case now
    case library
    case queue
    case playlists
    case local
    case service(String)
}

@MainActor
@Observable
final class ShellUI {
    static let shared = ShellUI()
    var pick: SidebarPick = .now

    var section: DeckSection {
        get {
            switch pick {
            case .library: .library
            case .queue: .queue
            case .playlists: .playlists
            case .local: .local
            case .now, .service: .now
            }
        }
        set { select(newValue) }
    }

    var serviceName: String? {
        if case .service(let name) = pick { return name }
        return nil
    }

    func select(_ section: DeckSection) {
        switch section {
        case .now: pick = .now
        case .library: pick = .library
        case .queue: pick = .queue
        case .playlists: pick = .playlists
        case .local: pick = .local
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var shell = ShellUI.shared
        @Bindable var services = ServiceUI.shared
        NavigationSplitView {
            GeometryReader { geo in
            let count = CGFloat(6 + model.streamingServices.count)
            // The reader starts below the title bar and runs to the window bottom, under the player area.
            let available = geo.size.height - 108
            let pad = max(0, (available / count - 28) / 2)
            List(selection: $shell.pick) {
                sectionRow(.now, pad: pad)
                sectionRow(.library, pad: pad)
                ForEach(model.streamingServices) { service in
                    ServiceNavLabel(service: service).padding(.vertical, pad).tag(SidebarPick.service(service.name))
                }
                Button {
                    services.beginManage()
                } label: {
                    Label("Music Services…", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, pad)
                }
                .buttonStyle(.plain)
                .disabled(model.host.isEmpty)
                sectionRow(.queue, pad: pad)
                sectionRow(.local, pad: pad)
                sectionRow(.playlists, pad: pad)
            }
            .listStyle(.sidebar)
            .navigationTitle("Nightdeck")
            .toolbarTitleDisplayMode(.inline)
            .frame(minWidth: 180)
            .safeAreaInset(edge: .bottom) { SidebarTransport() }
            .safeAreaInset(edge: .top, spacing: 0) { Divider() }
            }
        } detail: {
            detail
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        PlayerWindowHeader()
                    }
                }
        }
        .toolbarRole(.editor)
        .background(Theme.bg)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            model.addLocalFiles(files)
            return true
        }
        .task {
            // `start` is idempotent and the poll task is not this view's task.
            // Closing the window cancels this `.task` and does not reconnect.
            // Media keys are attached from `start`, so they keep updating with the window closed.
            model.start()
        }
        .sheet(item: $services.sheet, onDismiss: {
            services.credentialService = ""
            services.credentialWasAbsent = false
            Task { await model.refreshServices() }
        }) { kind in
            ServiceSignInSheet(
                host: model.host,
                page: sheetPage(kind, services: services),
                waiting: model.services == nil,
                note: sheetNote(kind, services: services),
                dismiss: { services.sheet = nil }
            )
            .task {
                while !Task.isCancelled {
                    let list = await model.refreshServices()
                    if services.noteServices(list.map(\.name)) { return }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
        }
    }

    private func sectionRow(_ section: DeckSection, pad: CGFloat) -> some View {
        let pick: SidebarPick = switch section {
        case .now: .now
        case .library: .library
        case .queue: .queue
        case .playlists: .playlists
        case .local: .local
        }
        return Label(section.rawValue, systemImage: section.symbol).padding(.vertical, pad).tag(pick)
    }

    @ViewBuilder
    private var detail: some View {
        switch ShellUI.shared.pick {
        case .now: NowPlayingView()
        case .library: LibraryView()
        case .queue: QueueView()
        case .playlists: PlaylistsView()
        case .local: LocalFilesView()
        case .service(let name): ServiceView(serviceName: name)
        }
    }

    private func sheetPage(_ kind: ServiceSheet, services: ServiceUI) -> URL? {
        switch kind {
        case .manage:
            return PlayerWeb.manageServicesURL(host: model.host, servicesURL: model.manageServicesPath)
        case .credentials:
            return PlayerWeb.credentialsURL(host: model.host, service: services.credentialService)
        }
    }

    private func sheetNote(_ kind: ServiceSheet, services: ServiceUI) -> String {
        switch kind {
        case .manage:
            "Enable or sign in to a service on this page, then close."
        case .credentials where services.credentialWasAbsent:
            "Finish signing in in the window that opens."
        case .credentials:
            "Sign in or out on this page, then close."
        }
    }
}

private struct ServiceNavLabel: View {
    var service: MusicService
    @Environment(AppModel.self) private var model

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 0) {
                Text(service.displayName)
                if !service.hint.isEmpty {
                    Text(service.hint).font(.caption2).foregroundStyle(Theme.tertiary)
                }
            }
        } icon: {
            let key = ArtCache.key(host: model.host, port: model.port, path: service.icon)
            if let image = ShownArt.shared.image(key) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: service.symbol)
            }
        }
        .task(id: ShownArt.shared.loadID(host: model.host, port: model.port, path: service.icon)) {
            let host = model.host
            let port = model.port
            let key = ArtCache.key(host: host, port: port, path: service.icon)
            guard !key.isEmpty, ShownArt.shared.image(key) == nil else { return }
            let loaded = await ArtCache.shared.image(host: host, port: port, path: service.icon) { await model.artwork(path: $0) }
            guard !Task.isCancelled, model.host == host, model.port == port, let loaded else { return }
            ShownArt.shared.store(key, loaded)
        }
    }
}

/// Previous, play/pause and next, pinned under the sidebar items.
private struct SidebarTransport: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let playing = model.status.state.isPlaying
        VStack(spacing: 0) {
            SeekBlock(status: model.status, connected: model.connected, compact: true)
                .padding(.horizontal, 12)
            HStack(spacing: 10) {
            button(DeckSymbol.previous, help: "Previous", action: model.previous)
            Button(action: model.togglePlayPause) {
                Image(systemName: playing ? DeckSymbol.pause : DeckSymbol.play)
                    .symbolEffect(.pulse, isActive: playing)
                    .foregroundStyle(playing ? Theme.fader : Theme.text)
            }
            .buttonStyle(RaisedButtonStyle())
            .disabled(!model.connected)
            .help(playing ? "Pause" : "Play")
            .accessibilityLabel(playing ? "Pause" : "Play")
            button(DeckSymbol.next, help: "Next", action: model.next)
        }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .padding(.top, 4)
        .background(Color(red: 55 / 255, green: 52 / 255, blue: 57 / 255))
        .overlay(alignment: .top) { Divider() }
    }

    private func button(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(RaisedButtonStyle())
        .disabled(!model.connected)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Raised key: lighter face, light top edge, soft shadow. Pressed looks pushed in.
private struct RaisedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.body)
            .frame(width: 40, height: 26)
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(
                        colors: pressed
                            ? [Color.white.opacity(0.06), Color.white.opacity(0.10)]
                            : [Color.white.opacity(0.18), Color.white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color.white.opacity(pressed ? 0.08 : 0.16), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(pressed ? 0 : 0.45), radius: 1.5, y: 1)
            }
            .offset(y: pressed ? 1 : 0)
            .contentShape(Rectangle())
    }
}
