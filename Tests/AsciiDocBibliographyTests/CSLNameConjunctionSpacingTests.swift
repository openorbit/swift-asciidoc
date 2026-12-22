// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Explicit CSL name-conjunction spacing")
struct CSLNameConjunctionSpacingTests {
    func style(_ term: String, mode: String = "text", delimiterRule: String = "contextual") throws -> CSLStyle {
        let rule = "<names variable=\"author\"><name form=\"short\" and=\"\(mode)\" delimiter=\" / \" delimiter-precedes-last=\"\(delimiterRule)\"/></names>"
        let locale = "<locale><terms><term name=\"and\">\(term)</term><term name=\"and\" form=\"symbol\">\(term)</term></terms></locale>"
        return try CSLTests().style(rule,bibliography:rule,extra:locale)
    }
    func result(_ style: CSLStyle, families: [String] = ["Alpha","Beta"]) throws -> CSLResult {
        try style.format(items:[CSLEtAlZeroTests().item(families:families)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[("ו&#8200;","Alphaו\u{2008}Beta"),(" ו","Alpha וBeta"),(" and ","Alpha and Beta"),("&#160;&amp;&#160;","Alpha\u{00a0}&\u{00a0}Beta"),(" ","Alpha Beta")])
    func explicitTermBoundariesSupplyBothSidesOfTheConnector(_ example: (String,String)) throws {
        for mode in ["text","symbol"] {
            let output = try result(style(example.0,mode:mode))
            #expect(output.citations[0].plainText() == "[\(example.1)]")
            #expect(output.bibliography[0].body.plainText() == example.1)
        }
        #expect(try result(style("ו&#8200;"),families:["תפוח","תפוז"]).bibliography[0].body.plainText() == "תפוחו\u{2008}תפוז")
    }
    @Test(arguments:["and","as well as","et","και","ו"])
    func termsWithoutBoundaryWhitespaceKeepAutomaticPadding(_ term: String) throws {
        #expect(try result(style(term)).bibliography[0].body.plainText() == "Alpha \(term) Beta")
    }
    @Test(arguments:[(2,"contextual","Alphaו\u{2008}Beta"),(2,"always","Alpha / ו\u{2008}Beta"),(3,"contextual","Alpha / Beta / ו\u{2008}Gamma"),(3,"never","Alpha / Betaו\u{2008}Gamma")])
    func explicitNameDelimitersStillApply(_ example: (Int,String,String)) throws {
        let families = Array(["Alpha","Beta","Gamma"].prefix(example.0))
        #expect(try result(style("ו&#8200;",delimiterRule:example.1),families:families).bibliography[0].body.plainText() == example.2)
    }
    @Test func literalSpacingAndSourceDataSurviveEveryPublicationBackend() throws {
        let source = try CSLEtAlZeroTests().item(families:["Alpha","Beta"]), original = source.fields
        let selected = try style("&#160;&amp;&#160;")
        let formatted = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let nodes = formatted.bibliography[0].body
        let expected: [AdocInline] = [.text("Alpha\u{00a0}&\u{00a0}Beta",span:nil)]
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == HtmlInlineRenderer().render(expected,context:.init()))
        #expect(DocBookInlineRenderer().render(nodes,context:.init()) == DocBookInlineRenderer().render(expected,context:.init()))
        #expect(LatexInlineRenderer().render(nodes,context:.init()) == LatexInlineRenderer().render(expected,context:.init()))
        #expect(try SemanticFlow.runs(nodes,style:.regular).map(\.text).joined() == expected.plainText())
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            _ = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
        }
        #expect(try NativePDFRenderer().render(document).data.starts(with:Data("%PDF".utf8)))
        #expect(source.fields == original)
    }
}
