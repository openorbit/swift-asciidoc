// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL retrieval terms")
struct CSLRetrievalTermTests {
    let helper = CSLEnglishLabelTests()
    let rule = #"<choose><if variable="URL"><group delimiter=" "><text term="retrieved" text-case="capitalize-first"/><date variable="accessed" form="text" suffix=","/><text term="from"/><text variable="URL"/></group></if></choose>"#
    let url = "https://example.org/study"
    let accessed: CSLValue = .object(["date-parts":.array([.array([.number(1965),.number(6),.number(1)])])])
    @Test func retrievalPhraseUsesAvailableMetadataAndDoesNotInventAccessData() throws {
        #expect(try helper.output(rule,fields:["URL":.string(url),"accessed":accessed]) == "Retrieved June 1, 1965, from "+url)
        #expect(try helper.output(rule,fields:["URL":.string(url)]) == "Retrieved from "+url)
        #expect(try helper.output(rule,fields:["accessed":accessed]).isEmpty)
        #expect(try helper.output(rule).isEmpty)
    }
    @Test func abbreviatedFormsAndLocaleOverridesKeepTheirOwnFallbacks() throws {
        let short = #"<group delimiter=" "><text term="retrieved" form="symbol" text-case="capitalize-first"/><text term="from" form="short" strip-periods="true"/><text variable="URL"/></group>"#
        #expect(try helper.output(short,fields:["URL":.string(url)]) == "Rtvd. fr "+url)
        let locale = #"<locale><terms><term name="retrieved">obtained</term><term name="from" form="short">via</term></terms></locale>"#
        #expect(try helper.output(rule,fields:["URL":.string(url)],extra:locale) == "Obtained from "+url)
        #expect(try helper.output(short,fields:["URL":.string(url)],extra:locale) == "Rtvd. via "+url)
        let verbs = #"<group delimiter=" "><text term="retrieved" form="verb-short"/><text term="from" form="verb"/></group>"#
        #expect(try helper.output(verbs,extra:locale) == "obtained from")
        let empty = #"<locale><terms><term name="retrieved"/></terms></locale>"#
        #expect(try helper.output(#"<text term="retrieved" prefix="[" suffix="]"/>"#,extra:empty).isEmpty)
    }
    @Test func retrievalOutputIsSharedAcrossCitationsBibliographyAndAllBackends() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("webpage"),"URL":.string(url),"accessed":accessed])
        let original = source.fields, style = try helper.style(rule)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let expected = "Retrieved June 1, 1965, from "+url
        #expect(result.citations[0].plainText() == expected)
        #expect(result.bibliography[0].body.plainText() == expected)
        #expect(source.fields == original)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:expected).count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Retrieved"))
    }
}
