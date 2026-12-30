import AppKit
import SwiftUI
import QuickLookThumbnailing

struct FolderResult: Identifiable {
    let url: URL
    let isDirectory: Bool
    let relativePath: String
    var id: URL { url }
}

enum FolderSearchEngine {
    static func search(root: URL, term: String, isCancelled: () -> Bool) -> ([FolderResult], Bool, Bool) {
        let manager = FileManager.default
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        var hadError = false
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let enumerator = manager.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in hadError = true; return true }) else { return ([], false, true) }
        var found: [FolderResult] = []
        var limited = false
        while let item = enumerator.nextObject() as? URL {
            if isCancelled() { break }
            guard let values = try? item.resourceValues(forKeys: Set(keys)) else { hadError = true; continue }
            // FileManager's URL enumerator does not traverse symbolic links.
            // Calling skipDescendants on a link can skip unrelated entries.
            if values.isSymbolicLink == true { continue }
            if item.lastPathComponent.localizedStandardContains(term) {
                let resolvedPath = item.resolvingSymlinksInPath().standardizedFileURL.path
                let rootPrefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
                guard resolvedPath.hasPrefix(rootPrefix) else { hadError = true; continue }
                let path = String(resolvedPath.dropFirst(rootPrefix.count))
                found.append(FolderResult(url: item, isDirectory: values.isDirectory == true, relativePath: path))
                if found.count == 500 { limited = true; break }
            }
        }
        return (found.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }, limited, hadError)
    }
}

@MainActor final class FolderSearchModel: ObservableObject {
    @Published var folder: URL?
    @Published var query = "" { didSet { scheduleSearch() } }
    @Published var results: [FolderResult] = []
    @Published var searching = false
    @Published var incomplete = false
    @Published var unreadable = false
    private var task: Task<Void, Never>?

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url.standardizedFileURL
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        scheduleSearch()
    }

    func scheduleSearch() {
        task?.cancel()
        results = []; incomplete = false; unreadable = false
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root = folder, !term.isEmpty else { searching = false; return }
        searching = true
        task = Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }
            let search = Task.detached(priority: .userInitiated) { () -> ([FolderResult], Bool, Bool) in
                FolderSearchEngine.search(root: root, term: term, isCancelled: { Task.isCancelled })
            }
            let output = await withTaskCancellationHandler(operation: { await search.value }, onCancel: { search.cancel() })
            guard !Task.isCancelled else { return }
            results = output.0; incomplete = output.1; unreadable = output.2; searching = false
        }
    }
    deinit { task?.cancel() }
}

struct FolderSearchView: View {
    @StateObject private var model = FolderSearchModel()
    @FocusState private var searchFocused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("BYTSearch").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("Find what you need, right where you left it.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "sparkle.magnifyingglass").font(.system(size: 22)).foregroundStyle(.tint)
            }
            Button { model.chooseFolder(); searchFocused = model.folder != nil } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").font(.title3).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.folder?.lastPathComponent ?? "Choose a folder").fontWeight(.semibold).lineLimit(1)
                        Text(model.folder?.path ?? "Search stays inside the folder you select").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(model.folder == nil ? "Choose" : "Change").font(.callout.weight(.medium))
                    Image(systemName: "chevron.down").font(.caption)
                }.padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.08), lineWidth: 1))
            }.buttonStyle(.plain)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search files and folders", text: $model.query).textFieldStyle(.plain).focused($searchFocused).disabled(model.folder == nil)
                if model.searching { ProgressView().controlSize(.small) }
                else if !model.query.isEmpty { Button { model.query = ""; searchFocused = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear search") }
            }.padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.1)))
            HStack {
                Text(model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "RESULTS" : "\(model.results.count) RESULTS").font(.caption.weight(.bold)).tracking(1).foregroundStyle(.secondary)
                Spacer()
                if model.incomplete { Text("Showing first 500 matches").font(.caption).foregroundStyle(.secondary) }
            }
            Group {
                if model.folder == nil || model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    emptyState("Start with a folder", detail: "Choose a folder and type a name to search within it.", symbol: "folder.badge.questionmark")
                } else if model.results.isEmpty && !model.searching {
                    emptyState("No matches found", detail: model.unreadable ? "Some folders couldn’t be read." : "Try a different file or folder name.", symbol: "magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(model.results) { item in
                                Button {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                    NSWorkspace.shared.open(item.url)
                                } label: {
                                    HStack(spacing: 14) {
                                        SearchThumbnail(item: item)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(item.url.lastPathComponent).font(.callout.weight(.semibold)).lineLimit(1)
                                            Text(item.relativePath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                        }
                                        Spacer(minLength: 0)
                                        Image(systemName: "arrow.up.right").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    }.padding(10).contentShape(Rectangle())
                                }.buttonStyle(SearchRowStyle())
                            }
                        }.padding(.vertical, 2)
                    }
                    if model.unreadable { Text("Some folders couldn’t be read.").font(.caption).foregroundStyle(.secondary) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.padding(24).frame(minWidth: 460, minHeight: 480)
            .background(SearchGlassBackground())
    }
    func emptyState(_ title: String, detail: String, symbol: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(.secondary.opacity(0.6))
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SearchRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(configuration.isPressed ? 0.18 : 0.07), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.99 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

struct SearchThumbnail: View {
    let item: FolderResult
    @State private var thumbnail: NSImage?
    @State private var request: QLThumbnailGenerator.Request?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(0.06))
            if let image = thumbnail {
                Image(nsImage: image).resizable().scaledToFill().frame(width: 58, height: 58).clipped()
            } else if item.isDirectory {
                Image(systemName: "folder.fill").font(.system(size: 27)).foregroundStyle(Color.accentColor)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().scaledToFit().frame(width: 38, height: 38)
            }
        }.frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(0.08), lineWidth: 1))
            .onAppear { load() }
            .onDisappear { if let request = request { QLThumbnailGenerator.shared.cancel(request) }; request = nil }
    }
    func load() {
        guard !item.isDirectory, thumbnail == nil else { return }
        let next = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 116, height: 116), scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        request = next
        QLThumbnailGenerator.shared.generateBestRepresentation(for: next) { representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async {
                if request === next { withAnimation(.easeOut(duration: 0.2)) { thumbnail = image } }
            }
        }
    }
}

struct SearchGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
