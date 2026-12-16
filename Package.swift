// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgentBell",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "AgentBell", linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "AgentBellTests", dependencies: ["AgentBell"])
    ]
)
