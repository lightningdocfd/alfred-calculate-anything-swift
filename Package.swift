// swift-tools-version:6.0
import PackageDescription

// release builds favour a smaller binary
let optimizeForSize: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]

let package = Package(
    name: "CalculateAnything",
    platforms: [.macOS(.v12)],
    products: [.executable(name: "calc", targets: ["calc"])],
    targets: [
        .target(name: "CalcCore", swiftSettings: optimizeForSize),
        .executableTarget(name: "calc", dependencies: ["CalcCore"], swiftSettings: optimizeForSize),
        .testTarget(name: "CalcCoreTests", dependencies: ["CalcCore"], resources: [.copy("Fixtures")]),
    ]
)
