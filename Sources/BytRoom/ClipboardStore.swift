import AppKit
import SwiftUI

final class ClipboardStore: ObservableObject {
    @Published var items: [String] = []
    @Published var enabled = true
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
    }
    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard enabled, let text = board.string(forType: .string), !text.isEmpty else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > 30 { items.removeLast(items.count - 30) }
    }
    func copy(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        lastChange = board.changeCount
    }
}

struct ToolsView: View {
    @ObservedObject var store: ClipboardStore
    let settings: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(settings ? "Settings" : "Clipboard history").font(.title2.bold())
            if settings {
                Toggle("Save copied text during this session", isOn: $store.enabled)
                Text("History is stored in memory only and is cleared when BytRoom quits. Copied text may contain sensitive information.").font(.callout).foregroundStyle(.secondary)
                Button("Clear clipboard history") { store.items.removeAll() }
            } else if store.items.isEmpty {
                Text(store.enabled ? "Copied text will appear here." : "Clipboard history is paused in Settings.").foregroundStyle(.secondary)
            } else {
                Text("Select an item to copy it again.").font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.items, id: \.self) { item in
                            Button { store.copy(item) } label: {
                                Text(item).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading).padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Button("Clear history") { store.items.removeAll() }
            }
            Spacer(minLength: 0)
        }.padding(24).frame(width: 400, height: 400, alignment: .topLeading)
    }
}
