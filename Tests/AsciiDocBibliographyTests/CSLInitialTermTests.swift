// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography

@Suite("CSL initial terms in note citations")
struct CSLInitialTermTests {
    func output(_ rule: String = "<text term=\"ibid\"/>", note: Bool = true, prefix: String = "", layout: String = "", locale: String = "") throws -> [AdocInline] {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(locale)<citation><layout delimiter=\"; \" \(layout)>\(rule)</layout></citation></style>")
        return try style.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a",prefix:prefix),.init(id:"b")],noteIndex:1)],includeBibliography:false).citations[0]
    }
    @Test func defaultTermIsCapitalizedOnlyAtTheStartOfANoteStyleCluster() throws {
        #expect(try output().plainText() == "Ibid.; ibid.")
        #expect(try output(note:false).plainText() == "ibid.; ibid.")
        #expect(try output(prefix:"see ").plainText() == "see ibid.; ibid.")
        #expect(try output("<text value=\"See \"/><text term=\"ibid\"/>").plainText() == "See ibid.; See ibid.")
    }
    @Test func formattingQuotesAndAffixesPreserveTheTermLocation() throws {
        let value = try output("<group prefix=\"(\" suffix=\")\"><text term=\"ibid\" font-style=\"italic\" quotes=\"true\"/></group>")
        #expect(value.plainText() == "(“Ibid.”); (“ibid.”)")
        let emphasized = value.compactMap { node -> String? in
            if case .emphasis(let nodes,_) = node { return nodes.plainText() }
            return nil
        }
        #expect(emphasized == ["Ibid.","ibid."])
        #expect(try output(layout:"prefix=\"(\" suffix=\")\"").plainText() == "(Ibid.; ibid.)")
    }
    @Test func explicitCaseWinsAndLocaleOverridesStillWork() throws {
        #expect(try output("<text term=\"ibid\" text-case=\"lowercase\"/>").plainText() == "ibid.; ibid.")
        #expect(try output("<group text-case=\"lowercase\"><text term=\"ibid\"/></group>").plainText() == "ibid.; ibid.")
        #expect(try output(layout:"text-case=\"lowercase\"").plainText() == "ibid.; ibid.")
        #expect(try output(locale:"<locale><terms><term name=\"ibid\">ebd.</term></terms></locale>").plainText() == "Ebd.; ebd.")
        #expect(try output("<text term=\"ibid\" strip-periods=\"true\"/>").plainText() == "Ibid; ibid")
    }
}
