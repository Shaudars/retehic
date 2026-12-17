// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "retehic",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "retehic", targets: ["retehic"])
    ],
    targets: [
        .executableTarget(
            name: "retehic",
            path: "Sources/OSINTCanva"
        )
    ]
)
