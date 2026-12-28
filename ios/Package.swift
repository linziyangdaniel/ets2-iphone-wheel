// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WheelLogic",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "WheelLogic", targets: ["WheelLogic"])],
    targets: [
        .target(name: "WheelLogic"),
        .testTarget(name: "WheelLogicTests", dependencies: ["WheelLogic"])
    ]
)
