// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL word capitalization and sentence casing")
struct CSLWordCaseTests {
    func output(_ text: String, form: String, rule: String? = nil, language: String? = nil) throws -> CSLResult {
        let rule = rule ?? "<text variable=\"title\" text-case=\"\(form)\"/>"
        let item = try CSLTitleCaseTests().item(text,language:language)
        return try CSLTests().style(rule,bibliography:rule).format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[("this IS a Pen for iPad","This IS A Pen For iPad"),("“a self-contained study”","“A Self-Contained Study”"),("o'brien and an API","O’brien And An API"),("une étude","Une Étude"),("ßeta study","SSeta Study"),("","")])
    func capitalizeAllPreservesMixedAndUppercaseWords(_ example: (String,String)) throws {
        #expect(try output(example.0,form:"capitalize-all").citations[0].plainText() == (example.0.isEmpty ? "" : "[\(example.1)]"))
    }
    @Test(arguments:[("THE TITLE: A SECOND STORY","The title: a second story"),("the iPad GUIDE","The iPad GUIDE"),("This is a Pen and NASA","This is a Pen and NASA"),("“THE TITLE”","“The title”"),("123 NUMBERS","123 numbers"),("","")])
    func sentenceUsesTheSpecificationMixedCaseRule(_ example: (String,String)) throws {
        #expect(try output(example.0,form:"sentence").citations[0].plainText() == (example.0.isEmpty ? "" : "[\(example.1)]"))
    }
    @Test func newFormsAreNotRestrictedToEnglishAndKeepOwnAffixesLiteral() throws {
        #expect(try output("une étude",form:"capitalize-all",language:"fr").citations[0].plainText() == "[Une Étude]")
        #expect(try output("UNE ÉTUDE",form:"sentence",language:"fr").citations[0].plainText() == "[Une étude]")
        let rule = #"<text variable="title" text-case="capitalize-all" prefix="pre " suffix=" post"/>"#
        #expect(try output("every word",form:"capitalize-all",rule:rule).citations[0].plainText() == "[pre Every Word post]")
    }
    @Test func wordsCrossFontLeavesAndLinksWithoutChangingTheirTargets() {
        let input: [AdocInline] = [.text("an intr",span:nil),.emphasis([.text("oduction",span:nil)],span:nil),.text(" to ",span:nil),.link(target:"https://example.com/swift",text:[.text("swift",span:nil)],span:nil)]
        let result = CSLWordCase.apply(input,form:.capitalizeAll)
        #expect(result.plainText() == "An Introduction To Swift")
        #expect(result[1] == input[1])
        #expect(result[3] == .link(target:"https://example.com/swift",text:[.text("Swift",span:nil)],span:nil))
    }
    @Test func combiningMarksAndCaseExpansionKeepStylesAndProtection() throws {
        let input: [AdocInline] = [.text("e",span:nil),.strong([.text("\u{0301}",span:nil)],span:nil),.text("lan study",span:nil)]
        for form in [CSLWordCase.Form.title,.capitalizeAll,.sentence] {
            let result = CSLWordCase.apply(input,form:form)
            let expected = form == .sentence ? "E\u{0301}lan study" : "E\u{0301}lan Study"
            #expect(result.plainText() == expected)
            #expect(result[1] == input[1])
        }
        let nested = #"<group text-case="uppercase"><text variable="title" text-case="capitalize-all" strip-periods="true"/></group>"#
        #expect(try output("ß..eta <span class='nocase'>x.y</span>",form:"capitalize-all",rule:nested).citations[0].plainText() == "[SSETA xy]")
        let protected = try output("THE <span class='nocase'>eBay</span> TITLE",form:"sentence")
        #expect(protected.citations[0].plainText() == "[The eBay title]")
    }
    @Test func scientificAndCodeSpansKeepTheirCase() {
        let input: [AdocInline] = [.text("NOTES ",span:nil),.mono([.text("iPad",span:nil)],span:nil),.text(" AND ",span:nil),.superscript([.text("mRNA",span:nil)],span:nil),.text(" DATA",span:nil)]
        let result = CSLWordCase.apply(input,form:.sentence)
        #expect(result.plainText() == "Notes iPad and mRNA data")
        #expect(result[1] == input[1])
        #expect(result[3] == input[3])
    }
    @Test func allBackendsAndBibliographiesReceiveWordBasedCasing() throws {
        let rule = #"<text variable="title" text-case="capitalize-all"/>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let item = try CSLTitleCaseTests().item("every word")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Every Word").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Every Word"))
    }
}
