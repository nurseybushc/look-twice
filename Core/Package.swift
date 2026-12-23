// swift-tools-version: 6.2
import PackageDescription

// The macOS platform exists so the logic can be tested on a Mac against the fake library. Every
// target that touches Photos compiles to nothing there, so no host test can reach a real library.
let package = Package(
    name: "Core",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "LookTwiceCore", targets: ["LookTwiceCore"]),
        .library(name: "LookTwiceFake", targets: ["LookTwiceFake"]),
        .library(name: "LookTwiceStore", targets: ["LookTwiceStore"]),
        .library(name: "LookTwicePhotos", targets: ["LookTwicePhotos"]),
        .library(name: "PhotosDeleteAdapter", targets: ["PhotosDeleteAdapter"]),
    ],
    traits: [
        .trait(
            name: "RuleSwitches",
            description: "Lets a test switch off one contract rule at a time. Only the Tests package enables it."
        ),
    ],
    targets: [
        // Both contracts and everything they need. Nothing here imports Photos, Vision or AVFoundation.
        .target(name: "LookTwiceCore"),
        // The fake Photos library behind the sample tour and every test.
        .target(name: "LookTwiceFake", dependencies: ["LookTwiceCore"]),
        // The SwiftData store.
        .target(name: "LookTwiceStore", dependencies: ["LookTwiceCore"]),
        // PhotoKit reads, Vision, AVFoundation, and the copy maker's save request.
        .target(name: "LookTwicePhotos", dependencies: ["LookTwiceCore"]),
        // The only delete request. The app links it only while the real-delete gate is open.
        .target(name: "PhotosDeleteAdapter", dependencies: ["LookTwiceCore"]),
    ],
    swiftLanguageModes: [.v6]
)
