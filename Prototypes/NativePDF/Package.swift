// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "NativePDFPrototype",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "native-pdf-prototype", targets: ["NativePDFPrototypeCLI"])],
    dependencies: [
        .package(name: "AsciiDoc-Swift", path: "../.."),
        .package(url: "https://github.com/lorrden/swift-pdf.git", revision: "65c34394e8acd3e77539ea9a54cb20a2c8e798df")
    ],
    targets: [
        .systemLibrary(name: "CHarfBuzzProbe", pkgConfig: "harfbuzz-subset",
            providers: [.brew(["harfbuzz"]), .apt(["libharfbuzz-dev"])]),
        .target(name: "NativePDFPrototype", dependencies: [
            .product(name: "AsciiDocCore", package: "AsciiDoc-Swift"),
            .product(name: "SwiftPDF", package: "swift-pdf"), "CHarfBuzzProbe"
        ], resources: [.copy("Resources")]),
        .executableTarget(name: "NativePDFPrototypeCLI", dependencies: ["NativePDFPrototype"]),
        .testTarget(name: "NativePDFPrototypeTests", dependencies: ["NativePDFPrototype"])
    ]
)
