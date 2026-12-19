// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL multi-letter given-name initials")
struct CSLMultiLetterInitialTests {
    @Test(arguments:[("TSerendorjiin","Ts. Gray"),("PHilip CHarles","Ph. Ch. Gray"),("ÉMile","Ém. Gray"),("TSERENDORJIIN","T. Gray"),("TS","T. Gray"),("TS.","TS. Gray"),("McDonald","M. Gray")])
    func capitalRunsDistinguishInitialsFromAllCapitalNames(_ example: (String,String)) throws {
        let result = try CSLInitializedParticleTests().format(example.0)
        #expect(result.citations[0].plainText() == example.1)
        #expect(result.bibliography[0].body.plainText() == example.1)
        #expect(result.bibliography[0].citation.plainText() == example.1)
    }
    @Test func terminatorsCompoundsAndExplicitInitialsKeepTheirRules() throws {
        let helper = CSLInitializedParticleTests()
        #expect(try helper.format("TSerendorjiin PHilip",mark:"").citations[0].plainText() == "TsPh Gray")
        #expect(try helper.format("TSerendorjiin-PHilip",mark:".").citations[0].plainText() == "Ts.-Ph. Gray")
        #expect(try helper.format("TSerendorjiin-PHilip",hyphenate:false).citations[0].plainText() == "Ts. Ph. Gray")
        #expect(try helper.format("TSerendorjiin al-Rahman").citations[0].plainText() == "Ts. al-Rahman Gray")
        #expect(try helper.format("TSerendorjiin TS.",initialize:false).citations[0].plainText() == "TSerendorjiin TS. Gray")
        #expect(try helper.format("TSerendorjiin-PHilip",initialize:false).citations[0].plainText() == "TSerendorjiin-PHilip Gray")
    }
    @Test func initializedMacroSortKeysUseTheWholeInitialWithoutChangingSource() throws {
        let helper = CSLInitializedSortTests()
        let items = try [helper.item("Alpha",given:"TSerendorjiin"),helper.item("Zulu",given:"THomas")]
        let original = items
        let result = try helper.format(items,style:helper.style(extraKeys:#"<key variable="title"/>"#))
        #expect(result.bibliography.map(\.id) == ["Zulu","Alpha"])
        #expect(items == original)
    }
    @Test func namePartStylingAndFallbackNamesUseSharedInitialization() throws {
        let result = try CSLInitializedParticleTests().format("TSerendorjiin",name:#"<name-part name="given" font-style="italic"/>"#,role:"editor")
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<em>Ts.</em> Gray")
    }
    @Test func outputReachesAllPublicationBackends() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["family":.string("Gray"),"given":.string("TSerendorjiin")])])])
        let rule = #"<names variable="author"><name initialize-with=". "/></names>"#
        let style = try CSLNameCountTests().style(rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Ts. Gray").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Ts. Gray"))
    }
}
