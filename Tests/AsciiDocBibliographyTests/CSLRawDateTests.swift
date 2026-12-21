// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bounded raw ISO CSL dates")
struct CSLRawDateTests {
    func item(_ raw: String, id: String = "a", extra: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"issued":.object(["raw":.string(raw)].merging(extra,uniquingKeysWith:{ _,new in new }))])
    }
    let rule = #"<date variable="issued" delimiter="-"><date-part name="year"/><date-part name="month" form="numeric-leading-zeros"/><date-part name="day" form="numeric-leading-zeros"/></date>"#
    @Test(arguments:[("2024",[[2024]]),("2024-02",[[2024,2]]),("2024-02-29",[[2024,2,29]]),("2000-02-29/2024-03-01",[[2000,2,29],[2024,3,1]])])
    func recognizedDatesUseTheExistingStructuredRendering(_ example: (String,[[Int]])) throws {
        #expect(CSLRawDate.parts(example.0) == example.1)
        let source = try item(example.0), original = source.fields
        let structured = try item("ignored",extra:["date-parts":.array(example.1.map { .array($0.map { .number(Decimal($0)) }) })])
        let style = try CSLTests().style(rule,bibliography:rule)
        func formatted(_ item: CSLItem) throws -> CSLResult { try style.format(items:[item],citations:[.init(items:[.init(id:"a")])]) }
        #expect(try formatted(source).citations == formatted(structured).citations)
        #expect(try formatted(source).bibliography[0].body == formatted(structured).bibliography[0].body)
        #expect(source.fields == original)
    }
    @Test(arguments:["2023-02-29","1900-02-29","2024-04-31","2024-00","2024-13","2024-01-00","0000","24","2024-1-2","２０２４","2024/","/2024","2024/2025/2026","2024-01-02T00:00:00Z","March 2024"," 2024"])
    func ambiguousUnsupportedAndInvalidDatesAreNotGuessed(_ raw: String) throws {
        #expect(CSLRawDate.parts(raw) == nil)
        #expect(try CSLRawDate.project(item(raw)).fields == item(raw).fields)
        let result = try CSLTests().style(rule).format(items:[item(raw)],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[\(raw)]")
    }
    @Test func explicitRepresentationsAndAuxiliaryMetadataKeepTheirPriority() throws {
        let literal = try item("2024",extra:["literal":.string("forthcoming")])
        #expect(try CSLRawDate.project(literal) == literal)
        let structured = try item("2024",extra:["date-parts":.array([.array([.number(1999)])])])
        #expect(try CSLRawDate.project(structured) == structured)
        let source = try item("2024",extra:["circa":.bool(true),"custom":.string("keep")])
        let projected = try CSLRawDate.project(source)
        #expect(projected["issued"]?.object?["circa"] == .bool(true))
        #expect(projected["issued"]?.object?["raw"] == .string("2024"))
        #expect(projected["issued"]?.object?["custom"] == .string("keep"))
    }
    @Test func directAndMacroSortsSeeChronologicalPrecision() throws {
        let source = try [item("2024-02-01",id:"day"),item("2024",id:"year"),item("2023-12",id:"earlier"),item("2024-02",id:"month")]
        for key in [#"<key variable="issued"/>"#,#"<key macro="date"/>"#] {
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"date\">\(rule)</macro><citation><sort>\(key)</sort><layout delimiter=\", \"><text variable=\"id\"/></layout></citation><bibliography><sort>\(key)</sort><layout>\(rule)</layout></bibliography></style>"
            let result = try CSLStyle(xml:xml).format(items:source,citations:[.init(items:source.map { .init(id:$0.id) })])
            #expect(result.bibliography.map(\.id) == ["earlier","year","month","day"])
        }
    }
    @Test func rawDatesReachAllPublicationBackends() throws {
        let document = try CSLBlockLayoutTests().document([item("2024-02-29")],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("2024-02-29"))
        }
        let result = try NativePDFRenderer().render(document)
        #expect(String(decoding:result.layoutJSON,as:UTF8.self).contains("2024-02-29"))
    }
}
