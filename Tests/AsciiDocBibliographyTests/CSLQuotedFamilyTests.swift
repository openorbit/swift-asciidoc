// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Legacy quoted CSL family names")
struct CSLQuotedFamilyTests {
    func person(_ family: String = "\"van Vale\"", extra: [String:CSLValue] = [:]) -> [String:CSLValue] {
        ["family":.string(family),"given":.string("Ada")].merging(extra) { _, value in value }
    }
    @Test(arguments:[nil,Optional(CSLValue.bool(true)),.number(1),.string("true")])
    func explicitQuoteMarkersProtectTheSurnameWithoutRequiringInference(_ flag: CSLValue?) throws {
        var source = person()
        source["parse-names"] = flag
        let original = source
        let result = try CSLNameParsingTests().output(source)
        #expect(result.citations[0].plainText() == "[van Vale, Ada]")
        #expect(result.bibliography[0].body.plainText() == "van Vale, Ada")
        let prepared = CSLNameParts.parsed(source)
        #expect(prepared["family"] == .string("van Vale"))
        #expect(prepared["non-dropping-particle"] == .string(""))
        #expect(CSLNameParts.parsed(prepared) == prepared)
        #expect(source == original)
        #expect(try CSLNameParsingTests().output(person("van Vale")).citations[0].plainText() == "[van Vale, Ada]")
        #expect(try CSLNameParsingTests().output(person(extra:["given":.string("Ada de")])).citations[0].plainText() == "[van Vale, Ada de]")
    }
    @Test(arguments:[CSLValue.bool(false),.number(0),.string("false"),.string("0")])
    func explicitParsingOptOutRetainsLiteralQuotes(_ flag: CSLValue) throws {
        let source = person(extra:["parse-names":flag])
        #expect(CSLNameParts.parsed(source) == source)
        #expect(try CSLNameParsingTests().output(source).citations[0].plainText() == "[\"van Vale\", Ada]")
    }
    @Test func unbalancedCurlyAndMarkupBearingFieldsKeepTheirOwnSyntax() throws {
        for family in ["\"van Vale","van Vale\"","“van Vale”",#"<i>"van Vale"</i>"#] {
            let source = person(family)
            #expect(CSLNameParts.parsed(source) == source)
        }
        let institution: [String:CSLValue] = ["literal":.string("\"van Vale Society\""),"family":.string("\"van Vale\"")]
        #expect(CSLNameParts.parsed(institution) == institution)
        let explicit = person(extra:["non-dropping-particle":.string("de"),"dropping-particle":.string("la")])
        let prepared = CSLNameParts.parsed(explicit)
        #expect(prepared["non-dropping-particle"] == .string("de"))
        #expect(prepared["dropping-particle"] == .string("la"))
        #expect(prepared["family"] == .string("van Vale"))
    }
    @Test func suffixRescueAndPartFormattingUseTheProtectedFamily() throws {
        let source = person(extra:["given":.string("Ada,! Jr.")])
        let parts = #"<name-part name="family" font-weight="bold" prefix="(" suffix=")"/>"#
        let result = try CSLNameParsingTests().output(source,options:"",parts:parts)
        #expect(result.citations[0].plainText() == "[Ada (van Vale, Jr.)]")
        #expect(HtmlInlineRenderer().render(result.bibliography[0].body,context:.init()) == "Ada (<strong>van Vale</strong>, Jr.)")
    }
    @Test func sortingAndRepeatedAuthorIdentityShareTheSamePreparation() throws {
        let quoted = try CSLNamePartTests().item([person()],id:"q")
        let plain = try CSLNamePartTests().item([person("van Vale")],id:"p")
        let other = try CSLNamePartTests().item([person("Alpha")],id:"a")
        let rule = #"<names variable="author"><name name-as-sort-order="all"/></names>"#
        for key in [#"variable="author""#,#"macro="names""#] {
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"names\">\(rule)</macro><citation><sort><key \(key)/></sort><layout delimiter=\"; \">\(rule)</layout></citation><bibliography subsequent-author-substitute=\"—\"><sort><key \(key)/></sort><layout>\(rule)</layout></bibliography></style>"
            let result = try CSLStyle(xml:xml).format(items:[quoted,other,plain],citations:[.init(items:[.init(id:"q"),.init(id:"a"),.init(id:"p")])],linkCitations:false)
            #expect(result.bibliography.map(\.id) == ["a","q","p"])
            #expect(result.bibliography.map { $0.body.plainText() } == ["Alpha, Ada","van Vale, Ada","—"])
            #expect(result.citations[0].plainText() == "Alpha, Ada; van Vale, Ada; van Vale, Ada")
        }
    }
    @Test func quotesAreRemovedAcrossPublicationBackendsWithoutChangingCatalogFields() throws {
        let source = try CSLNamePartTests().item([person("\"Van Dyke\"",extra:["given":.string("Dick")])]), original = source.fields
        let rule = #"<names variable="author"><name/></names>"#
        let document = try CSLBlockLayoutTests().document([source],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains("Dick Van Dyke"))
            #expect(!result.contains("&quot;Van Dyke&quot;"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Dick Van Dyke"))
        #expect(source.fields == original)
    }
}
