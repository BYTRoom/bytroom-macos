import SwiftUI
import AppKit
import Network

private let fileLimit = 6 * 1024 * 1024

/// A connection proves knowledge of the shared secret against a fresh challenge in each direction.
final class NextSession {
    let transport: BYTNextTransport
    let initiator: Bool
    let challenge = UUID().uuidString + UUID().uuidString
    var ready = false
    var onReady: (() -> Void)?
    var onFile: ((String, Data) -> Void)?
    var onStatus: ((String) -> Void)?
    var onClose: (() -> Void)?
    var onClipboard: ((String) -> Bool)?
    var onClipboardImage: ((Data) -> Void)?
    var onClipboardPreference: ((Bool) -> Void)?
    init(_ connection: NWConnection, key: Data, initiator: Bool, alreadyStarted: Bool = false) throws {
        transport = try BYTNextTransport(connection: connection, secret: key)
        self.initiator = initiator
        transport.onMessage = { [weak self] data in self?.receive(data) }
        transport.onError = { [weak self] _ in DispatchQueue.main.async { self?.onStatus?("Connection failed.") } }
        transport.onClose = { [weak self] in DispatchQueue.main.async { self?.onClose?() } }
        transport.start(alreadyStarted: alreadyStarted)
        if initiator { send(["type": "hello", "challenge": challenge]) }
    }
    func send(_ body: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        transport.send(data) { [weak self] error in if error != nil { DispatchQueue.main.async { self?.onStatus?("Could not send data.") } } }
    }
    func receive(_ data: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: String], let type = obj["type"] else { transport.close(); return }
        switch type {
        case "hello" where !initiator && !ready:
            guard let peer = obj["challenge"], peer.count == 72 else { transport.close(); return }
            send(["type": "challenge", "echo": peer, "challenge": challenge])
        case "challenge" where initiator && !ready:
            guard obj["echo"] == challenge, let peer = obj["challenge"], peer.count == 72 else { transport.close(); return }
            send(["type": "confirm", "echo": peer]); ready = true
            DispatchQueue.main.async { self.onReady?() }
        case "confirm" where !initiator && !ready:
            guard obj["echo"] == challenge else { transport.close(); return }
            ready = true; DispatchQueue.main.async { self.onReady?() }
        case "file" where ready:
            guard let name = obj["name"], let text = obj["data"], text.utf8.count <= 8 * 1024 * 1024 + 16, let file = Data(base64Encoded: text), file.count <= fileLimit else { transport.close(); return }
            DispatchQueue.main.async { self.onFile?(URL(fileURLWithPath: name).lastPathComponent, file) }
        case "clip-pref" where ready:
            guard let value = obj["enabled"], value == "true" || value == "false" else { transport.close(); return }
            DispatchQueue.main.async { self.onClipboardPreference?(value == "true") }
        case "clipboard" where ready:
            guard let text = obj["text"], text.utf8.count <= 262144 else { transport.close(); return }
            let requestID = obj["id"]
            guard requestID == nil || (requestID!.utf8.count > 0 && requestID!.utf8.count <= 64) else { transport.close(); return }
            DispatchQueue.main.async {
                let copied = self.onClipboard?(text) ?? false
                if let requestID { self.send(["type":"clipboard-result", "id":requestID, "copied":copied ? "true" : "false"]) }
            }
        case "clipboard-image" where ready:
            guard let value = obj["data"], value.utf8.count <= 8 * 1024 * 1024 + 16, let image = Data(base64Encoded: value), image.count <= 6 * 1024 * 1024 else { transport.close(); return }
            DispatchQueue.main.async { self.onClipboardImage?(image) }
        case "result" where ready:
            DispatchQueue.main.async { self.onStatus?(obj["message"] ?? "Transfer finished") }
        default: transport.close()
        }
    }
}

final class BYTNextModel: ObservableObject {
    static let shared = BYTNextModel()
    @Published var clipboardSync = UserDefaults.standard.bool(forKey: "deviceClipboardSync") {
        didSet {
            UserDefaults.standard.set(clipboardSync, forKey: "deviceClipboardSync")
            active?.send(["type":"clip-pref", "enabled":clipboardSync ? "true" : "false"])
        }
    }
    @Published var peerClipboardSync = false
    @Published var connectionsEnabled = UserDefaults.standard.object(forKey: "deviceConnectionsEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(connectionsEnabled, forKey: "deviceConnectionsEnabled")
            updateDiscovery()
        }
    }
    @Published var fileSharing = UserDefaults.standard.object(forKey: "deviceFileSharing") as? Bool ?? true {
        didSet { UserDefaults.standard.set(fileSharing, forKey: "deviceFileSharing") }
    }
    private var clipboardChange = NSPasteboard.general.changeCount
    private var clipboardTimer: Timer?
    @Published var peers: [NWEndpoint] = []
    @Published var status = "Open Settings on your Android device."
    @Published var requesting = false
    @Published var paired = false
    @Published var connectedDeviceName = "Nearby device"
    @Published var transferring = false
    @Published var transferLabel = "Ready to share"
    private let discovery = BYTNextDiscovery()
    private var sessions: [NextSession] = []
    private var handshakes: [BYTNextHandshake] = []
    private var active: NextSession?
    init() {
        discovery.onPeers = { [weak self] peers in DispatchQueue.main.async { guard let self, self.connectionsEnabled else { return }; self.peers = peers } }
        discovery.onError = { [weak self] error in DispatchQueue.main.async { guard let self, self.connectionsEnabled else { return }; self.status = "Discovery: \(error.localizedDescription)" } }
        discovery.onConnection = { [weak self] connection in DispatchQueue.main.async { self?.negotiate(connection, initiator: false) } }
        updateDiscovery()
        clipboardTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in self?.pollClipboard() }
    }
    private func updateDiscovery() {
        if connectionsEnabled {
            status = "Looking for nearby devices…"
            do { try discovery.start() } catch { status = "Could not start discovery: \(error.localizedDescription)" }
        } else {
            discovery.stop(); peers = []
            handshakes.forEach { $0.cancel() }; handshakes.removeAll()
            let previousSessions = sessions; sessions.removeAll(); active = nil
            paired = false; peerClipboardSync = false; transferring = false
            previousSessions.forEach { $0.transport.close() }
            status = "Device connections are off."
        }
    }
    func disconnect() {
        active?.transport.close()
    }
    private func pollClipboard() {
        let board = NSPasteboard.general
        guard board.changeCount != clipboardChange else { return }
        clipboardChange = board.changeCount
        guard clipboardSync, peerClipboardSync, let session = active, session.ready else { return }
        if let image = NSImage(pasteboard: board), let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]), png.count <= 6 * 1024 * 1024 {
            session.send(["type":"clipboard-image", "data":png.base64EncodedString()])
        } else if let text = board.string(forType: .string), !text.isEmpty, text.utf8.count <= 262144 {
            session.send(["type":"clipboard", "text":text])
        }
    }
    func peerName(_ peer: NWEndpoint) -> String {
        if case .service(let name, _, _, _) = peer { return name }
        return String(describing: peer)
    }
    func connect(_ peer: NWEndpoint) {
        guard connectionsEnabled, !paired, !requesting else { return }
        connectedDeviceName = peerName(peer)
        negotiate(NWConnection(to: peer, using: .tcp), initiator: true)
    }
    private func negotiate(_ connection: NWConnection, initiator: Bool) {
        guard connectionsEnabled, !paired, sessions.count + handshakes.count < 1, !requesting else { connection.cancel(); return }
        if !initiator { connectedDeviceName = "Nearby device" }
        let handshake = BYTNextHandshake(connection: connection, initiator: initiator)
        handshakes.append(handshake); status = initiator ? "Waiting for the other device to accept…" : "Incoming connection request…"
        handshake.onRequest = { [weak self] reply in
            guard let self, !self.requesting else { reply(false); return }
            self.requesting = true
            let alert = NSAlert(); alert.messageText = "Connect to a nearby device?"
            alert.informativeText = "Only accept a request you expect. Device identity cannot be verified on the network."
            alert.addButton(withTitle: "Accept"); alert.addButton(withTitle: "Decline")
            let accepted = alert.runModal() == .alertFirstButtonReturn
            self.requesting = false; reply(accepted)
        }
        handshake.onReady = { [weak self, weak handshake] connection, key in
            guard let self, let handshake, self.connectionsEnabled else { connection.cancel(); return }
            self.handshakes.removeAll { $0 === handshake }
            self.attach(connection, key: key, initiator: initiator)
        }
        handshake.onError = { [weak self, weak handshake] in
            guard let self, let handshake else { return }
            self.handshakes.removeAll { $0 === handshake }; if self.connectionsEnabled { self.status = "Connection declined or timed out." }
        }
        handshake.start()
    }
    private func attach(_ connection: NWConnection, key: Data, initiator: Bool) {
        do {
            let session = try NextSession(connection, key: key, initiator: initiator, alreadyStarted: true)
            sessions.append(session); status = "Connecting…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak session] in
                if let session, !session.ready { session.transport.close() }
            }
            session.onReady = { [weak self, weak session] in guard let self, let session, self.connectionsEnabled else { session?.transport.close(); return }; self.active = session; self.paired = true; self.peerClipboardSync = false; self.status = "Connected and ready to share."; session.send(["type":"clip-pref", "enabled":self.clipboardSync ? "true" : "false"]) }
            session.onClipboardPreference = { [weak self] enabled in self?.peerClipboardSync = enabled }
            session.onClipboard = { [weak self] text in
                guard let self, self.clipboardSync, self.peerClipboardSync else { return false }
                let board = NSPasteboard.general; board.clearContents()
                let copied = board.setString(text, forType: .string)
                self.clipboardChange = board.changeCount
                return copied
            }
            session.onClipboardImage = { [weak self] data in
                guard let self, self.clipboardSync, self.peerClipboardSync, let image = NSImage(data: data) else { return }
                let board = NSPasteboard.general; board.clearContents(); board.writeObjects([image]); self.clipboardChange = board.changeCount
            }
            session.onStatus = { [weak self] message in
                self?.status = message; self?.transferring = false; self?.transferLabel = message
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            session.onClose = { [weak self, weak session] in
                guard let self, let session else { return }
                self.sessions.removeAll { $0 === session }
                if self.active === session { self.active = nil; self.paired = false; self.peerClipboardSync = false; self.transferring = false; self.status = "Device disconnected. Connect again in Settings."; self.transferLabel = "Connection closed" }
                else if self.active == nil && self.connectionsEnabled { self.status = "Connection ended. Try connecting again." }
            }
            session.onFile = { [weak self, weak session] name, data in
                guard let self, let session else { return }
                guard self.fileSharing else { session.send(["type":"result", "message":"File sharing is disabled on the receiver."]); return }
                guard !self.transferring else { session.send(["type":"result", "message":"Receiver is busy."]); return }
                self.transferring = true; self.transferLabel = "Incoming file: \(name)"
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.message = "Save the file received with BYTNext?"
                if panel.runModal() == .OK, let url = panel.url {
                    do { try data.write(to: url, options: .atomic); self.status = "Saved \(name)."; session.send(["type":"result", "message":"File saved by receiver."]) }
                    catch { self.status = "Could not save file."; session.send(["type":"result", "message":"Receiver could not save the file."]) }
                } else { self.status = "File not saved."; session.send(["type":"result", "message":"Receiver declined the file."]) }
                self.transferring = false; self.transferLabel = self.status
            }
        } catch { status = "Could not start the connection."; connection.cancel() }
    }
    func sendFile() {
        guard fileSharing else { status = "Enable file sharing in Settings."; return }
        guard let session = active, session.ready, !transferring else { status = "Connect a device in Settings first."; return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard let size = attributes[.size] as? NSNumber, size.intValue <= fileLimit else { status = "Files must be 6 MB or smaller."; return }
            let data = try Data(contentsOf: url); guard data.count <= fileLimit else { status = "Files must be 6 MB or smaller."; return }
            transferring = true; transferLabel = "Sharing \(url.lastPathComponent)"
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            session.send(["type":"file", "name":url.lastPathComponent, "data":data.base64EncodedString()]); status = "Waiting for the recipient to save the file…"
        } catch { status = "Could not read the selected file." }
    }
    deinit { discovery.stop(); handshakes.forEach { $0.cancel() }; sessions.forEach { $0.transport.close() } }
}

struct BYTDeviceSettingsView: View {
    @ObservedObject private var model = BYTNextModel.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "laptopcomputer.and.iphone").font(.title3).foregroundStyle(.mint)
                    .frame(width: 38, height: 38).background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Device connection").font(.headline)
                    Text("Find and connect nearby devices").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Device connections", isOn: $model.connectionsEnabled).labelsHidden()
                    .onChange(of: model.connectionsEnabled) { _ in NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
            HStack(spacing: 9) {
                Circle().fill(model.paired ? Color.mint : Color.secondary.opacity(0.55)).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.paired ? model.connectedDeviceName : (model.connectionsEnabled ? "Not connected" : "Connections off")).font(.callout.weight(.semibold))
                    Text(model.status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if model.paired {
                    Button("Disconnect") { model.disconnect(); NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                        .controlSize(.small)
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            if model.connectionsEnabled && !model.paired {
                Text("NEARBY DEVICES").font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
                if model.peers.isEmpty {
                    Text("Open BytRoom on your other device and connect to the same network.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(model.peers, id: \.self) { peer in
                    Button { model.connect(peer); NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) } label: {
                        HStack { Image(systemName: "smartphone").foregroundStyle(.mint); Text(model.peerName(peer)); Spacer(); Text("Connect").font(.caption.weight(.semibold)) }.padding(10).contentShape(Rectangle())
                    }.buttonStyle(.plain).background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10)).disabled(model.requesting)
                }
            }
            Divider().opacity(0.5)
            Text("SHARED FEATURES").font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
            Toggle(isOn: $model.clipboardSync) {
                VStack(alignment: .leading, spacing: 3) { Text("Clipboard sync").font(.callout.weight(.semibold)); Text("Share copied text and images").font(.caption).foregroundStyle(.secondary) }
            }
            Toggle(isOn: $model.fileSharing) {
                VStack(alignment: .leading, spacing: 3) { Text("File sharing").font(.callout.weight(.semibold)); Text("Send and receive with BYTNext").font(.caption).foregroundStyle(.secondary) }
            }
            Text("Clipboard sync must be enabled on both devices. On Android, use Share to BytRoom from other apps. Device identity is not verified; only connect on a trusted network.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BYTNextView: View {
    @ObservedObject var model = BYTNextModel.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.left.arrow.right.circle.fill")
                        .font(.system(size: 34)).foregroundStyle(.mint)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("BYTNext").font(.system(size: 28, weight: .bold))
                        Text("Your devices, a little closer.").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Text("Send files to a device connected in BytRoom Settings.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(.mint.opacity(model.transferring && pulse && !reduceMotion ? 0.24 : 0.10))
                            .scaleEffect(model.transferring && pulse && !reduceMotion ? 1.12 : 1)
                        Image(systemName: model.transferring ? "arrow.left.arrow.right" : (model.paired ? "checkmark" : "antenna.radiowaves.left.and.right"))
                            .foregroundStyle(.mint).font(.system(size: 20, weight: .semibold))
                    }.frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.transferring ? model.transferLabel : (model.paired ? "Connected" : "Ready when you are")).font(.headline).lineLimit(1)
                        Text(model.status).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if model.transferring { ProgressView().controlSize(.small) }
                }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(.white.opacity(0.13)))
                if !model.fileSharing { Text("File sharing is disabled in Settings.").font(.caption).foregroundStyle(.secondary) }
                Button { model.sendFile() } label: { Label("Choose a file", systemImage: "doc.badge.plus").frame(maxWidth: .infinity).padding(5) }
                    .buttonStyle(.borderedProminent).disabled(!model.fileSharing || !model.paired || model.transferring)
                Text("Up to 6 MB. The recipient chooses where to save each file.").font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
        .frame(minWidth: 500, minHeight: 480)
        .background(SearchGlassBackground())
        .onAppear { if !reduceMotion { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true } } }
    }
}
