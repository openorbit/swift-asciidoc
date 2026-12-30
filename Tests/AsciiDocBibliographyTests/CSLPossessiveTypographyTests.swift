// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Trailing possessive apostrophes in CSL prose")
struct CSLPossessiveTypographyTests {
    let helper = CSLEnglishLabelTests()
    @Test(arguments:[
        ("Authors' notes", "Authors’ notes"), ("James'", "James’"),
        ("HIS' Years", "HIS’ Years"), ("(editors'), readers'—notes", "(editors’), readers’—notes"),
        ("5'6\" and 1990s' and s'", "5'6\" and 1990s' and s'"),
        ("A 'broken quote and pair'", "A “broken quote and pair”"),
        ("pair' and 'tis", "pair' and 'tis"), ("authors’ notes", "authors’ notes")])
    func boundedPossessivesKeepOtherUnmatchedAndNumericMarks(_ example: (String,String)) throws {
        #expect(try helper.output(#"<text variable="title"/>"#,fields:["title":.string(example.0)]) == example.1)
    }
    @Test func balancedQuotesStillUseLocaleDepthAndDelimiterFonts() throws {
        let locale = #"<locale><terms><term name="open-quote">[[</term><term name="close-quote">]]</term><term name="open-inner-quote">{</term><term name="close-inner-quote">}</term></terms></locale>"#
        #expect(try helper.output(#"<text variable="title"/>"#,fields:["title":.string("'authors' and James' 'study'")],extra:locale) == "[[authors]] and James’ [[study]]")
        #expect(try helper.output(#"<text variable="title" quotes="true"/>"#,fields:["title":.string("'authors' and James' notes")],extra:locale) == "[[{authors} and James’ notes]]")
    }
    @Test func richBoundariesEntitiesAndCaseProtectionSurviveNormalization() throws {
        let title = #"author<i>s</i><b>'</b> <span class="nocase">iPads&#39;</span> notes"#
        let source = try CSLInputMarkupTests().item(title), original = source.fields
        let result = try helper.style(#"<text variable="title" text-case="uppercase"/>"#).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "AUTHORS’ iPads’ NOTES")
        let html = HtmlInlineRenderer().render(result.citations[0],context:.init())
        #expect(html.contains("<em>S</em><strong>’</strong>"))
        #expect(source.fields == original)
    }
    @Test func identifiersAffixesAndNamesKeepTheirSeparatePolicies() throws {
        for variable in ["URL","DOI","citation-label"] {
            #expect(try helper.output("<text variable=\"\(variable)\"/>",fields:[variable:.string("authors'")]) == "authors'")
        }
        #expect(try helper.output(#"<text variable="locator"/>"#,value:"authors'",label:"sub-verbo") == "authors'")
        #expect(try helper.output(#"<text value="authors'"/>"#) == "authors'")
        let source = try CSLInputMarkupTests().item("authors'")
        let citation = CSLCitation(items:[.init(id:"a",prefix:"readers' ",suffix:" editors'")])
        let result = try helper.style(#"<text variable="title"/>"#).format(items:[source],citations:[citation],linkCitations:false)
        #expect(result.citations[0].plainText() == "readers' authors’ editors'")
        #expect(citation.items[0].prefix == "readers' ")
        let corporation = try CSLYearSuffixTests().item("a",extra:["author":.array([.object(["literal":.string("Authors' Society")])])])
        let names = try helper.style(#"<names variable="author"/>"#).format(items:[corporation],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(names.citations[0].plainText() == "Authors' Society")
    }
    @Test func aliasesAndAmbiguityProbesUseTheSameDisplayWhileSourcesStayRaw() throws {
        #expect(try helper.output(#"<text variable="title" form="short"/>"#,fields:["title":.string("Full title"),"shortTitle":.string("Authors' notes")]) == "Authors’ notes")
        let records = try [CSLYearSuffixTests().item("a",title:"Authors' notes"),CSLYearSuffixTests().item("b",title:"Authors’ notes")]
        let original = records.map(\.fields)
        let body = #"<text variable="title"/><text variable="year-suffix"/>"#
        let result = try CSLYearSuffixTests().format(records,style:CSLYearSuffixTests().style(body,bibliography:body))
        #expect(result.citations[0].plainText() == "Authors’ notesa; Authors’ notesb")
        #expect(records.map(\.fields) == original)
    }
    @Test func possessivesReachEveryPublicationBackend() throws {
        let source = try CSLInputMarkupTests().item("Authors' notes")
        let style = try helper.style(#"<text variable="title"/>"#)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"Authors’ notes").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Authors’ notes"))
    }
}
