// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SevenZipCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "SevenZipCore", targets: ["SevenZipCore"]),
    ],
    targets: [
        .target(
            name: "SevenZipCore",
            path: "Sources/SevenZipCore"
        ),
        .testTarget(
            name: "SevenZipCoreTests",
            dependencies: ["SevenZipCore"],
            path: "Tests/SevenZipCoreTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)
