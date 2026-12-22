// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Localized CSL et-al spacing")
struct CSLEtAlSpacingTests {
    func style(_ term: String, first: Int = 1, delimiterRule: String = "contextual", form: String = "short", extraName: String = "", etAl: String = "") throws -> CSLStyle {
        let rule = "<names variable=\"author\"><name form=\"\(form)\" delimiter=\" / \" et-al-min=\"3\" et-al-use-first=\"\(first)\" delimiter-precedes-et-al=\"\(delimiterRule)\" \(extraName)/><et-al \(etAl)/></names>"
        return try CSLTests().style(rule,bibliography:rule,extra:"<locale><terms><term name=\"et-al\">\(term)</term></terms></locale>")
    }
    func output(_ style: CSLStyle, firstFamily: String = "Alpha") throws -> CSLResult {
        try style.format(items:[CSLEtAlZeroTests().item(families:[firstFamily,"Beta","Gamma"])],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:["等","ほか","他"])
    func termScriptControlsTheAutomaticSeparatorForLatinAndAsianNames(_ term: String) throws {
        for family in ["Alpha","王"] {
            let result = try output(style(term),firstFamily:family)
            #expect(result.citations[0].plainText() == "[\(family)\(term)]")
            #expect(result.bibliography[0].body.plainText() == family+term)
        }
        #expect(try output(style("et al."),firstFamily:"王").bibliography[0].body.plainText() == "王 et al.")
    }
    @Test(arguments:[(1,"contextual","Alpha等"),(1,"always","Alpha / 等"),(1,"never","Alpha等"),(2,"contextual","Alpha / Beta / 等"),(2,"always","Alpha / Beta / 等"),(2,"never","Alpha / Beta等")])
    func explicitDelimitersKeepTheirNormalScope(_ example: (Int,String,String)) throws {
        #expect(try output(style("等",first:example.0,delimiterRule:example.1)).bibliography[0].body.plainText() == example.2)
    }
    @Test func invertedNamesStillSelectTheirRequestedDelimiter() throws {
        let people: CSLValue = .array(["Alpha","Beta","Gamma"].map { .object(["family":.string($0),"given":.string("Given")]) })
        let source = try CSLEtAlZeroTests().item(extra:["author":people])
        let selected = try style("等",delimiterRule:"after-inverted-name",form:"long",extraName:#"name-as-sort-order="all""#)
        let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.bibliography[0].body.plainText() == "Alpha, Given / 等")
        #expect(try output(style("等",delimiterRule:"after-inverted-name")).bibliography[0].body.plainText() == "Alpha等")
    }
    @Test(arguments:[("","Alpha"),("&#160;等","Alpha\u{00a0}等"),("&#8200;et al.","Alpha\u{2008}et al."),("et al.","Alpha et al."),("외","Alpha 외")])
    func emptyTermsSuppliedWhitespaceAndOtherWordScriptsKeepTheirOwnPolicy(_ example: (String,String)) throws {
        #expect(try output(style(example.0)).bibliography[0].body.plainText() == example.1)
    }
    @Test func styledTermsKeepTheSameSpacingInPublicationAndNativeLowering() throws {
        let source = try CSLEtAlZeroTests().item(families:["Alpha","Beta","Gamma"]), original = source.fields
        let selected = try style("等",etAl:#"font-weight="bold""#)
        let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let nodes = result.bibliography[0].body
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == "Alpha<strong>等</strong>")
        #expect(DocBookInlineRenderer().render(nodes,context:.init()) == #"Alpha<emphasis role="strong">等</emphasis>"#)
        #expect(LatexInlineRenderer().render(nodes,context:.init()) == #"Alpha\textbf{等}"#)
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        #expect(runs.map(\.text).joined() == "Alpha等")
        #expect(runs.last?.style == .bold)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? "Alpha<strong>等</strong>" : backend == .docbook5 ? #"Alpha<emphasis role="strong">等</emphasis>"# : #"Alpha\textbf{等}"#))
        }
        #expect(source.fields == original)
    }
}
