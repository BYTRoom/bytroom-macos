import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ServiceManagement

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
    @ObservedObject private var loginItem = LoginItemModel.shared
    let settings: Bool
    @State private var copiedID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(settings ? "Settings" : "BYTClip").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text(settings ? "Make BytRoom feel like yours." : "Everything you copied, close at hand.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: settings ? "gearshape" : "doc.on.clipboard")
                    .font(.system(size: 22)).foregroundStyle(.tint)
            }
            if settings {
                ScrollView { VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(get: { loginItem.requested }, set: { loginItem.setEnabled($0); NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) })) {
                            Text("Start at login").font(.headline)
                        }
                        Text(loginItem.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if loginItem.status == .requiresApproval {
                            Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                        }
                    }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
                    BYTDeviceSettingsView().padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
                    VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.on.clipboard.fill").font(.title3).foregroundStyle(.tint).frame(width: 35, height: 35).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Clipboard history").font(.headline)
                            Text(store.enabled ? "Collecting text and images" : "Collection is paused").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Clipboard history", isOn: $store.enabled).labelsHidden()
                            .onChange(of: store.enabled) { _ in NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                    }
                    Divider().opacity(0.5)
                    Text("Saved in memory for this session and cleared when BytRoom quits. Copied content may be sensitive.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Clear clipboard history") { clear() }.disabled(store.items.isEmpty)
                    }.padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.08)))
                }.padding(.bottom, 4) }
                Spacer()
            } else {
                HStack {
                    Text("RECENT").font(.caption.weight(.bold)).tracking(1).foregroundStyle(.secondary)
                    Text("\(store.items.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if !store.items.isEmpty { Button("Clear") { clear() }.buttonStyle(.plain).font(.callout).foregroundStyle(.secondary) }
                }
                if store.items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.on.clipboard").font(.system(size: 30)).foregroundStyle(.secondary.opacity(0.6))
                        Text(store.enabled ? "Your clipboard is clear" : "Clipboard history is paused").font(.headline)
                        Text(store.enabled ? "Copy text or an image to see it here." : "Turn it back on in Settings.").font(.callout).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(store.items) { item in
                                HStack(spacing: 10) {
                                    Button {
                                        store.copy(item)
                                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { copiedID = item.id }
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { if copiedID == item.id { copiedID = nil } }
                                    } label: {
                                        HStack(alignment: .top, spacing: 12) {
                                            Image(systemName: item.imageData == nil ? "text.alignleft" : "photo")
                                                .font(.system(size: 15)).foregroundStyle(.tint).frame(width: 30, height: 30).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
                                            VStack(alignment: .leading, spacing: 5) {
                                                if let data = item.imageData, let image = NSImage(data: data) {
                                                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 250, maxHeight: 120).clipShape(RoundedRectangle(cornerRadius: 8))
                                                } else { Text(item.text ?? "").lineLimit(3).multilineTextAlignment(.leading) }
                                                Text(copiedID == item.id ? "Copied" : (item.imageData == nil ? "Text" : "Image"))
                                                    .font(.caption).foregroundStyle(copiedID == item.id ? Color.accentColor : Color.secondary)
                                            }
                                            Spacer(minLength: 0)
                                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if let data = item.imageData {
                                        Button { store.saveImage(data) } label: { Image(systemName: "square.and.arrow.down").frame(width: 32, height: 32) }
                                            .buttonStyle(.plain).help("Save image to Desktop").padding(.trailing, 10)
                                    }
                                }.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.08)))
                            }
                        }.padding(.vertical, 2)
                    }
                }
            }
        }.padding(24).frame(minWidth: 400, minHeight: 400, alignment: .topLeading)
            .background(SearchGlassBackground())
            .alert("Couldn't save image", isPresented: Binding(get: { store.saveError != nil }, set: { if !$0 { store.saveError = nil } })) {
                Button("OK") { store.saveError = nil }
            } message: { Text(store.saveError ?? "") }
    }
    func clear() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { store.items.removeAll() }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}
