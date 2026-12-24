import Foundation
import Network

/// Experimental Bonjour discovery. Discovered endpoints are untrusted until paired.
final class BYTNextDiscovery {
    static let serviceType = "_bytnext._tcp"
    private let queue = DispatchQueue(label: "com.bytroom.bytnext.discovery")
    private let instanceName = "Mac-" + String(UUID().uuidString.prefix(8))
    private var listener: NWListener?
    private var browser: NWBrowser?
    var onPeers: (([NWEndpoint]) -> Void)?
    var onConnection: ((NWConnection) -> Void)?
    var onError: ((Error) -> Void)?

    /// Start a real TCP listener before advertising it; the caller owns accepted connections.
    func start() throws {
        guard listener == nil, browser == nil else { return }
        let newListener = try NWListener(using: .tcp, on: .any)
        let newBrowser = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        newListener.service = NWListener.Service(name: instanceName, type: Self.serviceType)
        newListener.newConnectionHandler = { [weak self] connection in
            guard let handler = self?.onConnection else { connection.cancel(); return }
            handler(connection)
        }
        newListener.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.onError?(error); self?.stop() }
        }
        newBrowser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.onError?(error); self?.stop() }
        }
        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let peers = results.map(\.endpoint).filter { endpoint in
                if case .service(let name, _, _, _) = endpoint { return name != self.instanceName }
                return true
            }
            self.onPeers?(peers)
        }
        listener = newListener; browser = newBrowser
        newListener.start(queue: queue); newBrowser.start(queue: queue)
    }

    func stop() {
        listener?.cancel(); listener = nil
        browser?.cancel(); browser = nil
    }
    deinit { stop() }
}
