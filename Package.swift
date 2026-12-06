// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RadialSwitcher",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "RadialSwitcher", targets: ["RadialSwitcher"])],
    targets: [
        .executableTarget(name: "RadialSwitcher", path: "RadialSwitcher")
    ]
)
