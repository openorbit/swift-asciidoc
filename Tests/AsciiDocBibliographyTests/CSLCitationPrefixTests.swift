// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL capitalization after citation prefixes")
struct CSLCitationPrefixTests {
    @Test(arguments:["This was said. ","Caps after. ","He agreed! ","Any more? ","See also: ","See also; ","He said “yes.” ","He said 'yes.' ","He said «yes.» ","Caps\u{00a0}after.\u{202f}"])
    func terminalPrefixesCapitalizeTheFollowingTerm(_ prefix: String) throws {
        #expect(CSLCitationPrefix.allowsInitialCapital(prefix))
        let displayed: String
        switch prefix {
        case "He said 'yes.' ": displayed = "He said “yes.” "
        default: displayed = prefix
        }
        #expect(try CSLInitialTermTests().output(prefix:prefix).plainText() == displayed+"Ibid.; ibid.")
    }
    @Test(arguments:["cf. ","e.g. ","Nocapsafter. ","See. ","See ","See also, ","See page 4 ",". "," ","[12] ","He agreed "])
    func abbreviationAndContinuationPrefixesKeepTheFollowingTermLowercase(_ prefix: String) throws {
        #expect(!CSLCitationPrefix.allowsInitialCapital(prefix))
        #expect(try CSLInitialTermTests().output(prefix:prefix).plainText() == prefix+"ibid.; ibid.")
    }
    @Test func explicitCaseAndInTextStylesKeepTheirOwnRules() throws {
        let helper = CSLInitialTermTests(), prefix = "This was said. "
        #expect(try helper.output(note:false,prefix:prefix).plainText() == prefix+"ibid.; ibid.")
        #expect(try helper.output("<text term=\"ibid\" text-case=\"lowercase\"/>",prefix:prefix).plainText() == prefix+"ibid.; ibid.")
        #expect(try helper.output("<group text-case=\"lowercase\"><text term=\"ibid\"/></group>",prefix:prefix).plainText() == prefix+"ibid.; ibid.")
        #expect(try helper.output(prefix:prefix,layout:"text-case=\"lowercase\"").plainText() == "this was said. ibid.; ibid.")
    }
    @Test func laterCitesCapitalizeIndependentlyAndPreserveFormattingAndLinks() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><macro name=\"term\"><group prefix=\"(\" suffix=\")\"><text term=\"ibid\" quotes=\"true\" font-style=\"italic\"/></group></macro><citation><layout delimiter=\"; \"><text macro=\"term\"/></layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
        let result = try style.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a",prefix:"cf. "),.init(id:"b",prefix:"It was said. ")],noteIndex:1)])
        #expect(result.citations[0].plainText() == "cf. (“ibid.”); It was said. (“Ibid.”)")
        guard case .xref(_,let children,_) = result.citations[0].last else { Issue.record("Missing citation link"); return }
        #expect(children.contains { if case .emphasis(let nodes,_) = $0 { return nodes.plainText() == "Ibid." }; return false })
    }
    @Test func variablesAndLiteralStyleTextAreNotAutomaticallyCapitalized() throws {
        let prefix = "This was said. "
        #expect(try CSLInitialTermTests().output("<text value=\"literal\"/>",prefix:prefix).plainText() == prefix+"literal; literal")
        #expect(try CSLInitialTermTests().output("<text variable=\"title\" text-case=\"lowercase\"/>",prefix:prefix).plainText() == prefix+"zebra; alpha")
    }
    @Test func editingPrefixUpdatesCapitalizationWithoutChangingHistory() throws {
        let s = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout><text term=\"ibid\"/></layout></citation></style>")
        var session = try CSLCitationSession(style:s,items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"citation",citation:.init(items:[.init(id:"a",prefix:"See ")],noteIndex:1))
        let updated = try session.update(id:"citation",citation:.init(items:[.init(id:"a",prefix:"This was said. ")],noteIndex:1))
        #expect(updated.result.citations[0].plainText() == "This was said. Ibid.")
        #expect(updated.changes.map(\.id) == ["citation"])
    }
    @Test func formattedPrefixesReachAllBackends() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout><choose><if position=\"first\"><text variable=\"title\"/></if><else><text term=\"ibid\" font-style=\"italic\"/></else></choose></layout></citation></style>")
        let formatted = try style.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a")],noteIndex:1),.init(items:[.init(id:"a",prefix:"This was said. ")],noteIndex:2)],includeBibliography:false)
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:[.footnote(content:formatted.citations[1],ref:nil,id:nil,span:nil)])
        document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? "This was said. <em>Ibid.</em>" : "This was said. <emphasis>Ibid.</emphasis>"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Ibid."))
    }
}
