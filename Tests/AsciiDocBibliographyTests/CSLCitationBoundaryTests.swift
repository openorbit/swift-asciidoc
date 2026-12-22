// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL citation prefix punctuation")
struct CSLCitationBoundaryTests {
    func style(delimiter: String = "; ", rule: String = "<text variable=\"title\"/>", note: Bool = false, locale: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(locale)<citation><layout delimiter=\"\(delimiter)\">\(rule)</layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func formatted(prefix: String, delimiter: String = "; ", linked: Bool = false, rule: String = "<text variable=\"title\"/>", note: Bool = false, locale: String = "") throws -> [AdocInline] {
        try style(delimiter:delimiter,rule:rule,note:note,locale:locale).format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a"),.init(id:"b",prefix:prefix)])],linkCitations:linked).citations[0]
    }
    @Test(arguments:["; ",", ",". "," / ",""])
    func leadingPeriodCommaAndSemicolonReplaceTheCiteDelimiter(_ delimiter: String) throws {
        for note in [true,false] {
            for prefix in [". Then ",", and ","; see "] {
                #expect(try formatted(prefix:prefix,delimiter:delimiter,note:note).plainText() == "Zebra"+prefix+"Alpha")
            }
        }
    }
    @Test(arguments:[": see ","! Then ","? Then "," . Then ","see ","— see "])
    func otherPrefixesRetainTheAutomaticDelimiter(_ prefix: String) throws {
        #expect(try formatted(prefix:prefix).plainText() == "Zebra; "+prefix+"Alpha")
    }
    @Test func aFirstCitePrefixAndSuppliedPunctuationStayLiteral() throws {
        let result = try style().format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a",prefix:", see ")])],linkCitations:false)
        #expect(result.citations[0].plainText() == ", see Zebra")
        #expect(try formatted(prefix:". Then ",rule:"<text variable=\"title\" suffix=\".\"/>").plainText() == "Zebra.. Then Alpha.")
        #expect(try formatted(prefix:"; see ",rule:"<text variable=\"title\" suffix=\";\"/>").plainText() == "Zebra;; see Alpha;")
    }
    @Test func prefixPunctuationRemainsOutsideQuotesAndLinksRemainIntact() throws {
        let rule = "<text variable=\"title\" quotes=\"true\" font-style=\"italic\"/>"
        for inside in [true,false] {
            let locale = "<locale><style-options punctuation-in-quote=\"\(inside)\"/></locale>"
            for linked in [true,false] {
                #expect(try formatted(prefix:", and ",linked:linked,rule:rule,locale:locale).plainText() == "“Zebra”, and “Alpha”")
            }
        }
        let nodes = try formatted(prefix:". Then ",linked:true,rule:rule)
        let references = nodes.compactMap { node -> String? in
            if case .xref(let target,_,_) = node { return target.raw }
            return nil
        }
        #expect(references == ["a","b"])
        guard case .xref(_,let children,_) = nodes.last else { Issue.record("Missing link"); return }
        #expect(children.first == .text(". Then ",span:nil))
        #expect(children.contains { if case .emphasis(let text,_) = $0 { return text.plainText() == "Alpha" }; return false })
    }
    @Test func aSuppressedEmptyCiteDoesNotCreateAnExtraBoundary() throws {
        let s = try style(rule:"<choose><if type=\"book\"><text variable=\"title\"/></if></choose>")
        let hidden = try CSLItem(fields:["id":.string("hidden"),"type":.string("article-journal")])
        let result = try s.format(items:CSLCitationHistoryTests().items()+[hidden],citations:[.init(items:[.init(id:"a"),.init(id:"hidden",prefix:". Ignore "),.init(id:"b",prefix:", and ")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "Zebra, and Alpha")
    }
    @Test func styleGroupDelimitersStillUseTheirExistingRules() throws {
        #expect(try formatted(prefix:", and ",rule:"<group delimiter=\" / \"><text variable=\"title\"/><text value=\"details\"/></group>").plainText() == "Zebra / details, and Alpha / details")
    }
    @Test func prefixEditsUpdateTheBoundaryAndPreserveCapitalization() throws {
        let s = try style(rule:"<text term=\"ibid\"/>",note:true)
        var session = try CSLCitationSession(style:s,items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"citation",citation:.init(items:[.init(id:"a"),.init(id:"b",prefix:"This was said. ")],noteIndex:1))
        let updated = try session.update(id:"citation",citation:.init(items:[.init(id:"a"),.init(id:"b",prefix:". This was said. ")],noteIndex:1))
        #expect(updated.result.citations[0].plainText() == "Ibid.. This was said. Ibid.")
        #expect(updated.changes.map(\.id) == ["citation"])
    }
    @Test func boundaryFormattingReachesAllBackends() throws {
        let nodes = try formatted(prefix:", and ",rule:"<text variable=\"title\" font-style=\"italic\"/>")
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:nodes); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? "<em>Zebra</em>, and <em>Alpha</em>" : "<emphasis>Zebra</emphasis>, and <emphasis>Alpha</emphasis>"))
        }
        let layout = try #require(JSONSerialization.jsonObject(with:NativePDFRenderer().render(document).layoutJSON) as? [String:Any])
        let lines = try #require(layout["lines"] as? [[String:Any]])
        let paragraphText = lines.filter { $0["kind"] as? String == "paragraph" }.map { line in
            (line["runs"] as? [[String:Any]] ?? []).compactMap { ($0["sourceText"] ?? $0["text"]) as? String }.joined()
        }.joined(separator:"\n")
        #expect(paragraphText == "Zebra, and Alpha")
    }
}
