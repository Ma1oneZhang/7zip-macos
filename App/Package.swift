// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SevenZipMacApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "SevenZipMac", targets: ["SevenZipMac"]),
    ],
    dependencies: [
        .package(path: ".."),
    ],
    targets: [
        .executableTarget(
            name: "SevenZipMac",
            dependencies: [
                .product(name: "SevenZipCore", package: "7zip-macos"),
            ],
            path: "Sources/SevenZipMac"
        ),
    ],
    swiftLanguageModes: [.v5]
)
