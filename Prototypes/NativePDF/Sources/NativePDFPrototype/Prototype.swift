// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import SwiftPDF

public struct PrototypeResult {
    public let pages: Int
    public let columnSpecimenPages: Int
    public let listSpecimenPages: Int
    public let verbatimSpecimenPages: Int
    public let imageSpecimenPages: Int
    public let tableSpecimenPages: Int
    public let outputDirectory: URL
    public let widthMismatches: Int
    public let multiScalarClusters: Int
}

struct PrototypeReport: Codable {
    let swiftPDFRevision: String
    let fontRevision: String
    let layout: PageLayout
    let columnLayout: PageLayout
    let listLayout: PageLayout
    let verbatimLayout: PageLayout
    let imageLayout: PageLayout
    let tableLayout: PageLayout
    let probes: [TextEvidence]
    let limitations: [String]
}

public enum NativePDFSpike {
    public static func run(outputDirectory: URL, input: URL? = nil, columns: Int = 1, columnGap: Double = 24) throws -> PrototypeResult {
        let fonts = try FontCatalog()
        let specimen = try input ?? resource("specimen", extension: "adoc")
        let source = try String(contentsOf: specimen, encoding: .utf8)
        let document = AdocParser().parse(text: source, preprocessorOptions: .init(sourceURL: specimen), xadOptions: .init(enabled: true))
        let blocks = try SemanticFlow.blocks(from: document)
        let geometry = try PageGeometry.resolve(document, columns: columns, columnGap: columnGap)
        let primaryImages = try blocks.contains { $0.kind == .image } ? ImageCatalog(document: document, sourceURL: specimen) : nil
        let layout = try Paginator(fonts: fonts, imageCatalog: primaryImages).layout(blocks, geometry: geometry)
        let columnFonts = try FontCatalog()
        let columnSource = try String(contentsOf: resource("column-specimen", extension: "adoc"), encoding: .utf8)
        let columnDocument = AdocParser().parse(text: columnSource, xadOptions: .init(enabled: true))
        let columnGeometry = try PageGeometry.resolve(columnDocument, columns: 2, columnGap: 18)
        let columnLayout = try Paginator(fonts: columnFonts).layout(SemanticFlow.blocks(from: columnDocument), geometry: columnGeometry)
        let listFonts = try FontCatalog()
        let listSource = try String(contentsOf: resource("list-specimen", extension: "adoc"), encoding: .utf8)
        let listDocument = AdocParser().parse(text: listSource, xadOptions: .init(enabled: true))
        let listGeometry = try PageGeometry.resolve(listDocument, columns: 2, columnGap: 24)
        let listLayout = try Paginator(fonts: listFonts).layout(SemanticFlow.blocks(from: listDocument), geometry: listGeometry)
        let verbatimFonts = try FontCatalog()
        let verbatimSource = try String(contentsOf: resource("verbatim-specimen", extension: "adoc"), encoding: .utf8)
        let verbatimDocument = AdocParser().parse(text: verbatimSource, xadOptions: .init(enabled: true))
        let verbatimGeometry = try PageGeometry.resolve(verbatimDocument, columns: 2, columnGap: 24)
        let verbatimLayout = try Paginator(fonts: verbatimFonts).layout(SemanticFlow.blocks(from: verbatimDocument), geometry: verbatimGeometry)
        let imageFonts = try FontCatalog()
        let imageURL = try resource("image-specimen", extension: "adoc")
        let imageSource = try String(contentsOf: imageURL, encoding: .utf8)
        let imageDocument = AdocParser().parse(text: imageSource, xadOptions: .init(enabled: true))
        let imageCatalog = try ImageCatalog(document: imageDocument, sourceURL: imageURL)
        let imageGeometry = try PageGeometry.resolve(imageDocument, columns: 2, columnGap: 24)
        let imageLayout = try Paginator(fonts: imageFonts, imageCatalog: imageCatalog)
            .layout(SemanticFlow.blocks(from: imageDocument), geometry: imageGeometry)
        let tableFonts = try FontCatalog()
        let tableSource = try String(contentsOf: resource("table-specimen", extension: "adoc"), encoding: .utf8)
        let tableDocument = AdocParser().parse(text: tableSource, xadOptions: .init(enabled: true))
        let tableLayout = try Paginator(fonts: tableFonts).layout(SemanticFlow.blocks(from: tableDocument),
            geometry: PageGeometry.resolve(tableDocument, columns: 2, columnGap: 24))
        let probes = ["AVATAR To WA", "office affinity efficient", "a\u{0301} a\u{0323}\u{0301}", "Ångström café déjà vu"]
            .map { fonts[.regular].evidence($0, size: 25, style: .regular) }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        try render(layout, fonts: fonts, images: primaryImages).write(to: outputDirectory.appendingPathComponent("native-specimen.pdf"))
        try render(columnLayout, fonts: columnFonts).write(to: outputDirectory.appendingPathComponent("native-columns.pdf"))
        try render(listLayout, fonts: listFonts).write(to: outputDirectory.appendingPathComponent("native-lists.pdf"))
        try render(verbatimLayout, fonts: verbatimFonts).write(to: outputDirectory.appendingPathComponent("native-verbatim.pdf"))
        try render(imageLayout, fonts: imageFonts, images: imageCatalog).write(to: outputDirectory.appendingPathComponent("native-images.pdf"))
        try render(tableLayout, fonts: tableFonts).write(to: outputDirectory.appendingPathComponent("native-tables.pdf"))
        let probeFonts = try FontCatalog()
        try renderProbes(probes, fonts: probeFonts).write(to: outputDirectory.appendingPathComponent("typography-probes.pdf"))
        let report = PrototypeReport(swiftPDFRevision: "65c34394e8acd3e77539ea9a54cb20a2c8e798df",
            fontRevision: "ffebf8c1ee449e544955a7e813c54f9b73848eac", layout: layout, columnLayout: columnLayout,
            listLayout: listLayout, verbatimLayout: verbatimLayout, imageLayout: imageLayout, tableLayout: tableLayout, probes: probes,
            limitations: [
                "Research spike: headings, paragraphs, lists, listings, literal blocks, rectangular tables, and regular/bold/italic/monospace runs; no highlighting or line numbering.",
                "Uses the fork's positioned glyph runs and ActualText extraction support.",
                "PNG/JPEG block images only; no SVG, inline images, remote images, EXIF orientation, or tagged structure. Rectangular tables only; no spans, nested cell blocks, or split rows. No layout DSL, balancing, duplex, notes, or bidi yet."
            ])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(report).write(to: outputDirectory.appendingPathComponent("metrics.json"))
        let mismatches = probes.filter { abs($0.widthDiscrepancy) > 0.02 }.count
        return PrototypeResult(pages: layout.pageCount, columnSpecimenPages: columnLayout.pageCount,
            listSpecimenPages: listLayout.pageCount, verbatimSpecimenPages: verbatimLayout.pageCount,
            imageSpecimenPages: imageLayout.pageCount, tableSpecimenPages: tableLayout.pageCount, outputDirectory: outputDirectory,
            widthMismatches: mismatches, multiScalarClusters: probes.flatMap(\.glyphs).filter { $0.clusterText.unicodeScalars.count > 1 }.count)
    }

    static func resource(_ name: String, extension suffix: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: suffix, subdirectory: "Resources") else {
            throw PrototypeError.missingResource(name)
        }
        return url
    }

    private static let ink = PDFColor.rgb(red: 0.12, green: 0.16, blue: 0.19)
    private static let teal = PDFColor.rgb(red: 0.10, green: 0.35, blue: 0.38)

    private static func render(_ layout: PageLayout, fonts: FontCatalog, images: ImageCatalog? = nil) throws -> Data {
        guard layout.images.allSatisfy({ images?.raster(for: $0.assetKey) != nil }) else {
            throw PrototypeError.unsupported("Missing decoded image during PDF emission.")
        }
        let pdf = PDFDocument(metadata: .init(title: "Native AsciiDoc PDF specimen", author: "AsciiDoc-Swift",
            subject: "Semantic text, embedded fonts, wrapping and pagination spike"))
        pdf.useFlateCompression()
        for number in 0..<layout.pageCount {
            let page = pdf.addPage(width: layout.width, height: layout.height)
            page.draw { context in
                let header = "ASCIIDOC / NATIVE PDF PROTOTYPE"
                if layout.top >= 40, fonts[.code].pdf.width(of: header, size: 8) <= layout.contentWidth {
                    context.setFillColor(teal)
                    context.setFont(fonts[.code].pdf, size: 8)
                    context.show(header, at: .init(x: layout.left, y: layout.height - layout.top / 2))
                    context.setStrokeColor(.gray(0.82))
                    context.setLineWidth(0.5)
                    context.stroke(.line(from: .init(x: layout.left, y: layout.height - layout.top + 12),
                        to: .init(x: layout.width - layout.right, y: layout.height - layout.top + 12)))
                }
                if layout.columns > 1 {
                    context.setStrokeColor(.gray(0.9))
                    context.setLineWidth(0.4)
                    for column in 1..<layout.columns {
                        let x = layout.columnX(column) - layout.columnGap / 2
                        context.stroke(.line(from: .init(x: x, y: layout.height - layout.top), to: .init(x: x, y: layout.bottom)))
                    }
                }
                for image in layout.images where image.page == number {
                    context.draw(images!.raster(for: image.assetKey)!,
                        in: .init(x: image.x, y: layout.height - image.top - image.height, width: image.width, height: image.height))
                }
                for row in layout.tableRows where row.page == number {
                    for cell in row.cells {
                        let rect = Rectangle(x: cell.x, y: layout.height - row.top - row.height,
                            width: cell.width, height: row.height)
                        context.setFillColor(row.isHeader ? .rgb(red: 0.90, green: 0.95, blue: 0.95) : .white)
                        context.fill(.rect(rect))
                        context.setStrokeColor(.gray(0.78))
                        context.setLineWidth(0.4)
                        context.stroke(.rect(rect))
                    }
                }
                for fragment in layout.verbatimFragments where fragment.page == number {
                    let rect = Rectangle(x: fragment.x, y: layout.height - fragment.top - fragment.height,
                        width: fragment.width, height: fragment.height)
                    context.setFillColor(.gray(0.965))
                    context.fill(.rect(rect))
                    context.setStrokeColor(.gray(0.83))
                    context.setLineWidth(0.4)
                    context.stroke(.rect(rect))
                    if fragment.continuesFromPrevious {
                        context.setStrokeColor(teal)
                        context.setLineWidth(1.2)
                        context.stroke(.line(from: .init(x: fragment.x + 1, y: layout.height - fragment.top),
                            to: .init(x: fragment.x + 12, y: layout.height - fragment.top)))
                    }
                }
                for line in layout.lines where line.page == number {
                    if let fragment = line.sourceFragment, fragment > 0 {
                        context.setStrokeColor(teal)
                        context.setLineWidth(0.7)
                        let x = line.x - 5
                        let y = layout.height - line.baseline + 3
                        context.stroke(.line(from: .init(x: x, y: y + 3), to: .init(x: x, y: y)))
                        context.stroke(.line(from: .init(x: x, y: y), to: .init(x: x + 3, y: y)))
                        context.stroke(.line(from: .init(x: x + 3, y: y), to: .init(x: x + 2, y: y + 1)))
                        context.stroke(.line(from: .init(x: x + 3, y: y), to: .init(x: x + 2, y: y - 1)))
                    }
                    let paint: (DrawingContext) -> Void = { context in
                        if let marker = line.marker {
                            context.setFillColor(ink)
                            context.setFont(fonts[.regular].pdf, size: line.size)
                            context.show(marker.text, at: .init(x: marker.x, y: layout.height - line.baseline))
                        }
                        var x = line.x
                        for run in line.runs {
                            let width = fonts[run.style].pdf.width(of: run.text, size: line.size)
                            context.setFillColor(run.style == .code && !line.kind.isVerbatim ? teal : ink)
                            context.setFont(fonts[run.style].pdf, size: line.size)
                            context.show(run.text, at: .init(x: x, y: layout.height - line.baseline))
                            x += width
                        }
                    }
                    if let marker = line.marker {
                        context.withActualText(marker.text + " " + line.text, paint)
                    } else {
                        paint(context)
                    }
                }
                if layout.bottom >= 24 {
                    context.setFillColor(.gray(0.42))
                    context.setFont(fonts[.code].pdf, size: 8)
                    let label = "SEMANTIC FLOW / EMBEDDED NOTO FONTS"
                    let number = "\(number + 1) / \(layout.pageCount)"
                    let numberWidth = fonts[.code].pdf.width(of: number, size: 8)
                    if fonts[.code].pdf.width(of: label, size: 8) + numberWidth + 12 <= layout.contentWidth {
                        context.show(label, at: .init(x: layout.left, y: layout.bottom / 2))
                    }
                    context.show(number, at: .init(x: layout.width - layout.right - numberWidth, y: layout.bottom / 2))
                }
            }
        }
        return pdf.data()
    }

    private static func renderProbes(_ probes: [TextEvidence], fonts: FontCatalog) -> Data {
        let pdf = PDFDocument(metadata: .init(title: "Native PDF typography probes", author: "AsciiDoc-Swift"))
        let page = pdf.addPage(size: .a4)
        page.draw { context in
            func label(_ text: String, x: Double = 58, y: Double, size: Double = 9, style: FontStyle = .code) {
                context.setFont(fonts[style].pdf, size: size)
                context.setFillColor(ink)
                context.show(text, at: .init(x: x, y: y))
            }
            label("TYPESETTING / MEASURE AND PAINT", y: 794, style: .code)
            label("Can the font metrics be trusted?", y: 755, size: 21, style: .bold)
            label("Blue: reported width. Red: emitted glyph advance.", y: 726, style: .regular)
            label("Each row uses the fork's positioned text API.", y: 709, style: .regular)
            for (index, evidence) in probes.enumerated() {
                let top = 655 - Double(index) * 145
                label("PROBE \(index + 1)", y: top + 17)
                context.setFont(fonts[.regular].pdf, size: evidence.size)
                context.setFillColor(ink)
                context.show(evidence.text, at: .init(x: 58, y: top - 20))
                for (width, color) in [(evidence.upstreamMeasuredWidth, PDFColor.blue), (evidence.emittedAdvance, PDFColor.red)] {
                    context.setStrokeColor(color)
                    context.setLineWidth(0.8)
                    context.stroke(.line(from: .init(x: 58 + width, y: top - 25), to: .init(x: 58 + width, y: top + 1)))
                }
                label(String(format: "Measured %.3f pt / emitted %.3f pt / delta %+.3f pt",
                    evidence.upstreamMeasuredWidth, evidence.emittedAdvance, evidence.widthDiscrepancy), y: top - 47, size: 8)
                let multiScalar = evidence.glyphs.filter { $0.clusterText.unicodeScalars.count > 1 }.count
                let offsets = evidence.glyphs.filter { $0.offsetX != 0 || $0.offsetY != 0 }.count
                label("Multi-scalar clusters: \(multiScalar). Positioned glyphs: \(offsets).", y: top - 64, size: 8)
            }
            label("Compare extracted text with metrics.json; glyph appearance alone is insufficient.", y: 51, size: 8, style: .regular)
        }
        return pdf.data()
    }
}
