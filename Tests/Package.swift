// swift-tools-version: 6.2
import PackageDescription

// The tests are a package of their own because they need Core built with its rule switches, which the
// app never enables.
let package = Package(
    name: "Tests",
    platforms: [.iOS(.v18), .macOS(.v15)],
    dependencies: [.package(path: "../Core", traits: ["RuleSwitches"])],
    targets: [
        .target(
            name: "Bench",
            dependencies: [
                .product(name: "LookTwiceCore", package: "Core"),
                .product(name: "LookTwiceFake", package: "Core"),
            ],
            path: "Bench"),
        .testTarget(name: "ContractTests", dependencies: ["Bench"], path: "ContractTests"),
    ],
    swiftLanguageModes: [.v6]
)
