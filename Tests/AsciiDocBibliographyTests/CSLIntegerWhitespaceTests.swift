// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL numeric option XML whitespace")
struct CSLIntegerWhitespaceTests {
    let names = #"<names variable="author"><name form="short"/></names>"#
    func style(_ padding: String = " ", rule: String? = nil, extra: String = "", sort: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"
          et-al-min="\(padding)3\(padding)" et-al-use-first="\(padding)2\(padding)">
        \(extra)
        <citation et-al-subsequent-min="\(padding)3\(padding)" et-al-subsequent-use-first="\(padding)1\(padding)">
          <layout>\(rule ?? names)</layout></citation>
        <bibliography line-spacing="\(padding)2\(padding)" entry-spacing="\(padding)0\(padding)">
          \(sort)<layout>\(rule ?? names)</layout></bibliography>
        </style>
        """)
    }
    @Test(arguments:[" ","&#x9;","&#xA;","&#xD;"," &#x9;&#xD;&#xA; "])
    func normalizedOptionsDriveInheritanceHistoryAndSpacing(_ padding: String) throws {
        let source = try CSLEtAlTests().item(5)
        let style = try style(padding)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"one")]),.init(items:[.init(id:"one")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray, Chen, et al.","Gray et al."])
        #expect(result.bibliography[0].body.plainText() == "Gray, Chen, et al.")
        #expect(style.lineSpacing == 2)
        #expect(style.entrySpacing == 0)
    }
    @Test func localOverridesAndZeroRetainedNamesUseTheSameNormalization() throws {
        let source = try CSLEtAlTests().item(5)
        let local = #"<names variable="author"><name form="short" et-al-use-first=" 1 "/></names>"#
        let result = try style(rule:local).format(items:[source],citations:[.init(items:[.init(id:"one")])])
        #expect(result.citations[0].plainText() == "Gray et al.")
        let zero = local.replacingOccurrences(of:" 1 ",with:" &#x9;0&#xA; ")
        #expect(try style(rule:zero).format(items:[source],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText().isEmpty)
    }
    @Test func macroSortAbbreviationOptionsAreNormalizedBeforeUse() throws {
        let helper = CSLNameCountTests()
        let records = try [helper.item("a",names:["Gray","Able","Baker"]),helper.item("b",names:["Gray","Zulu","Young"])]
        let macro = #"<macro name="authors"><names variable="author"><name/></names></macro>"#
        let sort = #"<sort><key macro="authors" names-min=" &#x9;3 " names-use-first=" 1&#xA; "/><key variable="title" sort="descending"/></sort>"#
        let result = try style(extra:macro,sort:sort).format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })])
        #expect(result.bibliography.map(\.id) == ["b","a"])
    }
    @Test func nearNoteDistanceUsesXMLWhitespaceAndRetainsItsBoundary() throws {
        #expect(try CSLNearNoteTests().results([1,3,6,8],distance:" &#x9;2&#xD;&#xA; ") == ["far","near","far","near"])
    }
    @Test(arguments:[" "," 0 "," 101 "," 1 0 "," 1&#x9;0 "," 1.5 ","&#xA0;1&#xA0;"])
    func invalidIntegersAndExistingBoundsStillFailOnUnusedBranches(_ value: String) {
        let rule = "<choose><if type=\"book\"><text value=\"ok\"/></if><else><names variable=\"author\"><name et-al-min=\"\(value)\"/></names></else></choose>"
        #expect(throws:CSLError.self) { try style(rule:rule) }
    }
    @Test func proseAffixesAndLocaleTermsKeepTheirSpacingAndSourceIsUntouched() throws {
        let rule = #"<text value="  keep  " prefix=" (" suffix=") "/>"#
        let source = try CSLEtAlTests().item(5), original = source.fields
        let locale = #"<locale><terms><term name="editor">  role  </term></terms></locale>"#
        let style = try style(rule:rule,extra:locale)
        let node = try #require(style.citation.child("layout")?.child("text"))
        #expect(node["value"] == "  keep  ")
        #expect(node["prefix"] == " (")
        #expect(node["suffix"] == ") ")
        #expect(style.terms["editor:long"] == "  role  ")
        _ = try style.format(items:[source],citations:[.init(items:[.init(id:"one")])])
        #expect(source.fields == original)
    }
    @Test func normalizedOptionsReachEveryPublicationBackend() throws {
        let source = try CSLEtAlTests().item(5)
        let document = try CSLBlockLayoutTests().document([source],style:style())
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("Gray, Chen, et al."))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray, Chen, et al."))
    }
}
