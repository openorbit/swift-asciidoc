// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Built-in English CSL presentation and document terms")
struct CSLEnglishPresentationTermTests {
    let helper = CSLEnglishLabelTests()
    @Test(arguments:[("presented at","presented at the","presented at the"),("letter","letter","let."),("interview","interview","int.")])
    func termsUseTheirOwnFormsAndNormalFallback(_ example: (String,String,String)) throws {
        for (form,text) in [("long",example.1),("short",example.2),("symbol",example.2),("verb",example.1),("verb-short",example.1)] {
            #expect(try helper.output("<text term=\"\(example.0)\" form=\"\(form)\"/>") == text)
        }
    }
    @Test func presentationGroupsSuppressTheirWordsWhenEventDataIsMissing() throws {
        let rule = #"<group delimiter=": "><text variable="title"/><group delimiter=" "><text term="presented at"/><text variable="event"/></group></group>"#
        #expect(try helper.output(rule,fields:["title":.string("A Study")]) == "A Study")
        #expect(try helper.output(rule,fields:["title":.string("A Study"),"event":.string("Annual Conference")]) == "A Study: presented at the Annual Conference")
    }
    @Test func localOverridesCasingPeriodStrippingAndEmptyTermsRemainIndependent() throws {
        let rule = #"<group delimiter=" | "><text term="presented at" text-case="capitalize-first"/><text term="letter" form="short" strip-periods="true" text-case="uppercase"/><text term="interview" form="short"/></group>"#
        #expect(try helper.output(rule) == "Presented at the | LET | int.")
        let locale = #"<locale><terms><term name="presented at">delivered at</term><term name="interview" form="short">conversation</term></terms></locale>"#
        #expect(try helper.output(rule,extra:locale) == "Delivered at | LET | conversation")
        let empty = #"<locale><terms><term name="presented at"/></terms></locale>"#
        #expect(try helper.output(#"<text term="presented at" prefix="[" suffix="]"/>"#,extra:empty).isEmpty)
        #expect(try helper.output(#"<text term="interview"/>"#,extra:empty) == "interview")
    }
    @Test func typeTermsComposeWithSourceFieldsWithoutChangingMetadata() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("interview"),"title":.string("A Conversation"),"event":.string("Annual Conference")])
        let original = source.fields
        let rule = #"<group delimiter=": "><choose><if type="interview"><text term="interview" text-case="capitalize-first"/></if><else><text term="letter"/></else></choose><text variable="title"/></group>"#
        let value = try helper.style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(value.citations[0].plainText() == "Interview: A Conversation")
        #expect(value.bibliography[0].body.plainText() == "Interview: A Conversation")
        #expect(source.fields == original)
    }
    @Test func legacySubVerboLocatorUsesCanonicalTermsAndConditionsWithoutRewritingInput() throws {
        let rule = #"<choose><if locator="sub-verbo"><label variable="locator" form="short" suffix=" "/><text variable="locator"/></if><else><text value="BAD"/></else></choose>"#
        let locale = #"<locale><terms><term name="sub-verbo" form="short">entry</term></terms></locale>"#
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book")])
        let citation = CSLCitation(items:[.init(id:"a",locator:"\"gargoyle\"",label:"sub verbo")])
        let original = citation.items[0].label
        let result = try helper.style(rule,extra:locale).format(items:[source],citations:[citation],linkCitations:false)
        #expect(result.citations[0].plainText() == "entry “gargoyle”")
        #expect(citation.items[0].label == original)
        #expect(citation.items[0].label == "sub verbo")
        #expect(try helper.output(#"<label variable="locator" form="short"/>"#,label:"sub verbo") == "s.v.")
    }
    @Test(arguments:[("\"headword\"","“headword”"),("unbalanced \"word","unbalanced \"word"),("12\"","12\""),("O'Vale","O'Vale")])
    func locatorQuotesLocalizeBalancedPairsWithoutChangingLiteralMarks(_ example: (String,String)) throws {
        #expect(try helper.output(#"<text variable="locator"/>"#,value:example.0,label:"sub-verbo") == example.1)
    }
    @Test func legacyAndCanonicalLocatorLabelsShareHistory() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book")])
        let citations: [CSLCitation] = [.init(items:[.init(id:"a",locator:"1",label:"sub verbo")]),.init(items:[.init(id:"a",locator:"1",label:"sub-verbo")])]
        let result = try CSLCitationPositionTests().style().format(items:[source],citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["first","ibid"])
        #expect(citations.map { $0.items[0].label } == ["sub verbo","sub-verbo"])
    }
    @Test func presentationAndTypeTermsReachAllPublicationBackends() throws {
        let rule = #"<group delimiter=" | "><group delimiter=" "><text term="presented at"/><text variable="event"/></group><text term="letter" form="short"/><text term="interview"/></group>"#
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"event":.string("Annual Conference")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:helper.style(rule))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"presented at the Annual Conference").count >= 3)
            #expect(rendered.contains("let."))
            #expect(rendered.contains("interview"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Annual Conference"))
    }
}
