// swift-tools-version: 6.2
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

/// One executable target for each program on the documentation website.
let programs = ["QuickStart", "ExactAmount", "OrderEvent", "StrictMembers", "DefaultSettings", "CheapItems", "DescribedOrder"]

let package = Package(
    name: "JSONMacrosGallery",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: programs.map { name in
        .executableTarget(name: name, dependencies: [
            .product(name: "JSONMacros", package: "Swift-JSON-Macros"),
            .product(name: "JSONPathMacros", package: "Swift-JSON-Macros"),
            .product(name: "JSONSchemaMacros", package: "Swift-JSON-Macros"),
        ])
    },
    swiftLanguageModes: [.v6]
)
