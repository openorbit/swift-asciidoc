// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography block layout")
struct CSLBlockLayoutTests {
    let helper = CSLYearSuffixTests()
    let heading = #"<group display="block"><names variable="author"><name form="short" font-weight="bold"/></names></group>"#
    let row = #"<date variable="issued" display="left-margin"><date-part name="year"/></date><text variable="title" display="right-inline"/>"#
    func style(_ body: String? = nil, options: String = #"subsequent-author-substitute="""#, layout: String = "", macros: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(macros)<citation><layout><text variable=\"title\"/></layout></citation><bibliography \(options)><layout \(layout)>\(body ?? heading+row)</layout></bibliography></style>")
    }
    func records() throws -> [CSLItem] { try [helper.item("a",title:"Alpha"),helper.item("b",title:"Beta",year:2001),helper.item("c",title:"Gamma",year:1999,family:"Chen")] }
    func document(_ items: [CSLItem], style: CSLStyle) throws -> AdocDocument {
        try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)]).process(AdocParser().parse(text:"See cite:["+items.map(\.id).joined(separator:",")+"].\n\nbibliography::[]"))
    }
    @Test func fullWidthHeadingsPrecedeLabelRowsAndRepeatedNamesDisappear() throws {
        let records = try records(), original = records
        let result = try helper.format(records,style:style())
        #expect(result.bibliography.map { $0.parts.count } == [2,1,2])
        #expect(result.bibliography[0].parts.map(\.fullWidth) == [true,false])
        #expect(result.bibliography[0].parts[0].body.plainText() == "Gray")
        #expect(result.bibliography[0].parts[1].label.plainText() == "2000")
        #expect(result.bibliography[1].parts[0].body.plainText() == "Beta")
        #expect(result.bibliography[2].parts[0].body.plainText() == "Chen")
        #expect(result.bibliography[0].body.plainText() == "Gray\n2000 Alpha")
        #expect(result.citations.map { $0.plainText() } == ["AlphaBetaGamma"])
        #expect(records == original)
    }
    @Test func emptyBlocksAreOmittedAndStandaloneMarginsUseFullWidth() throws {
        let body = #"<text variable="abstract" display="block" prefix="[" suffix="]"/><text variable="title" display="block"/><text variable="publisher" display="left-margin"/>"#
        let result = try helper.format([helper.item("a",title:"Alpha",extra:["publisher":.string("A Press")])],style:style(body))
        #expect(result.bibliography[0].parts.count == 2)
        #expect(result.bibliography[0].parts.allSatisfy { $0.fullWidth })
        #expect(result.bibliography[0].parts.map { $0.body.plainText() } == ["Alpha","A Press"])
    }
    @Test func childQuotesAndLayoutAffixesRetainTheirOwnPunctuationAndFonts() throws {
        let body = heading + #"<text variable="title" display="right-inline" quotes="true" font-style="italic"/>"#
        let entry = try helper.format([helper.item("a",title:"Study")],style:style(body,layout:#"prefix="[" suffix=".]""#)).bibliography[0]
        #expect(entry.parts.map { $0.body.plainText() } == ["[Gray","“Study.”]"])
        #expect(HtmlInlineRenderer().render(entry.parts[1].body,context:.init()).contains("<em>Study.</em>"))
        let global = try helper.format([helper.item("a")],style:style(layout:#"font-style="italic""#)).bibliography[0]
        #expect(HtmlInlineRenderer().render(global.parts[1].label,context:.init()).contains("<em>2000</em>"))

    }
    @Test func transparentDeepMacrosPreserveDisplayFields() throws {
        var macros = "<macro name=\"m0\">\(heading)\(row)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        #expect(try helper.format(records(),style:style(#"<text macro="m12"/>"#,macros:macros)).bibliography[0].parts.count == 2)
    }
    @Test(arguments:[
        #"<group display="block"><text variable="title" display="left-margin"/></group>"#,
        #"<group text-case="uppercase"><text variable="title" display="block"/></group>"#,
        #"<group quotes="true"><text variable="title" display="block"/></group>"#])
    func unsupportedCompoundLayoutsFailAtLoad(_ body: String) throws {
        #expect(throws:CSLError.self) { try style(body) }
        #expect(throws:CSLError.self) { try style(options:#"second-field-align="flush""#) }
        #expect(throws:CSLError.self) { try style(layout:#"text-case="uppercase""#) }
    }
    @Test func publicationTemplatesKeepTheOrderedPartsAndEntryAnchor() throws {
        let document = try document(records(),style:style())
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            if backend == .latex {
                #expect(output.contains("\\par\\noindent"))
                #expect(output.contains("csl--61"))
                #expect(output.contains("Alpha"))
                continue
            }
            #expect(output.contains("id=\"csl--61\""))
            #expect(output.components(separatedBy:"csl-block").count == 3)
            #expect(output.contains("2000"))
            #expect(output.contains("Alpha"))
            if backend == .html5 { #expect(output.contains("grid-template-columns:max-content minmax(0,1fr)")) }
            else { #expect(output.contains("<bibliodiv role=\"csl-entry\"")) }
        }
    }
    @Test func nativeHeadingsUseTheMarginAndRowsShareOneGutter() throws {
        let output = try NativePDFRenderer().render(document(records(),style:style()))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let entries = layout.bibliographyEntries
        #expect(entries.map { $0.paragraphs.count } == [2,1,2])
        let first = entries[0].lineIndices.map { layout.lines[$0] }
        let second = entries[1].lineIndices.map { layout.lines[$0] }
        #expect(first[0].logicalText == "Gray")
        #expect(first[0].x < first[1].x)
        #expect(first[1].x == second[0].x)
        #expect(first[1].marker?.text == "2000")
        #expect(second[0].marker?.text == "2001")
        #expect(first[0].runs.contains { $0.style == .bold })
    }
    @Test func longEntriesPaginateWithoutLosingTheirHeadingOrLabel() throws {
        let long = (0..<180).map { "word\($0)" }.joined(separator:" ")
        let item = try helper.item("a",title:long)
        let geometry = NativePDFPageGeometry(width:320,height:260,left:30,right:30,top:30,bottom:30)
        let output = try NativePDFRenderer(options:.init(pageGeometry:geometry)).render(document([item],style:style()))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let entry = try #require(layout.bibliographyEntries.first)
        let lines = entry.lineIndices.map { layout.lines[$0] }
        #expect(Set(lines.map(\.page)).count > 1)
        #expect(lines.filter { $0.logicalText == "Gray" }.count == 1)
        #expect(lines.filter { $0.marker?.text == "2000" }.count == 1)
        let text = lines.map(\.logicalText).joined(separator:" ").replacingOccurrences(of:"\u{00AD}",with:"")
        #expect(text.contains("word179"))
    }
    @Test func expandingMacroGraphsRespectTheDisplayFieldBudget() throws {
        var macros = #"<macro name="m0"><text variable="title" display="block"/></macro>"#
        for n in 1...20 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/><text macro=\"m\(n-1)\"/></macro>" }
        #expect(throws:CSLError.self) { try style(#"<text macro="m20"/>"#,macros:macros) }
    }

    @Test func omittedHeadingsRemoveOnlyTheLeadingStyleSpace() throws {
        let spaced = heading + #"<date variable="issued" display="left-margin" prefix=" "><date-part name="year"/></date><text variable="title" display="right-inline"/>"#
        let entries = try helper.format(records(),style:style(spaced)).bibliography
        #expect(entries[0].parts[1].label.plainText() == " 2000")
        #expect(entries[1].parts[0].label.plainText() == "2001")
        let source = try helper.item("a",title:" raw",extra:["author":.array([]),"publisher":.string("Body")])
        let raw = heading + #"<text variable="title" display="left-margin"/><text variable="publisher" display="right-inline"/>"#
        #expect(try helper.format([source],style:style(raw)).bibliography[0].parts[0].label.plainText() == " raw")
    }

    @Test func mixedLegacyItemsAreNotDroppedByStructuredTemplates() throws {
        var document = try document(records(),style:style())
        guard case .list(var list) = document.blocks[1] else { Issue.record("Missing bibliography"); return }
        list.items.append(.init(marker:"*",principal:.init(inlines:[.text("Legacy continuation",span:nil)]),id:"legacy"))
        document.blocks[1] = .list(list)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Legacy continuation"))
            #expect(output.contains("id=\"legacy\""))
        }
    }

    @Test func sharedDisplayMacrosDoNotRemoveCitationText() throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"entry\">\(heading)\(row)</macro><citation><layout><text macro=\"entry\"/></layout></citation><bibliography><layout><text macro=\"entry\"/></layout></bibliography></style>"
        let result = try helper.format([helper.item("a",title:"Alpha")],style:CSLStyle(xml:xml))
        #expect(result.citations[0].plainText() == "Gray2000Alpha")
        #expect(result.bibliography[0].citation.plainText() == "Gray2000Alpha")
        #expect(result.bibliography[0].parts[1].label.plainText() == "2000")
        let sortXML = xml.replacingOccurrences(of:"<bibliography><layout>",with:"<bibliography><sort><key macro=\"entry\"/></sort><layout>")
            .replacingOccurrences(of:row,with:#"<number variable="edition" display="left-margin"/><text variable="title" display="right-inline"/>"#)
        let records = try [helper.item("a",title:"Zebra",extra:["edition":.number(1)]),helper.item("b",title:"Alpha",extra:["edition":.number(2)])]
        #expect(try helper.format(records,style:CSLStyle(xml:sortXML)).bibliography.map(\.id) == ["a","b"])
    }

}
