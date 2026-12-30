// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Explicit legacy CSL page-range normalization")
struct CSLLegacyPageNormalizationTests {
    func style(_ rule: String = #"<text variable="page"/>"#, policy: CSLStyle.PageRangeNormalization = .always,
               format: String? = nil, locale: String = "") throws -> CSLStyle {
        let attribute = format.map { " page-range-format=\"\($0)\"" } ?? ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"\(attribute)>\(locale)<citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>",pageRangeNormalization:policy)
    }
    func result(_ value: String, rule: String = #"<text variable="page"/>"#, policy: CSLStyle.PageRangeNormalization = .always, format: String? = nil, locale: String = "") throws -> CSLResult {
        let item = try CSLPageFieldTests().item(["page":.string(value),"issue":.string(value),"title":.string(value)])
        let original = item.fields
        let result = try style(rule,policy:policy,format:format,locale:locale).format(items:[item],citations:[.init(items:[.init(id:"a",locator:value)])],linkCitations:false)
        #expect(item.fields == original)
        return result
    }

    @Test func explicitPolicyNormalizesDelimitersWithoutChangingCurrentDefaultsOrInventingDigits() throws {
        #expect(try CSLPageRangeTests().style(nil).pageRangeNormalization == .whenFormatted)
        #expect(try result("110-5").citations[0].plainText() == "110–5")
        #expect(try result("110-5",policy:.whenFormatted).citations[0].plainText() == "110-5")
        #expect(try result("321-328",rule:#"<number variable="page"/>"#).citations[0].plainText() == "321–328")
        #expect(try result("2-4",rule:#"<number variable="page" form="ordinal"/>"#).citations[0].plainText() == "2nd–4th")
        #expect(try result("321-328",format:"minimal").citations[0].plainText() == "321–8")
        #expect(try result("327\\-30, A1-B3, A1-A3").citations[0].plainText() == "327-30, A1-B3, A1–A3")
        for rule in [#"<text variable="issue"/>"#,#"<text variable="title"/>"#] {
            #expect(try result("1-3",rule:rule).citations[0].plainText() == "1-3")
        }
        #expect(try result("321-328",rule:#"<text variable="locator"/>"#,policy:.whenFormatted).citations[0].plainText() == "321–328")
        #expect(try result("321-328",rule:#"<text variable="page-first"/>"#).citations[0].plainText() == "321")
    }

    @Test func richEndpointsAndLiteralLocaleDelimitersUseTheExistingRangeEngine() throws {
        let source = "<b>321</b>-<i>328</i>"
        let output = try result(source)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "<strong>321</strong>–<em>328</em>")
        #expect(output.bibliography[0].body.plainText() == "321–328")
        let locale = #"<locale><terms><term name="page-range-delimiter"> &lt;to&gt; &amp; </term></terms></locale>"#
        let localized = try result(source,locale:locale)
        #expect(HtmlInlineRenderer().render(localized.citations[0],context:.init()) == "<strong>321</strong> &lt;to&gt; &amp; <em>328</em>")
    }

    @Test func directAndMacroSortsRetainSourceOrderKeysUnderEitherPolicy() throws {
        let items = try [CSLPageFieldTests().item(["page":.string("321-328")],id:"a"),CSLPageFieldTests().item(["page":.string("321-325")],id:"b")]
        let original = items
        for key in [#"variable="page""#,#"macro="pages""#] {
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"pages\"><text variable=\"page\"/></macro><citation><sort><key \(key)/></sort><layout delimiter=\", \"><text variable=\"page\"/></layout></citation><bibliography><sort><key \(key)/></sort><layout><text variable=\"page\"/></layout></bibliography></style>"
            for policy in [CSLStyle.PageRangeNormalization.whenFormatted,.always] {
                let output = try CSLStyle(xml:xml,pageRangeNormalization:policy).format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
                #expect(output.bibliography.map(\.id) == ["b","a"])
                #expect(output.citations[0].plainText() == (policy == .always ? "321–325, 321–328" : "321-325, 321-328"))
            }
        }
        #expect(items == original)
    }

    @Test func sessionsAndAllPublicationBackendsHonorExplicitLegacyNormalization() throws {
        let source = try CSLPageFieldTests().item(["page":.string("110-5")]), original = source.fields
        let locale = #"<locale><terms><term name="page-range-delimiter"> to </term></terms></locale>"#
        let style = try style(locale:locale)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "110 to 5")
        #expect(added.result.bibliography[0].body.plainText() == "110 to 5")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("110 to 5"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("110 to 5"))
        #expect(source.fields == original)
    }
}
