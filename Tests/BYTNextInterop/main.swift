import Foundation
import Network
import Darwin
let params = NWParameters.tcp
params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
let listener = try NWListener(using: params)
let initiator = CommandLine.arguments.contains("--initiator")
var sessions = [NextSession]()
var handshakes = [BYTNextHandshake]()
listener.stateUpdateHandler = { state in
    if case .ready = state, let port = listener.port { print("PORT \(port.rawValue)"); fflush(stdout) }
    if case .failed(let error) = state { print("ERROR \(error)"); fflush(stdout); exit(1) }
}
listener.newConnectionHandler = { connection in
    let handshake = BYTNextHandshake(connection: connection, initiator: initiator)
    handshakes.append(handshake)
    handshake.onRequest = { reply in reply(true) }
    handshake.onReady = { connection, key in
        do {
            let session = try NextSession(connection, key: key, initiator: initiator, alreadyStarted: true); sessions.append(session)
            session.onReady = { session.send(["type":"clip-pref", "enabled":"true"]); session.send(["type":"clipboard", "text":"clipboard-from-mac"]); session.send(["type":"clipboard-image", "data":Data([4, 5, 6]).base64EncodedString()]); session.send(["type":"file", "name":"mac.txt", "data":Data("from-mac".utf8).base64EncodedString()]) }
            session.onClipboardImage = { data in if data == Data([1, 2, 3]) { print("SWIFT_IMAGE_RECEIVED"); fflush(stdout) } }
            session.onClipboard = { value in if value == "clipboard-from-android" { print("SWIFT_CLIP_RECEIVED"); fflush(stdout) }; return true }
            session.onFile = { name, data in
                if name == "android.txt" && String(data: data, encoding: .utf8) == "from-android" { print("SWIFT_RECEIVED"); fflush(stdout) }
            }
        } catch { print("ERROR \(error)"); fflush(stdout) }
    }
    handshake.onError = { print("HANDSHAKE_FAILED"); fflush(stdout) }
    handshake.start()
}
listener.start(queue: .main)
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { exit(0) }
dispatchMain()
