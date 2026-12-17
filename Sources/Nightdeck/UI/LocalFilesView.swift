import SwiftUI

@MainActor
@Observable
final class LocalFilesUI {
    static let shared = LocalFilesUI()
    var selection = Set<UUID>()
}

/// Nightdeck's own queue of local files.
struct LocalFilesView: View {
    @Environment(AppModel.self) private var model
    @Bindable private var ui = LocalFilesUI.shared

    var body: some View {
        let items = model.localQueue.items
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(items.isEmpty ? "Local Files" : "Local Files · \(items.count)")
                    .font(.headline)
                Spacer()
                SymbolButton(systemName: "folder.badge.plus", help: "Add files…", action: model.openLocalFile)
                SymbolButton(systemName: DeckSymbol.clear, help: "Clear", destructive: true, enabled: !items.isEmpty) {
                    model.localQueue.clear()
                }
            }
            .padding(16)
            if items.isEmpty {
                Text("Open files with ⌘O or drop them on the window")
                    .foregroundStyle(Theme.secondary)
                    .padding(16)
                Spacer()
            } else {
                let highlighted = model.localQueue.highlighted
                List(selection: $ui.selection) {
                    ForEach(items) { item in
                        let current = item.id == highlighted
                        HStack(spacing: 10) {
                            Text(item.url.deletingPathExtension().lastPathComponent)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if current {
                                Image(systemName: "play.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                    .accessibilityLabel("Playing")
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onRowDoubleClick(enabled: true) { model.playLocal(item.id) }
                            .contextMenu {
                                Button("Play") { model.playLocal(item.id) }
                                Button("Remove") { model.localQueue.remove([item.id]) }
                            }
                            .listRowBackground(current ? Theme.accent.opacity(0.16) : Color.clear)
                    }
                    .onMove { from, to in model.localQueue.items.move(fromOffsets: from, toOffset: to) }
                }
                .onDeleteCommand { model.localQueue.remove(ui.selection) }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }
}
