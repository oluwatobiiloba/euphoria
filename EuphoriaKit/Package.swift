// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EuphoriaKit",
    platforms: [.macOS("26.0")],
    products: [.library(name: "EuphoriaKit", targets: ["EuphoriaKit"])],
    targets: [
        // Shared by the app and the wallpaper: where things are in a scene, what is playing, and how it is drawn.
        .target(name: "EuphoriaKit", resources: [.copy("Resources/Players"), .copy("Resources/Fonts")]),
        // For whoever makes scenes for the gallery: see Tools/scene.sh.
        .executableTarget(name: "SceneTool", dependencies: ["EuphoriaKit"]),
        .testTarget(name: "EuphoriaKitTests", dependencies: ["EuphoriaKit"]),
    ]
)
