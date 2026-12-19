// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Literal quotes in CSL quoted text")
struct CSLInputQuoteTests {
    func format(_ title: String, quoted: Bool = true, locale: String = "") throws -> [AdocInline] {
        let style = try CSLQuoteTests().style("<text variable=\"title\" quotes=\"\(quoted)\"/>",locale:locale)
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string(title)])
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"one")])])
        return result.citations[0]
    }
    @Test(arguments:[("This is 'The One'","“This is ‘The One.’”"),("He said \"Hello\"","“He said ‘Hello.’”"),("A ‘curly quote’","“A ‘curly quote.’”"),("A «quote»","“A ‘quote.’”"),("O'Brien's 'study'","“O’Brien’s ‘study.’”"),("Don't change dogs' names","“Don’t change dogs' names.”"),("A 'broken quote","“A 'broken quote.”"),("A 5\" by 7\" panel","“A 5\" by 7\" panel.”")])
    func matchedPairsAndLiteralExceptions(_ example: (String,String)) throws {
        #expect(try format(example.0).plainText() == example.1)
    }
    @Test func outsideContextsAreUnchangedAndUnmatchedOuterMarksDoNotHideMatchedPairs() throws {
        #expect(try format("A 'quote'",quoted:false).plainText() == "A 'quote'.")
        #expect(try format("'tis a 'study'").plainText() == "“'tis a ‘study.’”")
    }
    @Test func nestedPairsAndLocaleTerms() throws {
        #expect(try format("He said \"a 'small' study\"").plainText() == "“He said ‘a “small” study.’”")
        let locale = "<locale><terms><term name=\"open-quote\">«</term><term name=\"close-quote\">»</term><term name=\"open-inner-quote\">‹</term><term name=\"close-inner-quote\">›</term></terms></locale>"
        #expect(try format("A 'study'",locale:locale).plainText() == "«A ‹study.›»")
        #expect(try format("A 'study'",locale:"<locale><style-options punctuation-in-quote=\"false\"/></locale>").plainText() == "“A ‘study’”.")
    }
    @Test func punctuationWithinInputUsesTheLocaleRule() throws {
        #expect(try format("Say 'Hello', then go").plainText() == "“Say ‘Hello,’ then go.”")
    }
    @Test func inputQuotesReachAllBackendsAndKeepLiteralMarkupEscaped() throws {
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string("A 'study' of <literal> & text")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:CSLQuoteTests().style("<text variable=\"title\" quotes=\"true\" font-style=\"italic\"/>"))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains("‘study’") && result.contains("&lt;literal&gt; &amp; text"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("‘study’"))
    }
}
