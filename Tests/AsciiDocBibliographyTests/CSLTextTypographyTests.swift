// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL prose apostrophes")
struct CSLTextTypographyTests {
    let helper = CSLEnglishLabelTests()
    @Test func proseUsesTypographicWordApostrophesAndKeepsOtherMarks() throws {
        let title = #"Let's read d'Artagnan's study: 'quoted', authors' notes, 'tis, '90s, 5'6", 3's and l’esprit."#
        let expected = #"Let’s read d’Artagnan’s study: “quoted,” authors' notes, 'tis, '90s, 5'6", 3's and l’esprit."#
        #expect(try helper.output(#"<text variable="title"/>"#,fields:["title":.string(title)]) == expected)
        #expect(try helper.output(#"<text variable="publisher"/>"#,fields:["publisher":.string("O'Vale Press")]) == "O’Vale Press")
    }
    @Test func shortAliasesAndFallbackVariablesUseTheSelectedProseField() throws {
        let fields: [String:CSLValue] = ["title":.string("A reader's study"),"shortTitle":.string("Reader's"),"journalAbbreviation":.string("O'Vale J.")]
        #expect(try helper.output(#"<text variable="title" form="short"/>"#,fields:fields) == "Reader’s")
        #expect(try helper.output(#"<text variable="container-title-short"/>"#,fields:fields) == "O’Vale J.")
        #expect(try helper.output(#"<text variable="abstract title"/>"#,fields:fields) == "A reader’s study")
    }
    @Test func typographyCrossesFontBoundariesAndPreservesProtectedCase() throws {
        let title = "<span class='nocase'>iPad<b>'</b>s</span> <i>l</i>'étude e<i>\u{301}</i>'cole can&#39;t &amp;lt;b&amp;gt;"
        let rule = #"<text variable="title" text-case="uppercase"/>"#
        let style = try helper.style(rule)
        let item = try CSLInputMarkupTests().item(title)
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "iPad’s L’ÉTUDE E\u{301}’COLE CAN’T &LT;B&GT;")
        let html = HtmlInlineRenderer().render(result.citations[0],context:.init())
        #expect(html.contains("<strong>’</strong>"))
        #expect(html.contains("<em>L</em>’ÉTUDE"))
        #expect(item["title"] == .string(title))
    }
    @Test func styleQuotesKeepTheirLocaleAndApostrophesKeepTheirOwnGlyph() throws {
        let locale = #"<locale><terms><term name="open-inner-quote">‹</term><term name="close-inner-quote">›</term></terms></locale>"#
        let rule = #"<text variable="title" quotes="true"/>"#
        #expect(try helper.output(rule,fields:["title":.string("A 'reader's <i>study</i>'")],extra:locale) == "“A ‹reader’s study›”")
    }
    @Test func identifiersLocatorsNamesAndOccurrenceAffixesKeepTheirExistingRules() throws {
        let fields: [String:CSLValue] = ["URL":.string("https://example.org/a'b"),"DOI":.string("10.123/a'b"),"citation-label":.string("a'b")]
        for variable in ["URL","DOI","citation-label"] {
            #expect(try helper.output("<text variable=\"\(variable)\"/>",fields:fields) == fields[variable]?.string)
        }
        #expect(try helper.output(#"<text variable="locator"/>"#,value:"O'Vale",label:"sub-verbo") == "O'Vale")
        #expect(try helper.output(#"<text value="Don't"/>"#) == "Don't")
        let item = try CSLYearSuffixTests().item("a",title:"Don't",extra:["author":.array([.object(["literal":.string("O'Vale Society")])])])
        let style = try helper.style(#"<text variable="title"/>"#)
        let citation = CSLCitation(items:[.init(id:"a",prefix:"reader's ",suffix:" author's")])
        #expect(try style.format(items:[item],citations:[citation],linkCitations:false).citations[0].plainText() == "reader's Don’t author's")
        #expect(citation.items[0].prefix == "reader's ")
        let names = try helper.style(#"<names variable="author"><name/></names>"#)
        #expect(try names.format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0].plainText() == "O'Vale Society")
    }
    @Test func equivalentApostrophesDisambiguateUsingTheirDisplayedText() throws {
        let records = try [CSLYearSuffixTests().item("a",title:"Don't"),CSLYearSuffixTests().item("b",title:"Don’t")]
        let style = try CSLYearSuffixTests().style(#"<text variable="title"/><text variable="year-suffix"/>"#,bibliography:#"<text variable="title"/><text variable="year-suffix"/>"#)
        #expect(try CSLYearSuffixTests().format(records,style:style).citations[0].plainText() == "Don’ta; Don’tb")
    }
    @Test func typographyIsSharedAcrossCitationsBibliographyAndAllBackends() throws {
        let source = try CSLInputMarkupTests().item("Let's <i>read</i>"), original = source.fields
        let style = try helper.style(#"<text variable="title"/>"#)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "Let’s read")
        #expect(result.bibliography[0].body.plainText() == "Let’s read")
        #expect(source.fields == original)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"Let’s ").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Let’s"))
    }
}
