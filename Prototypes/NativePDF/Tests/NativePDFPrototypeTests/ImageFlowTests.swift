import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native block images")
struct ImageFlowTests {
    private func document(_ body: String) -> AdocDocument {
        AdocParser().parse(text: "= Example\n:imagesdir: Images\n\n" + body)
    }
    private func catalog(_ document: AdocDocument) throws -> ImageCatalog {
        try ImageCatalog(document: document, sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
    }
    private func request(_ target: String, _ attributes: [String: String] = [:]) throws -> ImageRequest {
        try ImageRequest(.init(name: "image", target: target, attributes: attributes))
    }

    @Test
    func percentageAndPhysicalBoundsPreserveAspectRatio() throws {
        let images = try catalog(document(""))
        let percent = try images.fit(request("pipeline-a.png", ["width": "50%"]), width: 200, maximumHeight: 300, captionHeight: 0)
        #expect(abs(percent.width - 100) < 0.00001 && abs(percent.height - 50) < 0.00001)
        let bounded = try images.fit(request("pipeline-a.png", ["width": "80pt", "height": "20pt"]), width: 200, maximumHeight: 300, captionHeight: 0)
        #expect(abs(bounded.width - 40) < 0.00001 && abs(bounded.height - 20) < 0.00001)
        #expect(try ImageRequest.points("96") == 72)
        #expect(try ImageRequest.points("96px") == 72)
        #expect(abs(try ImageRequest.points("25.4mm") - 72) < 0.00001)
    }

    @Test
    func defaultSizeDoesNotUpscaleSmallImages() throws {
        let image = try catalog(document("")).fit(request("badge.png"), width: 235, maximumHeight: 300, captionHeight: 0)
        #expect(image.width == 120 && image.height == 120)
    }

    @Test
    func sourceDirectoryAndImagesdirResolveIndependentlyOfWorkingDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let figures = root.appendingPathComponent("figures with spaces")
        try FileManager.default.createDirectory(at: figures, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundled = try NativePDFSpike.resource("image-specimen", extension: "adoc").deletingLastPathComponent()
            .appendingPathComponent("Images/pipeline-a.png")
        try FileManager.default.copyItem(at: bundled, to: figures.appendingPathComponent("plot.png"))
        let doc = AdocDocument(attributes: ["imagesdir": "figures with spaces"])
        let images = try ImageCatalog(document: doc, sourceURL: root.appendingPathComponent("notes.adoc"))
        let asset = try images.load(request("plot.png"))
        #expect(asset.sourcePath == figures.appendingPathComponent("plot.png").path)
        #expect(asset.pixelWidth == 640 && asset.pixelHeight == 320)
    }

    @Test
    func distinctPrefixesReuseOnlyIdenticalImagesAndKeepAlpha() throws {
        let images = try catalog(document(""))
        let first = try images.load(request("pipeline-a.png"))
        let second = try images.load(request("pipeline-b.png"))
        let repeated = try images.load(request("pipeline-a.png"))
        let a = try #require(images.raster(for: first.key))
        let b = try #require(images.raster(for: second.key))
        #expect(Array(a.data.prefix(64)) == Array(b.data.prefix(64)))
        #expect(first.key != second.key)
        #expect(first.key == repeated.key && images.records.count == 2)
        let alpha = try images.load(request("badge.png"))
        #expect(alpha.maskFingerprint != nil)
        #expect(try images.load(request("pipeline.jpg")).format == "jpeg")
    }

    @Test
    func tallImageReservesItsHeadingAndCaption() throws {
        let doc = document("== Heading\n\n.Caption\nimage::portrait.png[Portrait]")
        let layout = try Paginator(fonts: FontCatalog(), imageCatalog: catalog(doc)).layout(SemanticFlow.blocks(from: doc),
            geometry: .init(width: 350, height: 300, left: 20, right: 20, top: 30, bottom: 30, columns: 2))
        let image = try #require(layout.images.first)
        let caption = try #require(layout.lines.first { $0.blockID == image.blockID })
        let heading = try #require(layout.lines.first { $0.kind == .heading })
        #expect(image.page == caption.page && image.column == caption.column)
        #expect(image.page == heading.page && image.column == heading.column)
        #expect(abs(image.width / image.height - 0.2) < 0.00001)
        #expect(image.top + image.height + 6 + image.captionHeight <= layout.height - layout.bottom + 0.00001)
    }

    @Test
    func imageOnlyPagesCountEvenWithoutCaptionText() throws {
        let doc = AdocParser().parse(text: "image::Images/badge.png[]")
        let layout = try Paginator(fonts: FontCatalog(), imageCatalog: catalog(doc)).layout(SemanticFlow.blocks(from: doc))
        #expect(layout.lines.isEmpty)
        #expect(layout.pageCount == 1 && layout.images.count == 1)
    }

    @Test(arguments: ["0", "-1", "nan", "inf", "auto"])
    func invalidDimensionsFail(_ value: String) {
        #expect(throws: NativePDFError.self) { try ImageRequest.points(value, percentageOf: 100) }
        #expect(throws: NativePDFError.self) { try ImageRequest.points("50%") }
    }

    @Test
    func missingRemoteAndUnsupportedImagesFailExplicitly() throws {
        let images = try catalog(document(""))
        #expect(throws: NativePDFError.self) { try images.load(request("missing.png")) }
        #expect(throws: NativePDFError.self) { try images.load(request("https://example.invalid/image.png")) }
        #expect(throws: NativePDFError.self) {
            try ImageCatalog(document: document(""), sourceURL: URL(string: "https://example.invalid/doc.adoc")!)
        }
        #expect(throws: NativePDFError.self) { try images.load(request("README.md")) }
        #expect(throws: NativePDFError.self) { try request("badge.png", ["align": "floating"]) }
        #expect(throws: NativePDFError.self) { try request("badge.png", ["link": "somewhere"]) }
    }

    @Test
    func sixteenBitPNGIsRejectedInsteadOfApplyingUnverifiedColorConversion() throws {
        let images = try catalog(document(""))
        do {
            _ = try images.load(request("unsupported-16bit.png"))
            Issue.record("Expected the 16-bit PNG boundary to be enforced")
        } catch NativePDFError.unsupported(let message) {
            #expect(message.contains("16-bit PNG"))
        }
    }

    @Test
    func mixedSpecimenKeepsFiguresAndCaptionsInsideTheirRegions() throws {
        let url = try NativePDFSpike.resource("image-specimen", extension: "adoc")
        let doc = try AdocParser().parse(text: String(contentsOf: url, encoding: .utf8), xadOptions: .init(enabled: true))
        let layout = try Paginator(fonts: FontCatalog(), imageCatalog: ImageCatalog(document: doc, sourceURL: url))
            .layout(SemanticFlow.blocks(from: doc), geometry: PageGeometry.resolve(doc, columns: 2, columnGap: 24))
        #expect(layout.pageCount == 2 && layout.images.count == 7 && layout.imageAssets.count == 5)
        #expect(Set(layout.images.map { $0.page * 2 + $0.column }).count == 4)
        for image in layout.images {
            #expect(image.x >= image.regionX - 0.00001)
            #expect(image.x + image.width <= image.regionX + image.regionWidth + 0.00001)
            #expect(image.top + image.height + 6 + image.captionHeight <= layout.height - layout.bottom + 0.00001)
            #expect(layout.lines.filter { $0.blockID == image.blockID }.allSatisfy {
                $0.page == image.page && $0.column == image.column
            })
        }
        let nested = try #require(layout.images.first { $0.listItemID != nil })
        let parent = try #require(layout.lines.first { $0.listItemID == nested.listItemID && $0.marker != nil })
        #expect(abs(nested.regionX - parent.x) < 0.00001)
    }
}
