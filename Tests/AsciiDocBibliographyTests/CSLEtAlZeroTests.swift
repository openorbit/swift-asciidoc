// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL zero-name truncation")
struct CSLEtAlZeroTests {
    let helper = CSLYearSuffixTests()
    func people(_ families: [String]) -> CSLValue { .array(families.map { .object(["family":.string($0)]) }) }
    func item(_ id: String = "a", families: [String] = ["Gray","Chen"], extra: [String:CSLValue] = [:]) throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string(id),"type":.string("book"),"title":.string("Title"),"author":people(families)]
        fields.merge(extra) { _, value in value }
        return try CSLItem(fields:fields)
    }
    func names(_ count: Int, role: String = "author", extra: String = "") -> String {
        "<names variable=\"\(role)\"><name form=\"short\" et-al-min=\"2\" et-al-use-first=\"\(count)\" \(extra)/></names>"
    }
    func makeStyle(_ body: String) throws -> CSLStyle {
        try helper.style(body,bibliography:body,enabled:"false")
    }
    @Test func zeroSuppressesOnlyAnActivelyTruncatedList() throws {
        let style = try makeStyle(names(0))
        #expect(try helper.format([item(families:["Gray"])],style:style).citations[0].plainText() == "Gray")
        #expect(try helper.format([item()],style:style).citations[0].plainText().isEmpty)
        let repeated = "<group delimiter=\" // \">\(names(0))\(names(1))</group>"
        #expect(try helper.format([item()],style:makeStyle(repeated)).bibliography[0].body.plainText() == "Gray et al.")
    }
    @Test func hiddenListsDoNotLeaveLabelsTermsOrAffixes() throws {
        let hidden = #"<names variable="editor" prefix="[" suffix="]"><name et-al-min="2" et-al-use-first="0" prefix="name:"/><label form="short" prefix=" (" suffix=")"/><et-al font-style="italic"/></names>"#
        let body = "<group delimiter=\" | \">\(hidden)<text variable=\"title\"/></group>"
        let result = try helper.format([item(extra:["editor":people(["Editor","Other"])])],style:makeStyle(body))
        #expect(result.citations[0].plainText() == "Title")
        #expect(result.bibliography[0].body.plainText() == "Title")
    }
    @Test func retainingOnlyTheLastNameDoesNotAddAnEllipsisOrDelimiter() throws {
        let body = names(0,extra:#"et-al-use-last="true" delimiter-precedes-et-al="always" prefix="[" suffix="]""#)
        #expect(try helper.format([item(families:["Gray","Chen","Park"])],style:makeStyle(body)).citations[0].plainText() == "[Park]")
    }
    @Test func subsequentZeroDoesNotChangeTheFirstCiteOrBibliography() throws {
        let body = #"<names variable="author"><name form="short" et-al-min="2" et-al-use-first="1" et-al-subsequent-min="2" et-al-subsequent-use-first="0"/></names><text variable="title" prefix=" "/>"#
        let style = try makeStyle(body)
        let result = try style.format(items:[item()],citations:[.init(items:[.init(id:"a")]),.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray et al. Title"," Title"])
        #expect(result.bibliography[0].body.plainText() == "Gray et al. Title")
    }
    @Test func invisibleSubstitutesDoNotConsumeLaterNameVariables() throws {
        let hidden = names(0,role:"editor")
        let body = "<group delimiter=\" | \"><names variable=\"author\"><substitute>\(hidden)<text variable=\"publisher\"/></substitute></names><names variable=\"editor\"><name form=\"short\"/></names><text variable=\"publisher\"/></group>"
        let source = try item(families:[],extra:["editor":people(["Gray","Chen"]),"publisher":.string("Press")]), original = source.fields
        #expect(try helper.format([source],style:makeStyle(body)).citations[0].plainText() == "Press | Gray, Chen")
        #expect(source.fields == original)
    }
    @Test func countFormReportsTheActualRetainedNameCount() throws {
        for (extra,expected) in [("","0"),(#"et-al-use-last="true""#,"1")] {
            let body = "<names variable=\"author\"><name form=\"count\" et-al-min=\"2\" et-al-use-first=\"0\" \(extra)/></names>"
            #expect(try helper.format([item()],style:makeStyle(body)).citations[0].plainText() == expected)
        }
    }
    @Test func disambiguationOfAnotherListDoesNotResurrectHiddenNames() throws {
        let body = "<group delimiter=\" | \">\(names(0))\(names(1))</group>"
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation disambiguate-add-names=\"true\"><layout delimiter=\"; \">\(body)</layout></citation></style>")
        let result = try helper.format([item("a",families:["Gray","Chen"]),item("b",families:["Gray","Park"])],style:style)
        #expect(result.citations[0].plainText() == "Gray, Chen; Gray, Park")
    }
    @Test(arguments:[#"et-al-use-first="-1""#,#"et-al-subsequent-use-first="-1""#,#"et-al-use-first="101""#,#"et-al-min="0""#])
    func invalidValuesRemainRejected(_ attributes: String) throws {
        #expect(throws: CSLError.self) { try helper.style("<names variable=\"author\"><name \(attributes)/></names>") }
    }
    @Test func hiddenNamesReachAllBackendsWithoutChangingTheirSource() throws {
        let source = try item(), original = source.fields
        let body = names(0) + #"<text variable="title"/>"#
        let style = try makeStyle(body)
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Title"))
            #expect(!output.contains("Gray"))
            #expect(!output.contains("et al."))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries.count == 1)
        #expect(source.fields == original)
    }
}
