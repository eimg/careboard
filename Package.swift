// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CareBoardCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    targets: [
        .target(name: "CareBoardCore", path: "Core", resources: [.process("Resources"), .copy("Boards")]),
        .testTarget(name: "CareBoardCoreTests", dependencies: ["CareBoardCore"], path: "Tests")
    ]
)
