// swift-tools-version:5.9
import PackageDescription

// This package exists to run the tests. build.sh builds the app and its extension.
let package = Package(
    name: "MIDIPreview",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "MIDICore"),
        .testTarget(name: "MIDICoreTests", dependencies: ["MIDICore"]),
    ]
)
