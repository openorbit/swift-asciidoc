// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Balanced quotes in CSL prose")
struct CSLProseQuoteTests {
    let helper = CSLEnglishLabelTests()
    @Test(arguments:[
        ("A 'study'","A “study”"),
        ("He said \"a 'small' study\"","He said “a ‘small’ study”"),
        ("'Nobody Knows You're a Dog': Report","“Nobody Knows You’re a Dog”: Report"),
        ("Say 'Hello', then go","Say “Hello,” then go"),
        ("A 'broken quote","A 'broken quote"),
        ("5\" by 7\" panel","5\" by 7\" panel"),
        ("'tis a 'study'","'tis a “study”")])
    func pairsUseLocaleLevelsAndKeepUnmatchedMarks(_ example: (String,String)) throws {
        #expect(try helper.output(#"<text variable="title"/>"#,fields:["title":.string(example.0)]) == example.1)
    }
    @Test func inputPairsAndGeneratedPairsUseOneConsistentNestingDepth() throws {
        let fields: [String:CSLValue] = ["title":.string("A 'study'")]
        #expect(try helper.output(#"<text variable="title" quotes="false"/>"#,fields:fields) == "A “study”")
        #expect(try helper.output(#"<text variable="title" quotes="true"/>"#,fields:fields) == "“A ‘study’”")
        let body = #"<text macro="m" quotes="true"/>"#, macro = #"<macro name="m"><text variable="title"/></macro>"#
        #expect(try helper.output(body,fields:fields,extra:macro) == "“A ‘study’”")
    }
    @Test func localizedLongTermsKeepProtectedCaseAndEachDelimitersFont() throws {
        let locale = #"<locale><terms><term name="open-quote">[[</term><term name="close-quote">]]</term><term name="open-inner-quote">{</term><term name="close-inner-quote">}</term></terms></locale>"#
        let title = #"<b>'</b><span class="nocase">iPad</span> <i>study'</i>"#
        let style = try helper.style(#"<text variable="title" text-case="uppercase" suffix="."/>"#,extra:locale)
        let source = try CSLInputMarkupTests().item(title)
        let nodes = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0]
        #expect(nodes.plainText() == "[[iPad STUDY.]]")
        let html = HtmlInlineRenderer().render(nodes,context:.init())
        #expect(html.contains("<strong>[[</strong>"))
        #expect(html.contains("<em>STUDY.]]</em>"))
        let outside = locale.replacingOccurrences(of:"<terms>",with:#"<style-options punctuation-in-quote="false"/><terms>"#)
        #expect(try helper.output(#"<text variable="title" suffix="."/>"#,fields:["title":.string("A 'study'")],extra:outside) == "A [[study]].")
    }
    @Test func fieldsAffixesAndIdentifiersStayIndependent() throws {
        let fields: [String:CSLValue] = ["title":.string("A 'broken"),"container-title":.string("pair'"),"URL":.string("https://example.org/'study'")]
        #expect(try helper.output(#"<group delimiter=" | "><text variable="title"/><text variable="container-title"/></group>"#,fields:fields) == "A 'broken | pair'")
        #expect(try helper.output(#"<text variable="URL"/>"#,fields:fields) == "https://example.org/'study'")
        #expect(try helper.output(#"<text value="'literal'"/>"#) == "'literal'")
        #expect(try helper.output(#"<text variable="title" prefix="'prefix' " suffix=" 'suffix'"/>"#,fields:["title":.string("A 'study'")]) == "'prefix' A “study” 'suffix'")
        let source = try CSLInputMarkupTests().item("A 'study'")
        let result = try helper.style(#"<text variable="title"/>"#).format(items:[source],citations:[.init(items:[.init(id:"a",prefix:"'see' ",suffix:" 'also'")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "“see” A “study” “also”")
    }
    @Test func aliasesAndDisplayDisambiguationUseNormalizedPairs() throws {
        #expect(try helper.output(#"<text variable="title" form="short"/>"#,fields:["title":.string("Original"),"shortTitle":.string("A 'study'")]) == "A “study”")
        let records = try [CSLYearSuffixTests().item("a",title:"A 'study'"),CSLYearSuffixTests().item("b",title:"A “study”")]
        let body = #"<text variable="title"/><text variable="year-suffix"/>"#
        let result = try CSLYearSuffixTests().format(records,style:CSLYearSuffixTests().style(body,bibliography:body))
        #expect(result.citations[0].plainText() == "A “study”a; A “study”b")
    }
    @Test func deepMacrosAndAllBackendsKeepPairsAndCitationLinks() throws {
        var macros = #"<macro name="m0"><text variable="title"/></macro>"#
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let source = try CSLInputMarkupTests().item("A '<i>study</i>'"), original = source.fields
        let style = try helper.style(#"<text macro="m12"/>"#,extra:macros)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "A “study”")
        #expect(result.bibliography[0].body.plainText() == "A “study”")
        #expect(source.fields == original)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("“"))
            #expect(output.contains("”"))
            #expect(output.contains(backend == .html5 ? "class=\"xref\"" : "<link linkend="))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("“"))
    }
}
