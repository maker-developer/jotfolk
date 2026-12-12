// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "JotfolkKit",
    defaultLocalization: "en",
    platforms: [
        .iOS("26.0"),
        .macOS("26.0"),
    ],
    products: [
        .library(name: "JotfolkCore", targets: ["JotfolkCore"]),
        .library(name: "JotfolkData", targets: ["JotfolkData"]),
        .library(name: "JotfolkDesign", targets: ["JotfolkDesign"]),
    ],
    targets: [
        // Pure Swift logic with no Apple-framework dependencies: ordering keys, kinds, helpers.
        .target(name: "JotfolkCore"),
        // SwiftData schema, persistence and repositories. Designed for CloudKit sync from day one.
        .target(name: "JotfolkData", dependencies: ["JotfolkCore"]),
        // Design tokens (color, type, spacing) and Glyphfolk icons.
        .target(
            name: "JotfolkDesign",
            dependencies: ["JotfolkCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "JotfolkCoreTests", dependencies: ["JotfolkCore"]),
        .testTarget(name: "JotfolkDataTests", dependencies: ["JotfolkData"]),
    ]
)
