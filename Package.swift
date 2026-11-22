// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SoothWhisper",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SoothWhisper", targets: ["SoothWhisper"]),
        .library(name: "ScribeCore", targets: ["ScribeCore"]),
    ],
    dependencies: [
        // WhisperKit (Core ML Whisper) + SpeakerKit (pyannote Core ML diarization), both from Argmax.
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", exact: "1.1.1"),
    ],
    targets: [
        .target(
            name: "ScribeCore",
            dependencies: [
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
                .product(name: "SpeakerKit", package: "argmax-oss-swift"),
            ]
        ),
        .executableTarget(name: "SoothWhisper", dependencies: ["ScribeCore"]),
        .testTarget(name: "ScribeCoreTests", dependencies: ["ScribeCore"]),
    ]
)
