// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL capitalization of the first word")
struct CSLFirstWordCaseTests {
    let helper = CSLWordCaseTests()
    @Test(arguments:[("a study of iPad","A study of iPad"),("iPad study","iPad study"),("eBay","eBay"),("NASA study","NASA study"),("“a study”","“A study”"),("  (a study)","  (A study)"),("123 a study","123 a study"),("2d study","2d study"),("a-b study","A-b study"),("ßeta study","SSeta study"),("","")])
    func onlyTheFirstLowercaseWordChanges(_ example: (String,String)) throws {
        let result = try helper.output(example.0,form:"capitalize-first")
        #expect(result.citations[0].plainText() == (example.0.isEmpty ? "" : "[\(example.1)]"))
        #expect(result.bibliography[0].body.plainText() == example.1)
    }
    @Test func firstWordsCanCrossFontLeavesAndLinks() {
        let lower: [AdocInline] = [.emphasis([.text("( ",span:nil)],span:nil),.text("intr",span:nil),.strong([.text("oduction",span:nil)],span:nil),.text(" to iPad",span:nil)]
        let result = CSLWordCase.apply(lower,form:.capitalizeFirst)
        #expect(result.plainText() == "( Introduction to iPad")
        #expect(result[0] == lower[0] && result[2] == lower[2])
        let mixed: [AdocInline] = [.text("i",span:nil),.emphasis([.text("Pad",span:nil)],span:nil),.text(" study",span:nil)]
        #expect(CSLWordCase.apply(mixed,form:.capitalizeFirst) == mixed)
        let linked: [AdocInline] = [.link(target:"https://example.com/swift",text:[.text("swift",span:nil)],span:nil),.text(" study",span:nil)]
        #expect(CSLWordCase.apply(linked,form:.capitalizeFirst)[0] == .link(target:"https://example.com/swift",text:[.text("Swift",span:nil)],span:nil))
    }
    @Test func protectedFirstWordsDoNotAdvanceCapitalizationToLaterWords() throws {
        for text in [#"<span class="nocase">lower</span> word"#,#"lo<span class="nocase">wer</span> word"#,#"<sup>lower</sup> word"#,#"<sub>lower</sub> word"#] {
            #expect(try helper.output(text,form:"capitalize-first").citations[0].plainText() == "[lower word]")
        }
        let code: [AdocInline] = [.mono([.text("lower",span:nil)],span:nil),.text(" word",span:nil)]
        #expect(CSLWordCase.apply(code,form:.capitalizeFirst) == code)
        let nested = #"<group text-case="uppercase"><text variable="title" text-case="capitalize-first" strip-periods="true"/></group>"#
        #expect(try helper.output(#"ßeta <span class="nocase">x.y</span>"#,form:"capitalize-first",rule:nested).citations[0].plainText() == "[SSETA xy]")
    }
    @Test func combiningMarksKeepTheirStylesAndLocaleSelectsTheInitial() throws {
        let input: [AdocInline] = [.text("e",span:nil),.strong([.text("\u{0301}",span:nil)],span:nil),.text("lan study",span:nil)]
        let result = CSLWordCase.apply(input,form:.capitalizeFirst)
        #expect(result.plainText() == "E\u{0301}lan study")
        #expect(result[1] == input[1])
        #expect(try helper.output("iki ılık",form:"capitalize-first",language:"tr").citations[0].plainText() == "[İki ılık]")
        #expect(try helper.output("iPad çalışması",form:"capitalize-first",language:"tr").citations[0].plainText() == "[iPad çalışması]")
        #expect(try helper.output("une étude",form:"capitalize-first",language:"fr").citations[0].plainText() == "[Une étude]")
    }
    @Test func strippingPeriodsAndStyleAffixesUseTheirOwnScopes() throws {
        let rule = #"<text variable="title" text-case="capitalize-first" strip-periods="true" prefix="pre " suffix=" post"/>"#
        #expect(try helper.output("... a study",form:"capitalize-first",rule:rule).citations[0].plainText() == "[pre  A study post]")
        let layout = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout text-case="capitalize-first" prefix="( " suffix=")"><text variable="title"/></layout></citation></style>"#)
        let item = try CSLTitleCaseTests().item("a study")
        #expect(try layout.format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "( A study)")
    }
    @Test func sourceMetadataAndAllBackendsRetainMixedCaseWhileCapitalizingQuotedLowercase() throws {
        let items = try [CSLTitleCaseTests().item("“a study”")]
        let original = items
        let rule = #"<text variable="title" text-case="capitalize-first"/>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"“A study”").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("A study"))
        #expect(items == original)
    }
}
