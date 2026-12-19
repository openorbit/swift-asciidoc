// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL rich personal-name initialization")
struct CSLRichNameInitializationTests {
    let helper = CSLInitializedParticleTests()
    func html(_ value: CSLResult) -> String { HtmlInlineRenderer().render(value.citations[0],context:.init()) }
    @Test(arguments:[("<b>John</b> Quiggly","<strong>J.</strong> Q. Gray"),("<b>John</b>-Quiggly","<strong>J.</strong>-Q. Gray"),("<b>J</b> Q","<strong>J.</strong> Q. Gray"),("<b>J</b>-Q","<strong>J.</strong>-Q. Gray"),("<b>John Quiggly</b>","<strong>J. Q.</strong> Gray")])
    func initialsAndPunctuationKeepTheSourceFont(_ example: (String,String)) throws {
        let result = try helper.format(example.0)
        #expect(html(result) == example.1)
        #expect(result.bibliography[0].body == result.citations[0])
        #expect(result.bibliography[0].citation == result.citations[0])
    }
    @Test func compoundsParticlesAndInitializeFalseRetainTheirOwnRules() throws {
        #expect(html(try helper.format("<b>Jean-Luc</b>",hyphenate:false)) == "<strong>J. L.</strong> Gray")
        #expect(html(try helper.format("<b>Jean-luc</b>")) == "<strong>J.</strong> Gray")
        #expect(html(try helper.format("<b>John</b> de <i>Peter</i>")) == "<strong>J.</strong> de <em>P.</em> Gray")
        #expect(html(try helper.format("<b>John</b> Q",initialize:false)) == "<strong>John</strong> Q. Gray")
        #expect(html(try helper.format("<b>Ph.M.</b> E",initialize:false)) == "<strong>Ph. M.</strong> E. Gray")
    }
    @Test func multiLetterInitialsAndCombiningMarksKeepIndividualLeafStyles() throws {
        #expect(html(try helper.format("T<b>S</b>erendorjiin")) == "T<strong>s.</strong> Gray")
        let result = try helper.format("E<i>\u{301}</i>mile")
        #expect(result.citations[0].plainText() == "É. Gray")
        #expect(html(result) == "E<em>\u{301}</em>. Gray")
    }
    @Test func sourceCaseProtectionSurvivesInitializationAndNamePartFormatting() throws {
        let part = #"<name-part name="given" text-case="uppercase"/>"#
        let result = try helper.format("<span class='nocase'>eBay</span> de <b>John</b>",name:part)
        #expect(result.citations[0].plainText() == "eBay DE J. Gray")
        #expect(html(result) == "eBay DE <strong>J.</strong> Gray")
        let affixed = try helper.format("<b>John</b> Quiggly",name:#"<name-part name="given" font-style="italic" prefix="[" suffix="]"/>"#)
        #expect(html(affixed) == "[<em><strong>J.</strong> Q.</em>] Gray")
    }
    @Test(arguments:[("","JP"),(".","J.P."),("&#160;","J\u{00a0}P")])
    func literalSeparatorsKeepTheirSpacingAndSourceFont(_ example: (String,String)) throws {
        let result = try helper.format("<b>John Peter</b>",mark:example.0)
        #expect(result.citations[0].plainText() == example.1+" Gray")
        #expect(html(result) == "<strong>\(example.1)</strong> Gray")
    }
    @Test func generatedTerminatorsStayLiteralAndEntitiesDecodeOnce() throws {
        #expect(html(try helper.format("<b>John</b> Peter",mark:"&lt;x&gt;")) == "<strong>J&lt;x&gt;</strong>P&lt;x&gt; Gray")
        #expect(html(try helper.format("&lt;b&gt;John&lt;/b&gt;",initialize:false)) == "&lt;b&gt;John&lt;/b&gt; Gray")
        #expect(html(try helper.format("<unknown>John</unknown>",initialize:false)) == "&lt;unknown&gt;John&lt;/unknown&gt; Gray")
    }
    @Test func uninitializedFamilyParticlesAndSuffixesUseTheSameRichPath() throws {
        let person: [String:CSLValue] = ["family":.string("<b>Gray</b>"),"given":.string("<i>Ada</i>"),"dropping-particle":.string("<i>de</i>"),"suffix":.string("<sup>Jr.</sup>")]
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(person)])])
        let original = item.fields
        let rule = #"<names variable="author"><name/></names>"#
        let result = try CSLNameCountTests().style(rule).format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(html(result) == "<em>Ada</em> <em>de</em> <strong>Gray</strong> <sup>Jr.</sup>")
        #expect(item.fields == original)
    }
    @Test func richDisplayAndPlainSortKeysRemainIndependent() throws {
        let sort = CSLInitializedSortTests()
        let items = try [sort.item("Alpha",given:"<b>James</b> Z"),sort.item("Zulu",given:"<i>John</i> A")]
        let original = items
        let initialized = try sort.format(items,style:sort.style())
        #expect(initialized.bibliography.map(\.id) == ["Zulu","Alpha"])
        let full = try sort.format(items,style:sort.style(key:#"variable="author""#))
        #expect(full.bibliography.map(\.id) == ["Alpha","Zulu"])
        #expect(items == original)
    }
    @Test func richInitialsReachAllPublicationBackends() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["family":.string("<b>Gray</b>"),"given":.string("<b>John</b> Quiggly")])])])
        let rule = #"<names variable="author"><name initialize-with=". " name-as-sort-order="all"/></names>"#
        let style = try CSLNameCountTests().style(rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"J.").count >= 3)
            #expect(!rendered.contains("&lt;b&gt;"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("J."))
    }
}
