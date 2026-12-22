// swift-tools-version: 6.2
import PackageDescription

// Only Sparkle's own finished build, checked against the fingerprint in its Package.swift. Asking for its
// repository instead would download the whole history of it. To update, change the version and the checksum.
let package = Package(
    name: "Sparkle",
    platforms: [.macOS("26.0")],
    products: [.library(name: "Sparkle", targets: ["Sparkle"])],
    targets: [
        .binaryTarget(name: "Sparkle",
                      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-for-Swift-Package-Manager.zip",
                      checksum: "f5328479d1cc4474e22ee872b4bba05f1db736490aedf9edfa50cf07f98a6c15"),
    ]
)
