// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "BytRoom", platforms: [.macOS(.v13)], products: [.executable(name: "BytRoom", targets: ["BytRoom"])], targets: [
    .executableTarget(name: "BytRoom", resources: [.copy("Resources")]),
    .testTarget(name: "BytRoomTests", dependencies: ["BytRoom"])
])
