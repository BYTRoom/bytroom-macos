import Foundation
import CryptoKit
import Security

enum BYTNextCryptoError: Error {
    case invalidKey, invalidEnvelope, tooLarge, randomFailure
}

/// Authenticated BYTNext v1 envelope: 12-byte nonce, ciphertext, 16-byte tag.
enum BYTNextCrypto {
    static let maxPayloadBytes = 10 * 1024 * 1024
    private static let associatedData = Data("BYTNEXT/1".utf8)

    static func makeSecret() throws -> Data {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw BYTNextCryptoError.randomFailure }
        return Data(bytes)
    }
    static func encodeSecret(_ secret: Data) throws -> String {
        guard secret.count == 32 else { throw BYTNextCryptoError.invalidKey }
        return secret.map { String(format: "%02x", $0) }.joined()
    }
    static func decodeSecret(_ value: String) throws -> Data {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.utf8.count == 64, text.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { throw BYTNextCryptoError.invalidKey }
        var result = Data(); var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            guard let byte = UInt8(text[index..<next], radix: 16) else { throw BYTNextCryptoError.invalidKey }
            result.append(byte); index = next
        }
        return result
    }
    static func seal(_ payload: Data, secret: Data) throws -> Data {
        guard secret.count == 32 else { throw BYTNextCryptoError.invalidKey }
        guard payload.count <= maxPayloadBytes else { throw BYTNextCryptoError.tooLarge }
        let box = try AES.GCM.seal(payload, using: SymmetricKey(data: secret), authenticating: associatedData)
        guard let combined = box.combined else { throw BYTNextCryptoError.invalidEnvelope }
        return combined
    }
    static func open(_ envelope: Data, secret: Data) throws -> Data {
        guard secret.count == 32 else { throw BYTNextCryptoError.invalidKey }
        guard envelope.count >= 28 && envelope.count <= maxPayloadBytes + 28 else { throw BYTNextCryptoError.invalidEnvelope }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: envelope), using: SymmetricKey(data: secret), authenticating: associatedData)
    }
}
