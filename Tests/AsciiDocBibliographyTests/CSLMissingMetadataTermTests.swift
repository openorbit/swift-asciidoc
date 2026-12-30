// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL missing metadata terms")
struct CSLMissingMetadataTermTests {
    let helper = CSLEnglishLabelTests()
    let rule = #"<group delimiter=" | "><names variable="author"><name/><substitute><text term="anonymous" form="short" text-case="capitalize-first"/></substitute></names><choose><if variable="publisher-place"><text variable="publisher-place"/></if><else><text term="no-place" form="short"/></else></choose><choose><if variable="publisher"><text variable="publisher"/></if><else><text term="no-publisher" form="short"/></else></choose></group>"#
    @Test(arguments:[("anonymous","anonymous","anon."),("no-place","no place","n.p."),("no-publisher","no publisher","n.p.")])
    func termsUseTheirOwnFormsAndNormalFallback(_ example: (String,String,String)) throws {
        for (form,text) in [("long",example.1),("short",example.2),("symbol",example.2),("verb",example.1),("verb-short",example.1)] {
            #expect(try helper.output("<text term=\"\(example.0)\" form=\"\(form)\" plural=\"true\"/>") == text)
        }
    }
    @Test func stylesChooseFallbacksAndPopulatedMetadataTakesPrecedence() throws {
        #expect(try helper.output(rule) == "Anon. | n.p. | n.p.")
        let fields: [String:CSLValue] = ["author":CSLNameLabelTests().people(["Gray"]),"publisher-place":.string("Oxford"),"publisher":.string("A Press")]
        #expect(try helper.output(rule,fields:fields) == "Gray | Oxford | A Press")
        #expect(try helper.output(#"<names variable="author"><name/></names>"#).isEmpty)
        #expect(try helper.output(#"<text variable="publisher"/>"#).isEmpty)
        let guarded = #"<group><text term="no-publisher"/><text variable="publisher"/></group>"#
        #expect(try helper.output(guarded).isEmpty)
    }
    @Test func localOverridesCasingAndExplicitEmptyTermsRemainIndependent() throws {
        let styled = #"<group delimiter=" | "><text term="anonymous" form="short" text-case="capitalize-first"/><text term="no-place" form="short" strip-periods="true" text-case="uppercase"/><text term="no-publisher"/></group>"#
        #expect(try helper.output(styled) == "Anon. | NP | no publisher")
        let locale = #"<locale><terms><term name="anonymous" form="short">unnamed</term><term name="no-place" form="short"/><term name="no-publisher">publisher unknown</term></terms></locale>"#
        #expect(try helper.output(styled,extra:locale) == "Unnamed | publisher unknown")
        #expect(try helper.output(#"<text term="no-publisher" form="short"/>"#,extra:locale) == "n.p.")
        #expect(try helper.output(#"<text term="no-place" form="short" prefix="[" suffix="]"/>"#,extra:locale).isEmpty)
    }
    @Test func anonymousFallbackSupportsSortingWithoutChangingSource() throws {
        let items = try [CSLEmptySortKeyTests().item("missing"),CSLEmptySortKeyTests().item("named",["author":CSLNameLabelTests().people(["Gray"])])]
        let original = items
        let names = #"<names variable="author"><name/><substitute><text term="anonymous" form="short" text-case="capitalize-first"/></substitute></names>"#
        let style = try CSLRepeatedAuthorTests().style(names,sort:#"<sort><key macro="names"/></sort>"#,extra:"<macro name=\"names\">\(names)</macro>")
        let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
        #expect(result.bibliography.map(\.id) == ["missing","named"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Anon.","Gray"])
        #expect(items == original)
    }
    @Test func fallbackTermsReachAllPublicationBackends() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book")])
        let style = try helper.style(rule)
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "Anon. | n.p. | n.p.")
        #expect(result.bibliography[0].body.plainText() == "Anon. | n.p. | n.p.")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"Anon. | n.p. | n.p.").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Anon."))
    }
}
