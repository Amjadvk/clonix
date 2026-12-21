// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Clonix",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        // In-app updates. Nothing to do with Apple's App Store; Sparkle reads
        // an appcast we host ourselves.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "Clonix",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle")
            ],
            path: "Sources/Clonix",
            linkerSettings: [
                // SwiftPM does not know this binary will live inside a .app, so
                // it needs to be told where to find embedded frameworks at run
                // time. Without this the app launches to an immediate dyld
                // crash looking for Sparkle.framework.
                .unsafeFlags(["-Xlinker", "-rpath",
                              "-Xlinker", "@executable_path/../Frameworks"])
            ]
        )
    ]
)
