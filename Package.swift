// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Floater",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Floater", targets: ["Floater"])],
    targets: [
        .executableTarget(name: "Floater", path: "Floater", exclude: ["Info.plist"])
    ]
)
