import Foundation
import AsciiDocCore
import AsciiDocNativePDF
import Testing

@Suite("Native PDF public API")
struct RendererAPITests {
    private func parse(_ source: String) -> AdocDocument {
        AdocParser().parse(text: source, xadOptions: .init(enabled: true))
    }
    private func lines(_ result: NativePDFResult) throws -> [[String: Any]] {
        let layout = try #require(JSONSerialization.jsonObject(with: result.layoutJSON) as? [String: Any])
        return try #require(layout["lines"] as? [[String: Any]])
    }

    @Test
    func semanticDocumentRendersWithoutSourcePathOrSpecimenSetup() throws {
        let document = AdocDocument(blocks: [.paragraph(.init(text: .init(plain: "Only the requested document.")))])
        let result = try NativePDFRenderer().render(document)
        #expect(result.data.starts(with: Data("%PDF-".utf8)))
        #expect(result.pageCount == 1)
        let body = try lines(result)
        #expect(body.count == 1)
        let runs = try #require(body[0]["runs"] as? [[String: String]])
        #expect(runs.map { $0["text"] ?? "" }.joined() == "Only the requested document.")
    }

    @Test
    func xadStyleOverlaysCallerBaseAndReachesMeasuredLines() throws {
        var base = NativePDFStyle()
        base[.body] = .init(size: 12, leading: 18, spaceAfter: 23)
        base.tablePadding = 9
        let result = try NativePDFRenderer(options: .init(style: base)).render(parse("""
        = A title
        :style: {"font":{"body":"Noto Serif","heading":"Noto Serif","mono":"Noto Sans Mono"},"size":{"body":"10pt","h1":"22pt","h2":"13pt"},"line":{"leading":1.45},"color":{"text":"#243447","muted":"#586579","accent":"#94552D"}}

        == A heading

        Text with `code`.
        """))
        #expect(result.style[.body].size == 10 && result.style[.body].leading == 14.5)
        #expect(result.style[.body].spaceAfter == 23 && result.style.tablePadding == 9)
        #expect(result.style.textColor == NativePDFColor(red: 36.0/255, green: 52.0/255, blue: 71.0/255))
        let body = try lines(result)
        #expect(body.map { $0["size"] as? Double } == [22, 13, 10])
        #expect(body.last?["leading"] as? Double == 14.5)
    }

    @Test
    func changingSizesWithoutLeadingPreservesEachRolesRatio() throws {
        let result = try NativePDFRenderer().render(parse("= Title\n:style: {\"size\":{\"body\":\"14pt\"}}\n\nBody."))
        #expect(abs(result.style[.body].leading / 14 - 17 / 11.2) < 0.00001)
        #expect(result.style[.title].leading == 33)
    }

    @Test
    func pageGeometryOverrideWinsOverDocumentMaster() throws {
        let page = NativePDFPageGeometry(width: 350, height: 300, left: 20, right: 20, top: 30, bottom: 30)
        let result = try NativePDFRenderer(options: .init(pageGeometry: page)).render(parse("= Example\n:page.masters: {\"default\":{\"size\":\"A5\"}}\n\nBody."))
        let layout = try #require(JSONSerialization.jsonObject(with: result.layoutJSON) as? [String: Any])
        #expect(layout["width"] as? Double == 350)
        #expect(layout["height"] as? Double == 300)
    }

    @Test(arguments: [
        #"{"size":{"body":"0pt"}}"#, #"{"size":{"body":"12em"}}"#,
        #"{"font":{"body":"Missing Font"}}"#, #"{"line":{"leading":true}}"#,
        #"{"line":{"leading":0.5}}"#, #"{"color":{"text":"red"}}"#,
        #"{"color":{"text":12}}"#, #"{"size":{"h3":"8pt"}}"#,
        #"{"unknown":{}}"#, "{malformed}", "[]"
    ])
    func unsupportedOrMalformedXADStyleFails(_ style: String) {
        #expect(throws: NativePDFError.self) { try NativePDFRenderer().render(parse("= Title\n:style: \(style)\n\nBody.")) }
    }

    @Test
    func invalidProgrammaticStylesAndGeometryFailBeforeDrawing() throws {
        var style = NativePDFStyle()
        style[.body].leading = .nan
        #expect(throws: NativePDFError.self) { try NativePDFRenderer(options: .init(style: style)).render(parse("Body.")) }
        style = NativePDFStyle(); style.tablePadding = -1
        #expect(throws: NativePDFError.self) { try NativePDFRenderer(options: .init(style: style)).render(parse("Body.")) }
        style = NativePDFStyle(); style.textColor.red = 2
        #expect(throws: NativePDFError.self) { try NativePDFRenderer(options: .init(style: style)).render(parse("Body.")) }
        #expect(throws: NativePDFError.self) { try NativePDFRenderer(options: .init(columns: 0)).render(parse("Body.")) }
    }

    @Test
    func programmaticStyleControlsCodeTableAndListGeometry() throws {
        var style = NativePDFStyle()
        style[.listing] = .init(size: 8, leading: 12, spaceAfter: 20)
        style[.tableCell] = .init(size: 12, leading: 18)
        style.verbatimPadding = 12
        style.verbatimTabWidth = 2
        style.tablePadding = 9
        style.listMarkerGap = 11
        let result = try NativePDFRenderer(options: .init(style: style)).render(parse("""
        * An item.

        ----
        \tcode
        ----

        |===
        | First | Second
        |===
        """))
        let layout = try #require(JSONSerialization.jsonObject(with: result.layoutJSON) as? [String: Any])
        let body = try lines(result)
        let parent = try #require(body.first { $0["marker"] != nil })
        let marker = try #require(parent["marker"] as? [String: Any])
        let markerX = try #require(marker["x"] as? Double)
        let markerWidth = try #require(marker["width"] as? Double)
        #expect(abs((parent["x"] as? Double ?? 0) - markerX - markerWidth - 11) < 0.00001)
        let box = try #require((layout["verbatimFragments"] as? [[String: Any]])?.first)
        #expect(box["height"] as? Double == 36)
        let row = try #require((layout["tableRows"] as? [[String: Any]])?.first)
        #expect(row["height"] as? Double == 36)
        let code = try #require(body.first { $0["kind"] as? String == "listing" })
        #expect(code["size"] as? Double == 8)
        let runs = try #require(code["runs"] as? [[String: String]])
        #expect(runs[0]["text"] == "  code")
    }

    @Test
    func unfitWidowGroupsFailForCustomTypography() throws {
        let geometry = NativePDFPageGeometry(width: 200, height: 126, left: 20, right: 20, top: 30, bottom: 30)
        var style = NativePDFStyle()
        style[.body] = .init(size: 20, leading: 30)
        let paragraph = AdocDocument(blocks: [.paragraph(.init(text: .init(inlines: [.text("one\ntwo\nthree", span: nil)])))])
        #expect(throws: NativePDFError.self) {
            try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry)).render(paragraph)
        }
        style = NativePDFStyle()
        style[.listing] = .init(size: 10, leading: 20)
        style.verbatimPadding = 10
        #expect(throws: NativePDFError.self) {
            try NativePDFRenderer(options: .init(style: style, pageGeometry: geometry)).render(parse("----\none\ntwo\nthree\n----"))
        }
    }

    @Test
    func missingImageSourceURLFailsClearly() {
        #expect(throws: NativePDFError.self) { try NativePDFRenderer().render(parse("image::missing.png[]")) }
    }

    @Test
    func oneRendererCanRenderIndependentDocumentsConcurrently() async throws {
        let renderer = NativePDFRenderer()
        let documents = (0..<4).map { parse("Independent document \($0).") }
        let counts = try await withThrowingTaskGroup(of: Int.self) { group in
            for document in documents { group.addTask { try renderer.render(document).pageCount } }
            var results: [Int] = []
            for try await count in group { results.append(count) }
            return results
        }
        #expect(counts == [1, 1, 1, 1])
        let first = try renderer.render(documents[0])
        let second = try renderer.render(documents[1])
        #expect(first.layoutJSON != second.layoutJSON)
        #expect(try renderer.render(documents[0]).layoutJSON == first.layoutJSON)
    }
}
