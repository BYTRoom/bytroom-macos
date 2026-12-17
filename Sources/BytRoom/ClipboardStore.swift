import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ApplicationServices

struct ClipboardItem: Identifiable, Equatable {
    let id = UUID()
    let text: String?
    let imageData: Data?
    static func == (lhs: ClipboardItem, rhs: ClipboardItem) -> Bool {
        lhs.text == rhs.text && lhs.imageData == rhs.imageData
    }
}

final class ClipboardStore: ObservableObject {
    @Published var items: [ClipboardItem] = []
    @Published var enabled = true
    @Published var saveError: String?
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    init() { timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() } }
    private func poll() {
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard enabled else { return }
        let item: ClipboardItem
        if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]), png.count <= 20_000_000 {
            item = ClipboardItem(text: nil, imageData: png)
        } else if let text = board.string(forType: .string), !text.isEmpty {
            item = ClipboardItem(text: text, imageData: nil)
        } else { return }
        items.removeAll { $0 == item }
        items.insert(item, at: 0)
        if items.count > 30 { items.removeLast(items.count - 30) }
    }
    func copy(_ item: ClipboardItem) {
        let board = NSPasteboard.general
        board.clearContents()
        if let data = item.imageData { board.setData(data, forType: .png) }
        else if let text = item.text { board.setString(text, forType: .string) }
        lastChange = board.changeCount
    }
    func saveImage(_ data: Data) {
        let panel = NSSavePanel()
        panel.title = "Save image"
        panel.nameFieldStringValue = "Clipboard image.png"
        panel.allowedContentTypes = [.png]
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url, options: .atomic) }
            catch { saveError = error.localizedDescription }
        }
    }
}

struct ToolsView: View {
    @ObservedObject var store: ClipboardStore
    let settings: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(settings ? "Settings" : "Clipboard history").font(.title2.bold())
            if settings {
                Toggle("Save copied text and images during this session", isOn: $store.enabled)
                Text("History is kept in memory and cleared when BytRoom quits. It may contain sensitive information.").font(.callout).foregroundStyle(.secondary)
                Button("Clear clipboard history") { store.items.removeAll() }
                Divider()
                Text(AXIsProcessTrusted() ? "Accessibility access granted" : "Accessibility access needed for keyboard cleaning").font(.callout)
                Button("Open Accessibility Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                }
            } else if store.items.isEmpty {
                Text(store.enabled ? "Copied text and images will appear here." : "Clipboard history is paused in Settings.").foregroundStyle(.secondary)
            } else {
                Text("Select an item to copy it again.").font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.items) { item in
                            HStack {
                                Button { store.copy(item) } label: {
                                    Group {
                                        if let data = item.imageData, let image = NSImage(data: data) {
                                            Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 220, maxHeight: 110)
                                        } else { Text(item.text ?? "").lineLimit(3) }
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                }.buttonStyle(.plain)
                                if let data = item.imageData {
                                    Button { store.saveImage(data) } label: { Image(systemName: "square.and.arrow.down") }
                                        .help("Save image to Desktop").padding(.trailing, 10)
                                }
                            }.background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
                Button("Clear history") { store.items.removeAll() }
            }
            Spacer(minLength: 0)
        }.padding(24).frame(width: 400, height: 400, alignment: .topLeading)
            .alert("Couldn't save image", isPresented: Binding(get: { store.saveError != nil }, set: { if !$0 { store.saveError = nil } })) {
                Button("OK") { store.saveError = nil }
            } message: { Text(store.saveError ?? "") }
    }
}
