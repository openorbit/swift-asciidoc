// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "AsciiDocNativePDF",
    platforms: [.macOS(.v26)],
    products: [.library(name: "AsciiDocNativePDF", targets: ["AsciiDocNativePDF"]),
        .executable(name: "asciidoc-native-pdf", targets: ["AsciiDocNativePDFCLI"]),
        .executable(name: "native-pdf-prototype", targets: ["NativePDFPrototypeCLI"])],
    dependencies: [
        .package(name: "AsciiDoc-Swift", path: "../.."),
        .package(url: "https://github.com/lorrden/swift-pdf.git", revision: "64ef00b04f4adb301859c31e5211ad62f4effc09")
    ],
    targets: [
        .systemLibrary(name: "CHarfBuzzProbe", pkgConfig: "harfbuzz-subset",
            providers: [.brew(["harfbuzz"]), .apt(["libharfbuzz-dev"])]),
        .target(name: "AsciiDocNativePDF", dependencies: [
            .product(name: "AsciiDocCore", package: "AsciiDoc-Swift"),
            .product(name: "SwiftPDF", package: "swift-pdf")
        ], resources: [.copy("Resources")]),
        .target(name: "NativePDFSpecimens", dependencies: ["AsciiDocNativePDF",
            .product(name: "AsciiDocCore", package: "AsciiDoc-Swift"),
            .product(name: "SwiftPDF", package: "swift-pdf"), "CHarfBuzzProbe"], resources: [.copy("Resources")]),
        .executableTarget(name: "NativePDFPrototypeCLI", dependencies: ["NativePDFSpecimens"]),
        .executableTarget(name: "AsciiDocNativePDFCLI", dependencies: ["AsciiDocNativePDF",
            .product(name: "AsciiDocCore", package: "AsciiDoc-Swift")]),
        .testTarget(name: "NativePDFPrototypeTests", dependencies: ["AsciiDocNativePDF", "NativePDFSpecimens"])
    ]
)
