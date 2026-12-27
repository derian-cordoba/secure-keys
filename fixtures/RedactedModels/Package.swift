// swift-tools-version: 6.0
import PackageDescription

// Uses the macro package from this repository. In your app, add it the same way
// (File → Add Package Dependencies → Add Local…), or point at your copy of it.
let package = Package(
    name: "RedactedModels",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../../swift/SecureKeysMacros"),
    ],
    targets: [
        .executableTarget(
            name: "RedactedModels",
            dependencies: [.product(name: "SecureKeysMacros", package: "SecureKeysMacros")],
            // A warning in the code @Redacted generates is an error here, as in apps that build
            // with warnings as errors. It applies to this target only, not to swift-syntax.
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
    ]
)
