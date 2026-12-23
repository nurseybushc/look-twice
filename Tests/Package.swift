// swift-tools-version: 6.2
import PackageDescription

// The tests are a package of their own because they need Core built with its rule switches, which the
// app never enables.
let core: [Target.Dependency] = [
    .product(name: "LookTwiceCore", package: "Core"),
    .product(name: "LookTwiceFake", package: "Core"),
]

let package = Package(
    name: "Tests",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.executable(name: "driver", targets: ["driver"])],
    dependencies: [.package(path: "../Core", traits: ["RuleSwitches"])],
    targets: [
        // A delete queue, a copy maker or a whole engine on fakes that outlive it.
        .target(name: "Bench", dependencies: core, path: "Bench"),
        // Each module by itself.
        .testTarget(name: "CoreTests", dependencies: ["Bench"], path: "CoreTests"),
        .testTarget(
            name: "StoreTests", dependencies: ["Bench", .product(name: "LookTwiceStore", package: "Core")],
            path: "StoreTests"),
        // Both contracts: the fixed cases, every row of their tables, and every rule switched off.
        .testTarget(name: "ContractTests", dependencies: ["Bench"], path: "ContractTests"),
        // The test driver: events in, trace out. The reference checker runs the executable.
        .target(name: "DriverKit", dependencies: ["Bench"], path: "Driver/DriverKit"),
        .executableTarget(name: "driver", dependencies: ["DriverKit"], path: "Driver/driver"),
        // Both contracts on random and exhaustive orderings, judged from the outside.
        .testTarget(name: "PropertyTests", dependencies: ["Bench", "DriverKit"], path: "PropertyTests"),
        // What the labeled photo sets say about grouping and ranking. `Evaluation/README.md` is the way in.
        .executableTarget(name: "evaluate", dependencies: core, path: "Evaluation/evaluate"),
        .testTarget(name: "EvaluationTests", dependencies: ["Bench", "evaluate"], path: "Evaluation/EvaluationTests"),
    ],
    swiftLanguageModes: [.v6]
)
