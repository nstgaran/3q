// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "TQCore", platforms: [.iOS(.v15), .macOS(.v12)], products: [.library(name: "TQCore", targets: ["TQCore"])], targets: [.target(name: "TQCore", path: "Sources/Core"), .testTarget(name: "TQCoreTests", dependencies: ["TQCore"], path: "Tests", resources: [.copy("Fixtures")])])
