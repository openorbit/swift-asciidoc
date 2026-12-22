// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL paired abbreviation settings")
struct CSLEtAlPairTests {
    let names = #"<names variable="author"><name form="short"/></names>"#
    let full = "Gray, Chen, Park"
    func style(root: String = "", citation: String = "", bibliography: String = "", rule: String? = nil, sort: String = "") throws -> CSLStyle {
        let body = rule ?? names
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(root)><citation \(citation)><layout>\(body)</layout></citation><bibliography \(bibliography)>\(sort)<layout>\(body)</layout></bibliography></style>")
    }
    func result(_ style: CSLStyle) throws -> CSLResult {
        try style.format(items:[CSLEtAlZeroTests().item(families:["Gray","Chen","Park"])],citations:[.init(items:[.init(id:"a")]),.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[#"et-al-min="3""#,#"et-al-use-first="1""#,#"et-al-min="3" et-al-use-last="true""#,#"et-al-use-first="0""#])
    func incompleteSettingsKeepTheWholeList(_ attributes: String) throws {
        let output = try result(style(root:attributes))
        #expect(output.citations.map { $0.plainText() } == [full,full])
        #expect(output.bibliography[0].body.plainText() == full)
    }
    @Test func citationSettingsDoNotSupplyMissingBibliographySettings() throws {
        let output = try result(style(root:#"et-al-min="3""#,citation:#"et-al-use-first="2""#))
        #expect(output.citations[0].plainText() == "Gray, Chen, et al.")
        #expect(output.bibliography[0].body.plainText() == full)
        #expect(try result(style(root:#"et-al-min="3""#,citation:#"et-al-use-first="2""#,bibliography:#"et-al-use-first="1""#)).bibliography[0].body.plainText() == "Gray et al.")
    }
    @Test func inheritedAndLocalSettingsCanCompleteThePair() throws {
        let rule = #"<names variable="author"><name form="short" et-al-use-first="1"/></names>"#
        let output = try result(style(root:#"et-al-min="3""#,rule:rule))
        #expect(output.citations[0].plainText() == "Gray et al.")
        #expect(output.bibliography[0].body.plainText() == "Gray et al.")
    }
    @Test(arguments:[#"et-al-min="3" et-al-subsequent-use-first="1""#,#"et-al-use-first="1" et-al-subsequent-min="3""#,#"et-al-subsequent-min="3" et-al-subsequent-use-first="1""#])
    func subsequentOverridesResolveEachSettingIndependently(_ attributes: String) throws {
        let output = try result(style(root:attributes))
        #expect(output.citations.map { $0.plainText() } == [full,"Gray et al."])
        #expect(output.bibliography[0].body.plainText() == full)
    }
    @Test func countsUseAllNamesUntilThePairIsComplete() throws {
        let rule = #"<names variable="author"><name form="count"/></names>"#
        #expect(try result(style(root:#"et-al-min="3""#,rule:rule)).bibliography[0].body.plainText() == "3")
        #expect(try result(style(root:#"et-al-min="3" et-al-use-first="0""#,rule:rule)).bibliography[0].body.plainText() == "0")
    }
    @Test func completeNamesReachAllPublicationBackendsWithoutChangingSource() throws {
        let source = try CSLEtAlZeroTests().item(families:["Gray","Chen","Park"]), original = source.fields
        let document = try CSLBlockLayoutTests().document([source],style:style(root:#"et-al-min="3""#))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(full))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.flatMap(\.runs).map(\.text).joined() == full)
        #expect(source.fields == original)
    }
}
