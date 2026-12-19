// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL nested group and macro suppression")
struct CSLNestedGroupTests {
    func item(_ fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try .init(fields:fields.merging(["id":.string("a"),"type":.string("book")],uniquingKeysWith:{ _,new in new }))
    }
    func output(_ body: String, fields: [String:CSLValue] = [:], extra: String = "") throws -> String {
        let style = try CSLTests().style("<text value=\"Keep\"/>"+body,extra:extra)
        return try style.format(items:[item(fields)],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText()
    }
    @Test func nonemptyLiteralGroupsActivateTheirEnclosingGroups() throws {
        let nested = #"<group prefix="(" suffix=")"><text variable="title"/><group prefix="[" suffix="]"><text value="note"/></group></group>"#
        #expect(try output(nested) == "[Keep([note])]")
        let direct = #"<group prefix="(" suffix=")"><text variable="title"/><text value="note"/></group>"#
        #expect(try output(direct) == "[Keep]")
        let conditional = #"<group prefix="(" suffix=")"><text variable="title"/><choose><if type="book"><group><text value="note"/></group></if></choose></group>"#
        #expect(try output(conditional) == "[Keep(note)]")
    }
    @Test func nonemptyMacrosActivateGroupsAndSuppressTheirOwnEmptyVariables() throws {
        let extra = #"<macro name="literal"><text value="note"/></macro><macro name="publisher"><text term="in" suffix=" "/><text variable="publisher"/></macro>"#
        let literal = #"<group prefix="(" suffix=")"><text variable="title"/><text macro="literal"/></group>"#
        #expect(try output(literal,extra:extra) == "[Keep(note)]")
        let publisher = #"<text macro="publisher" prefix="(" suffix=")"/>"#
        #expect(try output(publisher,extra:extra) == "[Keep]")
        #expect(try output(publisher,fields:["publisher":.string("Press")],extra:extra) == "[Keep(in Press)]")
        let outer = #"<group prefix="(" suffix=")"><text variable="title"/><text macro="publisher"/></group>"#
        #expect(try output(outer,extra:extra) == "[Keep]")
        #expect(try output(outer,fields:["publisher":.string("Press")],extra:extra) == "[Keep(in Press)]")
    }
    @Test func emptyTermsAndEmptyVariableCallsKeepDistinctSuppressionSemantics() throws {
        let locale = #"<locale><terms><term name="empty"></term></terms></locale>"#
        let emptyLiteral = #"<group prefix="(" suffix=")"><text value="caption"/><group prefix="!" suffix="!"><text term="empty"/></group></group>"#
        #expect(try output(emptyLiteral,extra:locale) == "[Keep(caption)]")
        let emptyVariable = #"<group prefix="(" suffix=")"><text value="caption"/><group prefix="!" suffix="!"><text variable="URL"/></group></group>"#
        #expect(try output(emptyVariable) == "[Keep]")
        let emptyMacro = #"<macro name="empty"><text term="empty"/></macro>"#
        let missing = #"<group prefix="(" suffix=")"><text variable="title"/><text macro="empty" prefix="!" suffix="!"/></group>"#
        #expect(try output(missing,extra:locale+emptyMacro) == "[Keep]")
    }
    @Test func emptyChildrenDoNotAddDelimitersOrChangeExplicitTermSubstitution() throws {
        let locale = #"<locale><terms><term name="editor"></term><term name="author">UNWANTED</term></terms></locale>"#
        let substitution = #"<group delimiter=" "><group><text value="Content:"/></group><names variable="translator"><substitute><text term="editor"/><text term="author"/></substitute></names></group>"#
        #expect(try output(substitution,extra:locale) == "[KeepContent:]")
        let children = #"<group delimiter="/"><text value="A"/><text term="editor"/><text value="B"/></group>"#
        #expect(try output(children,extra:locale) == "[KeepA/B]")
    }
    @Test func nestedOutputKeepsRichFormattingCaseProtectionAndMarginLabels() throws {
        let body = #"<group prefix="(" suffix=")" delimiter=" " text-case="uppercase"><text variable="title"/><group font-style="italic"><text value="note"/></group></group>"#
        let style = try CSLTests().style(body,bibliography:body)
        let result = try style.format(items:[item(["title":.string("<span class='nocase'>eBay</span>")])],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[(eBay <em>NOTE</em>)]")
        let bibliography = #"<group><text variable="title"/><group display="left-margin"><text value="7"/></group><text value="Body"/></group>"#
        let margins = try CSLTests().style(#"<text value="Keep"/>"#,bibliography:bibliography).format(items:[item()],citations:[.init(items:[.init(id:"a")])])
        #expect(margins.bibliography[0].label.plainText() == "7")
        #expect(margins.bibliography[0].body.plainText() == "Body")
    }
    @Test(arguments:[false,true])
    func suppressedMacrosHaveEmptySortKeys(_ descending: Bool) throws {
        let items = try [CSLEmptySortKeyTests().item("missing"),CSLEraDateTests().item("present",[[2000]])]
        let macro = #"<text value="in "/><date variable="issued"><date-part name="year"/></date>"#
        let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
        let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
        #expect(result.citations[0].plainText() == "present, missing")
        #expect(result.bibliography.map(\.id) == ["present","missing"])
    }
    @Test func literalNestedGroupsReachAllBackendsAndBibliographies() throws {
        let body = #"<group><text variable="title"/><group><text value="Nested survives"/></group></group>"#
        let style = try CSLTests().style(body,bibliography:body)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Nested survives").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Nested survives"))
    }
}
