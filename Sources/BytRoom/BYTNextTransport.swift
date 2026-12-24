import Foundation
import Network

enum BYTNextTransportError: Error {
    case invalidFrame, repeatedNonce, closed
}

/// Experimental authenticated frame transport. Pairing and authorization are separate.
final class BYTNextTransport {
    private let connection: NWConnection
    private let secret: Data
    private let queue = DispatchQueue(label: "com.bytroom.bytnext.transport")
    private var buffer = Data()
    private var seenNonces = Set<Data>()
    private var closed = false
    private let maxFrame = BYTNextCrypto.maxPayloadBytes + 28
    var onMessage: ((Data) -> Void)?
    var onError: ((Error) -> Void)?
    var onClose: (() -> Void)?

    init(connection: NWConnection, secret: Data) throws {
        guard secret.count == 32 else { throw BYTNextCryptoError.invalidKey }
        self.connection = connection
        self.secret = secret
    }

    func start(alreadyStarted: Bool = false) {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready: self.receive()
            case .failed(let error): self.fail(error)
            case .cancelled: self.close()
            default: break
            }
        }
        if alreadyStarted { receive() } else { connection.start(queue: queue) }
    }

    func send(_ payload: Data, completion: @escaping (Error?) -> Void) {
        queue.async {
            guard !self.closed else { completion(BYTNextTransportError.closed); return }
            do {
                let encrypted = try BYTNextCrypto.seal(payload, secret: self.secret)
                var length = UInt32(encrypted.count).bigEndian
                var frame = withUnsafeBytes(of: &length) { Data($0) }
                frame.append(encrypted)
                self.connection.send(content: frame, completion: .contentProcessed { error in completion(error) })
            } catch { completion(error) }
        }
    }

    private func receive() {
        guard !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let error { self.fail(error); return }
            if let data { self.buffer.append(data) }
            do {
                while self.buffer.count >= 4 {
                    let size = self.buffer.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
                    guard size >= 28, size <= self.maxFrame else { throw BYTNextTransportError.invalidFrame }
                    let frameSize = Int(size) + 4
                    guard self.buffer.count >= frameSize else { break }
                    let frame = Data(self.buffer.dropFirst(4).prefix(Int(size)))
                    self.buffer.removeFirst(frameSize)
                    let nonce = Data(frame.prefix(12))
                    guard self.seenNonces.count < 4096, self.seenNonces.insert(nonce).inserted else { throw BYTNextTransportError.repeatedNonce }
                    let plaintext = try BYTNextCrypto.open(frame, secret: self.secret)
                    self.onMessage?(plaintext)
                }
                if complete {
                    if !self.buffer.isEmpty { throw BYTNextTransportError.invalidFrame }
                    self.close()
                } else { self.receive() }
            } catch { self.fail(error) }
        }
    }

    private func fail(_ error: Error) {
        guard !closed else { return }
        onError?(error)
        close()
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }
}
