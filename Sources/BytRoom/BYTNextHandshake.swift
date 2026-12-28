import Foundation
import Network
import CryptoKit

/// Ephemeral exchange, followed by recipient approval. This does not verify device identity.
final class BYTNextHandshake {
    private static let magic = Data("BYTNEXT2".utf8)
    private let connection: NWConnection
    private let initiator: Bool
    private let key = Curve25519.KeyAgreement.PrivateKey()
    private let queue = DispatchQueue(label: "com.bytroom.bytnext.handshake")
    private var finished = false
    var onRequest: ((@escaping (Bool) -> Void) -> Void)?
    var onReady: ((NWConnection, Data) -> Void)?
    var onError: (() -> Void)?
    init(connection: NWConnection, initiator: Bool) { self.connection = connection; self.initiator = initiator }
    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if self.initiator { self.sendPublic() }
                self.receivePublic()
            case .failed, .cancelled: self.fail()
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 60) { [weak self] in self?.fail() }
    }
    private func sendPublic() {
        var data = Self.magic; data.append(key.publicKey.rawRepresentation)
        connection.send(content: data, completion: .contentProcessed { [weak self] error in if error != nil { self?.fail() } })
    }
    private func receivePublic() {
        connection.receive(minimumIncompleteLength: 40, maximumLength: 40) { [weak self] data, _, complete, error in
            guard let self, !self.finished else { return }
            guard error == nil, !complete, let data, data.count == 40, data.prefix(8) == Self.magic else { self.fail(); return }
            let peer = Data(data.suffix(32))
            if self.initiator { self.establish(peer) }
            else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let request = self.onRequest else { self?.fail(); return }
                    request { accepted in self.queue.async {
                        guard !self.finished else { return }
                        if accepted { self.sendPublic(); self.establish(peer) } else { self.fail() }
                    } }
                }
            }
        }
    }
    private func establish(_ peer: Data) {
        do {
            let publicKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer)
            let shared = try key.sharedSecretFromKeyAgreement(with: publicKey)
            var info = Data("BYTNEXT/2".utf8)
            info.append(initiator ? key.publicKey.rawRepresentation : peer)
            info.append(initiator ? peer : key.publicKey.rawRepresentation)
            let derived = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: info, outputByteCount: 32)
            let secret = derived.withUnsafeBytes { Data($0) }
            finished = true
            DispatchQueue.main.async { [connection] in self.onReady?(connection, secret) }
        } catch { fail() }
    }
    func fail() {
        guard !finished else { return }; finished = true; connection.cancel()
        DispatchQueue.main.async { self.onError?() }
    }
    func cancel() { queue.async { self.fail() } }
}
