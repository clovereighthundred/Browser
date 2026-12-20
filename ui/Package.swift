// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "Browser",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Browser", targets: ["BrowserApp"])],
    targets: [
        .executableTarget(name: "BrowserApp", dependencies: ["BrowserCore", "BrowserUI"]),
        .target(name: "BrowserUI", dependencies: ["BrowserCore"]),
        .target(name: "BrowserCore"),
    ]
)
