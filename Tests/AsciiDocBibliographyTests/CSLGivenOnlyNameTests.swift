// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL given-only personal names")
struct CSLGivenOnlyNameTests {
    func item(_ id: String = "a", name: [String:CSLValue] = ["given":.string("Aurora")], role: String = "author") throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(id),role:.array([.object(name)])])
    }
    func result(_ rule: String, name: [String:CSLValue] = ["given":.string("Aurora")], role: String = "author") throws -> CSLResult {
        try CSLNameCountTests().style(rule).format(items:[item(name:name,role:role)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:["initialize-with=\". \"","initialize-with=\"\"","initialize-with=\". \" name-as-sort-order=\"all\"","initialize-with=\". \" initialize=\"false\""])
    func missingOrEmptyFamilyPreservesFullGivenName(_ options: String) throws {
        let rule = "<names variable=\"author\"><name \(options)/></names>"
        for name: [String:CSLValue] in [["given":.string("Aurora Mae")],["given":.string("Aurora Mae"),"family":.string("")]] {
            let value = try result(rule,name:name)
            #expect(value.citations[0].plainText() == "Aurora Mae")
            #expect(value.bibliography[0].body.plainText() == "Aurora Mae")
            #expect(value.bibliography[0].citation.plainText() == "Aurora Mae")
        }
        #expect(try result(rule,name:["given":.string("Aurora Mae"),"family":.string("Gray")]).citations[0].plainText().contains("Gray"))
    }
    @Test func shortFormDoesNotInventASurnameAndLiteralNamesKeepPriority() throws {
        let rule = #"<names variable="author"><name form="short"/></names>"#
        #expect(try result(rule).citations[0].isEmpty)
        #expect(try result(rule,name:["given":.string("Aurora"),"literal":.string("The Academy")]).citations[0].plainText() == "The Academy")
        let full = #"<names variable="author"><name initialize-with=". "/></names>"#
        #expect(try result(full,name:["given":.string("Aurora Mae"),"family":.string("Gray")]).citations[0].plainText() == "A. M. Gray")
    }
    @Test func namePartStylingAndRoleSubstitutesPreserveTheIdentifyingName() throws {
        let rule = #"<names variable="author"><name initialize-with=". " name-as-sort-order="all"><name-part name="given" font-style="italic" prefix="[" suffix="]"/><name-part name="family" font-weight="bold"/></name><substitute><names variable="editor"/></substitute></names>"#
        let value = try result(rule,role:"editor")
        #expect(value.citations[0].plainText() == "[Aurora]")
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "[<em>Aurora</em>]")
        #expect(try result(rule,name:["family":.string("Gray"),"given":.string("Aurora")]).citations[0].plainText() == "Gray, [A.]")
    }
    @Test func directAndInitializedMacroSortKeysCompareTheCompleteName() throws {
        let records = try [item("Zulu",name:["given":.string("Aurora")]),item("Alpha",name:["given":.string("Amara")]),item("Family",name:["family":.string("Ames"),"given":.string("Jane")])]
        let original = records
        let helper = CSLInitializedSortTests()
        for style in [try helper.style(extraKeys:#"<key variable="title"/>"#),try helper.style(key:#"variable="author""#,extraKeys:#"<key variable="title"/>"#)] {
            let value = try helper.format(records,style:style)
            #expect(value.bibliography.map(\.id) == ["Alpha","Family","Zulu"])
            #expect(value.citations[0].plainText() == "Alpha, Family, Zulu")
        }
        #expect(records == original)
    }
    @Test func namesWithoutAnyIdentifyingFieldStillFail() throws {
        for children in ["",#"<name-part name="given" font-style="italic"/>"#] {
            let rule = "<names variable=\"author\"><name>\(children)</name></names>"
            #expect(throws:CSLError.self) { try result(rule,name:["suffix":.string("Jr.")]) }
        }
    }
    @Test func givenOnlyNamesReachAllPublicationBackends() throws {
        let style = try CSLNameCountTests().style(#"<names variable="author"><name initialize-with=". "/></names>"#)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Aurora").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Aurora"))
    }
}
