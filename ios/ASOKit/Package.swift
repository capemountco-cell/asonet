// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ASOKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ASOKit", targets: ["ASOKit"])
    ],
    targets: [
        .target(name: "ASOKit"),
        .testTarget(name: "ASOKitTests", dependencies: ["ASOKit"], resources: [.copy("Fixtures")])
    ]
)
