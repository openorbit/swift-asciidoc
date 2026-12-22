// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AsciiDoc-Swift",
    platforms: [
        .macOS(.v26),
        .iOS(.v26),
        .tvOS(.v26),
        .watchOS(.v26)
        // Linux and Windows: handled implicitly by SwiftPM (no explicit declaration needed)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
      .library(name: "AsciiDocCore", targets: ["AsciiDocCore"]),
      .library(name: "AsciiDocRender", targets: ["AsciiDocRender"]),
      .library(name: "AsciiDocExtensions", targets: ["AsciiDocExtensions"]),
      .library(name: "AsciiDocTools", targets: ["AsciiDocTools"]),
      .library(name: "AsciiDocAntora", targets: ["AsciiDocAntora"]),
      .library(name: "AsciiDocPagedRendering", targets: ["AsciiDocPagedRendering"]),
      .library(name: "AsciiDocBlockEditor", targets: ["AsciiDocBlockEditor"]),
      .library(name: "AsciiDocExport", targets: ["AsciiDocExport"]),
      .library(name: "AsciiDocNativePDF", targets: ["AsciiDocNativePDF"]),
      .library(name: "AsciiDocBibliography", targets: ["AsciiDocBibliography"]),

      .executable(name: "asciidoc-swift", targets: ["asciidoc-swift"]),
      .executable(name: "asciidoc-block-editor-example", targets: ["AsciiDocBlockEditorExample"])
    ],
    dependencies: [
        .package(url: "https://github.com/lorrden/swift-pdf.git", revision: "64ef00b04f4adb301859c31e5211ad62f4effc09"),
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
        .package(url: "https://github.com/stencilproject/Stencil.git", from: "0.15.0"),
        .package(url: "https://github.com/openorbit/swift-hunspell", branch: "main"),
        .package(url: "https://github.com/openorbit/swift-yaml", branch: "main"),
        .package(url: "https://github.com/apple/swift-docc-plugin", from: "1.0.0"),
        .package(url: "https://github.com/mattt/swift-yyjson.git", from: "0.5.0"),
    ],
    targets: [
        // Core parsing/semantic engine (Foundation + RegexBuilder only)
        .target(
            name: "AsciiDocCore",
            dependencies: [
                .product(name: "YYJSON", package: "swift-yyjson")
            ],
            path: "Sources/AsciiDocCore",
            swiftSettings: [
                // Keep indexes Unicode-safe, discourage unsafe operations
                .enableExperimentalFeature("StrictConcurrency") // harmless on non-concurrency code
            ]
        ),
        .target(
            name: "AsciiDocRender",
            dependencies: [
                .product(name: "Stencil", package: "Stencil"),
                "AsciiDocCore",
                "AsciiDocBibliography",
                "AsciiDocPagedRendering",
            ],
            path: "Sources/AsciiDocRender",
            swiftSettings: [
                // Keep indexes Unicode-safe, discourage unsafe operations
                .enableExperimentalFeature("StrictConcurrency") // harmless on non-concurrency code
            ]
        ),

          .target(
              name: "AsciiDocExtensions",
              dependencies: ["AsciiDocCore"],
              path: "Sources/AsciiDocExtensions"
          ),
        .target(
            name: "AsciiDocTools",
            dependencies: [
                "AsciiDocCore",
                .product(name: "Hunspell", package: "swift-hunspell")
            ],
            path: "Sources/AsciiDocTools",
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),


        .target(
            name: "AsciiDocAntora",
            dependencies: [
                "AsciiDocCore",
                "AsciiDocRender",
                .product(name: "YAMLKit", package: "swift-yaml"),
            ],
            path: "Sources/AsciiDocAntora"
        ),

        .target(
            name: "AsciiDocPagedRendering",
            dependencies: ["AsciiDocCore"],
            path: "Sources/AsciiDocPagedRendering"
        ),
        .target(
            name: "AsciiDocBlockEditor",
            dependencies: [
                "AsciiDocCore"
            ],
            path: "Sources/AsciiDocBlockEditor"
        ),

        .target(
            name: "AsciiDocExport",
            dependencies: [
                .product(name: "Subprocess", package: "swift-subprocess", condition: .when(platforms: [.macOS, .linux, .windows]))
            ],
            resources: [.copy("Resources/Stylesheets")]
        ),

        .target(
            name: "AsciiDocNativePDF",
            dependencies: ["AsciiDocCore", "AsciiDocBibliography", .product(name: "SwiftPDF", package: "swift-pdf")],
            resources: [.copy("Resources")]
        ),
        .target(name: "AsciiDocBibliography", dependencies: ["AsciiDocCore"], resources: [.copy("Resources/Locales"), .copy("Resources/Unicode")]),
        .testTarget(name: "AsciiDocBibliographyTests", dependencies: ["AsciiDocBibliography", "AsciiDocCore", "AsciiDocRender", "AsciiDocNativePDF"], resources: [.copy("Resources")]),

        // CLI executable that the TCK will invoke
        .executableTarget(
            name: "asciidoc-swift",
            dependencies: [
                "AsciiDocCore",
                "AsciiDocRender",
                "AsciiDocExtensions",
                "AsciiDocTools",
                "AsciiDocAntora",
                "AsciiDocPagedRendering",
                "AsciiDocExport",
                "AsciiDocNativePDF",
                "AsciiDocBibliography",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "Sources/asciidoc-swift",
            resources: [
                .copy("Templates")
            ],
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),
        .executableTarget(
            name: "AsciiDocBlockEditorExample",
            dependencies: [
                "AsciiDocBlockEditor"
            ],
            path: "Sources/AsciiDocBlockEditorExample"
        ),

        .systemLibrary(
            name: "CHarfBuzzTestSupport",
            path: "Tests/CHarfBuzzTestSupport",
            pkgConfig: "harfbuzz-subset",
            providers: [.brew(["harfbuzz"]), .apt(["libharfbuzz-dev"])]
        ),
        .testTarget(
            name: "AsciiDocNativePDFTests",
            dependencies: ["AsciiDocNativePDF", "AsciiDocCore", "CHarfBuzzTestSupport",
                .product(name: "SwiftPDF", package: "swift-pdf")],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "AsciiDocCLITests",
            dependencies: ["asciidoc-swift"],
            swiftSettings: [.interoperabilityMode(.Cxx)]
        ),
        .testTarget(name: "AsciiDocExportTests", dependencies: ["AsciiDocExport"]),

        // Unit tests for the core; add fixture files under Tests/AsciiDocCoreTests/Fixtures as needed
        .testTarget(
            name: "AsciiDocCoreTests",
            dependencies: ["AsciiDocCore", "AsciiDocTools", "AsciiDocRender", "AsciiDocPagedRendering"],
            path: "Tests/AsciiDocCoreTests",
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),
        .testTarget(
            name: "TCK",
            dependencies: ["AsciiDocCore"],
            path: "Tests/TCK",
            resources: [.copy("tests")],
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),
        .testTarget(
            name: "AsciiDocAntoraTests",
            dependencies: ["AsciiDocAntora", "AsciiDocCore"],
            path: "Tests/AsciiDocAntoraTests",
            swiftSettings: [
                .interoperabilityMode(.Cxx)
            ]
        ),
        .testTarget(
            name: "AsciiDocBlockEditorTests",
            dependencies: ["AsciiDocBlockEditor", "AsciiDocCore"],
            path: "Tests/AsciiDocBlockEditorTests"
        )
    ]
)
