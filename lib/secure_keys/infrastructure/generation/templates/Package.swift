// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "SecureKeys",
    platforms: [.iOS(.v13), .macOS(.v10_15)],
    products: [.library(name: "SecureKeys", targets: ["SecureKeys"])],
    targets: [.target(name: "SecureKeys")]
)
