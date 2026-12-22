// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL citation suffix delimiter boundaries")
struct CSLCitationSuffixBoundaryTests {
    let helper = CSLCitationBoundaryTests()
    func formatted(_ suffix: String, delimiter: String = "; ", prefix: String = "", linked: Bool = false,
                   rule: String = #"<text variable="title"/>"#, locale: String = "") throws -> [AdocInline] {
        try helper.style(delimiter:delimiter,rule:rule,locale:locale).format(items:CSLCitationHistoryTests().items(),
            citations:[.init(items:[.init(id:"a",suffix:suffix),.init(id:"b",prefix:prefix)])],linkCitations:linked).citations[0]
    }
    @Test(arguments:[",",";","."])
    func terminalSuffixPunctuationDisplacesOnlyTheAutomaticPunctuation(_ suffix: String) throws {
        for delimiter in ["; ",", ",". "] {
            #expect(try formatted(suffix,delimiter:delimiter).plainText() == "Zebra"+suffix+" Alpha")
        }
        #expect(try formatted(suffix,delimiter:"; then ").plainText() == "Zebra"+suffix+" then Alpha")
    }
    @Test(arguments:[":","!","?",", ",". ",";\n"])
    func otherSuffixEndingsKeepTheExistingDelimiter(_ suffix: String) throws {
        #expect(try formatted(suffix).plainText() == "Zebra"+suffix+"; Alpha")
    }
    @Test func nonPunctuationDelimitersAndTheirSpacesRemainLiteral() throws {
        #expect(try formatted(",",delimiter:" / ").plainText() == "Zebra, / Alpha")
        #expect(try formatted(",",delimiter:" ; ").plainText() == "Zebra, ; Alpha")
        #expect(try formatted(",",delimiter:"—").plainText() == "Zebra,—Alpha")
        #expect(try formatted(",",delimiter:"").plainText() == "Zebra,Alpha")
    }
    @Test func visibleRichSuffixesRetainFontsAndCaseProtection() throws {
        let nodes = try formatted(" <i>source,</i>")
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == "Zebra <em>source,</em> Alpha")
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout delimiter="; " text-case="uppercase"><text variable="title"/></layout></citation></style>"#)
        let result = try style.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a",suffix:" <span class='nocase'>iPad,</span>"),.init(id:"b")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "ZEBRA iPad, ALPHA")
    }
    @Test func styleQuotePunctuationAndCitationLinksKeepTheirScopes() throws {
        let rule = #"<text variable="title" quotes="true" font-style="italic"/>"#
        for inside in [true,false] {
            for linked in [true,false] {
                let locale = "<locale><style-options punctuation-in-quote=\"\(inside)\"/></locale>"
                let nodes = try formatted("<b>,</b>",linked:linked,rule:rule,locale:locale)
                #expect(nodes.plainText() == (inside ? "“Zebra,” “Alpha”" : "“Zebra”, “Alpha”"))
                let html = HtmlInlineRenderer().render(nodes,context:.init())
                #expect(html.contains("<strong>,</strong>"))
                if linked {
                    #expect(nodes.compactMap { if case .xref(let target,_,_) = $0 { return target.raw }; return nil } == ["a","b"])
                }
            }
        }
    }
    @Test func explicitPrefixAndSuffixPunctuationAreNotDeduplicated() throws {
        #expect(try formatted(",",prefix:", and ").plainText() == "Zebra,, and Alpha")
        #expect(try formatted(".",prefix:". Then ").plainText() == "Zebra.. Then Alpha")
        #expect(try formatted("",rule:#"<text variable="title" suffix=","/>"#).plainText() == "Zebra,; Alpha,")
    }
    @Test func sortingAndSuppressedOccurrencesUseActualVisibleBoundaries() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><sort><key variable="title"/></sort><layout delimiter="; "><text variable="title"/></layout></citation></style>"#)
        let items = try CSLCitationHistoryTests().items()
        #expect(try style.format(items:items,citations:[.init(items:[.init(id:"a",suffix:","),.init(id:"b")])],linkCitations:false).citations[0].plainText() == "Alpha; Zebra,")
        let hidden = try CSLItem(fields:["id":.string("hidden"),"type":.string("article-journal")])
        let filtered = try helper.style(rule:#"<choose><if type="book"><text variable="title"/></if></choose>"#)
        #expect(try filtered.format(items:items+[hidden],citations:[.init(items:[.init(id:"a",suffix:","),.init(id:"hidden",suffix:"."),.init(id:"b")])],linkCitations:false).citations[0].plainText() == "Zebra, Alpha")
    }
    @Test func suffixBoundariesSurviveNumericRangeCollapse() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation collapse="citation-number"><layout delimiter="; "><text variable="citation-number"/></layout></citation></style>"#)
        let items = try ["a","b","c","d"].map { try CSLItem(fields:["id":.string($0),"type":.string("book")]) }
        let citation = CSLCitation(items:[.init(id:"a",suffix:","),.init(id:"b"),.init(id:"c"),.init(id:"d")])
        #expect(try style.format(items:items,citations:[citation],linkCitations:false).citations[0].plainText() == "1, 2–4")
    }
    @Test func suffixBoundariesReachEveryBackendWithoutChangingInput() throws {
        let suffix = " <i>source,</i>", citation = CSLCitation(items:[.init(id:"a",suffix:" <i>source,</i>"),.init(id:"b")])
        let nodes = try helper.style().format(items:CSLCitationHistoryTests().items(),citations:[citation],linkCitations:false).citations[0]
        #expect(citation.items[0].suffix == suffix)
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:nodes); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("source,"))
            #expect(!output.contains(",;"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.lines.filter { $0.kind == .paragraph }.map(\.logicalText).joined(separator:" ") == "Zebra source, Alpha")
    }
}
