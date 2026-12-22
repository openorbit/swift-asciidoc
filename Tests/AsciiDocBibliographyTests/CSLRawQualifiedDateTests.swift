// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Whole-date raw EDTF qualifiers")
struct CSLRawQualifiedDateTests {
    let rule = #"<choose><if is-uncertain-date="issued"><text term="circa" suffix=" "/></if></choose><date variable="issued"><date-part name="year"/></date>"#
    @Test(arguments:["2024?","2024~","2024%","2024-06?","2024-06~","2024-06%","2024-02-29?","2024-02-29~","2024-02-29%"])
    func wholeDateQualifiersUseTheExistingConditionWithoutChangingSource(_ raw: String) throws {
        let source = try CSLRawDateTests().item(raw), original = source.fields
        let style = try CSLTests().style(rule,bibliography:rule)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "[circa 2024]")
        #expect(result.bibliography[0].body.plainText() == "circa 2024")
        let projected = try CSLRawDate.project(source)
        #expect(projected["issued"]?.object?["circa"] == .bool(true))
        #expect(projected["issued"]?.object?["raw"] == .string(raw))
        #expect(try CSLRawDate.project(projected) == projected)
        #expect(source.fields == original)
    }
    @Test(arguments:[CSLValue.bool(false),.number(0),.string("false"),.null])
    func explicitCircaFlagsRemainAuthoritative(_ flag: CSLValue) throws {
        let source = try CSLRawDateTests().item("2024?",extra:["circa":flag])
        let result = try CSLTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[2024]")
        #expect(try CSLRawDate.project(source)["issued"]?.object?["circa"] == flag)
    }
    @Test func explicitDateRepresentationsKeepTheirOwnUncertaintySemantics() throws {
        for extra: [String:CSLValue] in [["literal":.string("forthcoming")],["date-parts":.array([.array([.number(1999)])])]] {
            let source = try CSLRawDateTests().item("2024?",extra:extra)
            #expect(try CSLRawDate.project(source) == source)
            let result = try CSLTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])])
            #expect(!result.citations[0].plainText().contains("circa"))
        }
    }
    @Test(arguments:["2024??","2024?~","?2024","2024?-06","2024-?06","2024/2025?","2024?/..","../2024?","..%","2023-02-29?","2024X?","2024? "])
    func unsupportedQualifiersAndInvalidDatesAreNotFlattened(_ raw: String) throws {
        let source = try CSLRawDateTests().item(raw)
        #expect(try CSLRawDate.project(source) == source)
        let result = try CSLTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[\(raw)]")
    }
    @Test func qualificationDoesNotChangeChronologicalSortKeys() throws {
        let sources = try [("later","2025?"),("early","2023~"),("same","2024%")].map { id,raw in
            try CSLEmptySortKeyTests().item(id,CSLRawDateTests().item(raw,id:id).fields)
        }
        for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
            let style = try CSLEmptySortKeyTests().style("issued",macro:macro)
            let result = try style.format(items:sources,citations:[.init(items:sources.map { .init(id:$0.id) })])
            #expect(result.bibliography.map(\.id) == ["early","same","later"])
        }
    }
    @Test func qualifiersReachAllPublicationBackends() throws {
        let document = try CSLBlockLayoutTests().document([CSLRawDateTests().item("2024%")],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains("circa 2024"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("circa 2024"))
    }
}
