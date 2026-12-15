// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL ordinal dates")
struct CSLOrdinalTests {
    let rule = "<date variable=\"issued\" form=\"text\"><date-part name=\"day\" form=\"ordinal\"/></date>"
    func output(_ day: Int, locale: String = "") throws -> String {
        try CSLDateTemplateTests().output(rule,extra:locale,parts:[.number(2024),.number(6),.number(Decimal(day))])
    }
    @Test(arguments:[(1,"1st"),(2,"2nd"),(3,"3rd"),(4,"4th"),(11,"11th"),(12,"12th"),(13,"13th"),(21,"21st"),(22,"22nd"),(23,"23rd"),(31,"31st")])
    func englishSuffixes(_ example: (Int,String)) throws {
        #expect(try output(example.0) == "[June \(example.1), 2024]")
    }
    @Test func firstDayOptionAndAtomicOrdinalReplacement() throws {
        let locale = "<locale><style-options limit-day-ordinals-to-day-1=\"true\"/><terms><term name=\"ordinal\">e</term><term name=\"ordinal-01\" match=\"whole-number\">er</term></terms></locale>"
        #expect(try output(1,locale:locale) == "[June 1er, 2024]")
        #expect(try output(2,locale:locale) == "[June 2, 2024]")
        #expect(try output(21,locale:locale.replacingOccurrences(of:"true",with:"false")) == "[June 21e, 2024]")
    }
    @Test func monthGenderAndMatchPrecedence() throws {
        let locale = "<locale><terms><term name=\"month-06\" gender=\"feminine\">June</term><term name=\"ordinal\">e</term><term name=\"ordinal-01\" gender-form=\"feminine\">re</term><term name=\"ordinal-01\" gender-form=\"masculine\">er</term><term name=\"ordinal-11\" match=\"last-two-digits\">special</term></terms></locale>"
        #expect(try output(1,locale:locale) == "[June 1re, 2024]")
        #expect(try output(11,locale:locale) == "[June 11special, 2024]")
    }
    @Test func legacySuffixesAndLocaleSpecificity() throws {
        let locale = "<locale><terms><term name=\"ordinal-01\">a</term><term name=\"ordinal-02\">b</term><term name=\"ordinal-03\">c</term><term name=\"ordinal-04\">d</term></terms></locale>"
        #expect(try output(1,locale:locale) == "[June 1a, 2024]")
        #expect(try output(11,locale:locale) == "[June 11d, 2024]")
        let options = "<locale xml:lang=\"en-US\"><style-options limit-day-ordinals-to-day-1=\"false\"/></locale><locale><style-options limit-day-ordinals-to-day-1=\"true\"/></locale>"
        #expect(try output(2,locale:options) == "[June 2nd, 2024]")
    }
    @Test(arguments:["<style-options limit-day-ordinals-to-day-1=\"yes\"/>","<terms><term name=\"ordinal-01\" match=\"bogus\">st</term></terms>","<style-options punctuation-in-quote=\"invalid\"/>"])
    func unsupportedOrMalformedLocaleRulesFail(_ content: String) {
        #expect(throws:CSLError.self) { try CSLTests().style(rule,extra:"<locale>\(content)</locale>") }
    }
    @Test func datesReachAllBackends() throws {
        let style = try CSLTests().style(rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLTests().items())]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a]."))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("June 2nd, 2024"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("June 2nd, 2024"))
    }
}
