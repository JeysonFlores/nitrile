// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TexCompletion",
    platforms: [.macOS(.v13)],
    products: [.library(name: "TexCompletion", type: .static, targets: ["TexCompletion"])],
    dependencies: [
        .package(url: "https://github.com/ChimeHQ/LanguageClient", exact: "0.8.2"),
        .package(url: "https://github.com/ChimeHQ/LanguageServerProtocol", exact: "0.13.4"),
        .package(url: "https://github.com/ChimeHQ/JSONRPC", exact: "0.9.2"),
        .package(url: "https://github.com/ChimeHQ/ProcessEnv", exact: "1.0.1")
    ],
    targets: [
        .target(name: "TexCompletion", dependencies: [
            "LanguageClient", "LanguageServerProtocol", "JSONRPC", "ProcessEnv"
        ]),
        .testTarget(name: "TexCompletionTests", dependencies: ["TexCompletion"])
    ]
)
