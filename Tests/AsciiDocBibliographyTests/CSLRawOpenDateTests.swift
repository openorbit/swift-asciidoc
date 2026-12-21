// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Raw EDTF open date bounds")
struct CSLRawOpenDateTests {
    @Test(arguments:[("2024/..",[[2024],[0]]),("../2024",[[0],[2024]]),("2024-06/..",[[2024,6],[0]]),("../2024-06",[[0],[2024,6]]),("2024-06-02/..",[[2024,6,2],[0]]),("../2024-06-02",[[0],[2024,6,2]])])
    func explicitOpenBoundsMatchStructuredDateRanges(_ example: (String,[[Int]])) throws {
        #expect(CSLRawDate.parts(example.0) == example.1)
        let source = try CSLRawDateTests().item(example.0), original = source.fields
        let rule = #"<date variable="issued" form="text"/>"#
        let actual = try CSLTests().style(rule,bibliography:rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let expected = try CSLOpenDateRangeTests().result(example.1,rule:rule)
        #expect(actual.citations == expected.citations)
        #expect(actual.bibliography[0].body == expected.bibliography[0].body)
        #expect(source.fields == original)
    }
    @Test(arguments:["..","../..","2024/","/2024","/..","../","2024/...",".../2024","../2023-02-29","0000/..","../2024?","2024/../2025"])
    func unknownOrMalformedBoundsAreNotReinterpretedAsOpen(_ raw: String) throws {
        #expect(CSLRawDate.parts(raw) == nil)
        let source = try CSLRawDateTests().item(raw)
        #expect(try CSLRawDate.project(source) == source)
        let result = try CSLTests().style(CSLRawDateTests().rule).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[\(raw)]")
    }
    @Test(arguments:[false,true])
    func directAndMacroSortsRetainUnboundedOrdering(_ descending: Bool) throws {
        let source = try [("ongoing","2024/.."),("single","2024"),("open-start","../2024"),("closed","2024/2025")].map { id,raw in
            try CSLEmptySortKeyTests().item(id,CSLRawDateTests().item(raw,id:id).fields)
        }
        for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
            let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
            let result = try style.format(items:source,citations:[.init(items:source.map { .init(id:$0.id) })])
            let expected = descending ? ["ongoing","closed","single","open-start"] : ["open-start","single","closed","ongoing"]
            #expect(result.bibliography.map(\.id) == expected)
            #expect(result.citations[0].plainText() == expected.joined(separator:", "))
        }
    }
    @Test func projectionAppliesToEveryDateVariableAndSuppressesUnrenderedParts() throws {
        for variable in CSLDateContent.variables {
            let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:.object(["raw":.string("2024/..")])])
            let projected = try CSLRawDate.project(source)
            #expect(projected[variable]?.object?["date-parts"] == .array([.array([.number(2024)]),.array([.number(0)])]))
            let rule = "<group prefix=\"(\" suffix=\")\"><text value=\"in \"/><date variable=\"\(variable)\"><date-part name=\"month\"/></date></group>"
            let result = try CSLTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],includeBibliography:false)
            #expect(result.citations[0].isEmpty)
        }
    }
    @Test(arguments:[("2024/..","2024–"),("../2024","–2024")])
    func openRangeTextReachesEveryPublicationBackend(_ example: (String,String)) throws {
        let rule = #"<date variable="issued"><date-part name="year"/></date>"#
        let document = try CSLBlockLayoutTests().document([CSLRawDateTests().item(example.0)],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains(example.1))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
    }
}
