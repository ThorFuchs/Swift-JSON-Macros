// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "Swift-JSON-Macros",
    platforms: [.macOS(.v15), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "JSONMacros", targets: ["JSONMacros"]),
        .library(name: "JSONPathMacros", targets: ["JSONPathMacros"]),
    ],
    dependencies: [
        // Development against the unreleased 2.0 line; becomes `from: "2.0.0"` with the release.
        .package(name: "Swift-JSON", path: "../Swift-JSON"),
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "602.0.0"..<"605.0.0"),
    ],
    targets: [
        .macro(
            name: "JSONMacrosPlugin",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftDiagnostics", package: "swift-syntax"),
                // #json parses its literal with Swift-JSON while compiling.
                .product(name: "JSON", package: "Swift-JSON"),
                .product(name: "JSONPath", package: "Swift-JSON"),
            ]
        ),
        .target(name: "JSONMacros", dependencies: ["JSONMacrosPlugin", .product(name: "JSON", package: "Swift-JSON")]),
        .target(name: "JSONPathMacros", dependencies: ["JSONMacrosPlugin", .product(name: "JSONPath", package: "Swift-JSON")]),
        .testTarget(
            name: "JSONMacrosTests",
            dependencies: [
                "JSONMacros", "JSONPathMacros", "JSONMacrosPlugin",
                .product(name: "SwiftSyntaxMacrosGenericTestSupport", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacroExpansion", package: "swift-syntax"),
            ]
        ),
        .testTarget(
            name: "JSONMacrosMainActorTests",
            dependencies: ["JSONMacros"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ],
    swiftLanguageModes: [.v6]
)
