// swift-tools-version:5.9
// Lets the app's logic be tested with `swift test`, without Xcode or an iPhone.
// The app itself is built from Dosis.xcodeproj, which compiles the same files.
import PackageDescription

let package = Package(
    name: "DosisCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "DosisCore", path: "Dosis/Core"),
        .testTarget(name: "DosisCoreTests", dependencies: ["DosisCore"], path: "Tests"),
    ]
)
