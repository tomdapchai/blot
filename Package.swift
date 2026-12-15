// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Blot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NoteCore"),
        .target(name: "BlotKit", dependencies: ["NoteCore"]),
        .executableTarget(name: "blot", dependencies: ["BlotKit"]),
        .testTarget(name: "NoteCoreTests", dependencies: ["NoteCore"]),
        .testTarget(name: "BlotKitTests", dependencies: ["BlotKit"]),
    ]
)
