// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL conditional bibliography displays")
struct CSLBlockConditionalTests {
    let wrappers = CSLBlockWrapperTests()
    @Test func firstMatchingBranchControlsFieldsAndFormatting() throws {
        let body = #"<choose><if type="article-journal"><text value="Article" display="block"/></if><else-if variable="publisher" prefix="[" suffix="]" font-style="italic"><text variable="title" display="block"/><text variable="publisher" display="block"/></else-if><else><text value="Fallback" display="block"/></else></choose>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("Press")])
        #expect(result.parts.map { $0.body.plainText() } == ["[Alpha","Press]"])
        #expect(HtmlInlineRenderer().render(result.parts[0].body,context:.init()).contains("<em>Alpha</em>"))
        #expect(try wrappers.entry(body).parts.map { $0.body.plainText() } == ["Fallback"])
        #expect(try wrappers.entry(body,extra:["type":.string("article-journal"),"publisher":.string("Press")]).parts.map { $0.body.plainText() } == ["Article"])
    }
    @Test func matchModesAndMissingBranchesDoNotLeakOutput() throws {
        let body = #"<choose><if variable="publisher abstract" match="all"><text value="All" display="block"/></if><else-if variable="publisher abstract" match="any"><text value="Any" display="block"/></else-if><else-if variable="publisher abstract" match="none"><text value="None" display="block"/></else-if></choose>"#
        #expect(try wrappers.entry(body).body.plainText() == "None")
        #expect(try wrappers.entry(body,extra:["publisher":.string("Press")]).body.plainText() == "Any")
        #expect(try wrappers.entry(body,extra:["publisher":.string("Press"),"abstract":.string("Summary")]).body.plainText() == "All")
        let missing = #"<choose prefix="[" suffix="]"><if variable="abstract"><text variable="abstract" display="block"/></if></choose><text variable="title" display="block"/>"#
        #expect(try wrappers.entry(missing).parts.map { $0.body.plainText() } == ["Alpha"])
    }
    @Test func branchesPropagateGroupPresenceWithoutActingAsGroups() throws {
        // A literal in an if branch does not count as a populated child group.
        let body = #"<group><choose><if type="book"><text value="Literal" display="block"/></if></choose><text variable="abstract" display="block"/></group><text variable="title" display="block"/>"#
        #expect(try wrappers.entry(body).parts.map { $0.body.plainText() } == ["Alpha"])
        #expect(try wrappers.entry(body,extra:["abstract":.string("Summary")]).parts.map { $0.body.plainText() } == ["Literal","Summary","Alpha"])
        let empty = #"<choose><if type="book"><text value="Literal" display="block"/><text variable="abstract" display="block"/></if></choose>"#
        #expect(try wrappers.entry(empty).body.plainText() == "Literal")
    }
    @Test func rowOnlyBranchesAndMacroScopesRetainGeometry() throws {
        let macros = "<macro name=\"row\">\(wrappers.blocks.row)</macro>"
        let body = wrappers.blocks.heading + #"<choose><if type="book" prefix="[" suffix="]"><text macro="row"/></if><else><text variable="title" display="right-inline"/></else></choose>"#
        let result = try wrappers.entry(body,macros:macros)
        #expect(result.parts.count == 2)
        #expect(result.parts[1].label.plainText() == "[2000")
        #expect(result.parts[1].body.plainText() == "Alpha]")
        #expect(!result.parts[1].fullWidth)
    }
    @Test func unselectedNamesDoNotConsumeRepeatedAuthorState() throws {
        let body = "<choose><if variable=\"abstract\">\(wrappers.blocks.heading)</if></choose>\(wrappers.blocks.heading)\(wrappers.blocks.row)"
        let result = try wrappers.helper.format(wrappers.blocks.records(),style:wrappers.blocks.style(body))
        #expect(result.bibliography.map { $0.parts.count } == [2,1,2])
        #expect(result.bibliography[0].parts[0].body.plainText() == "Gray")
        #expect(result.bibliography[2].parts[0].body.plainText() == "Chen")
    }
    @Test func unreachableBranchesAreValidatedBeforeRendering() throws {
        let nested = #"<choose><if type="book"><text variable="title" display="block"/></if><else><group display="block"><text variable="publisher" display="block"/></group></else></choose>"#
        #expect(throws: CSLError.self) { try wrappers.blocks.style(nested) }
        let transform = #"<choose><if type="book"><text variable="title" display="block"/></if><else font-variant="unsupported"><text variable="publisher" display="block"/></else></choose>"#
        #expect(throws: CSLError.self) { try wrappers.blocks.style(transform) }
    }
    @Test func disambiguationConditionsAdvanceOncePerSelectedPath() throws {
        let names = #"<names variable="author"><name form="short"/></names>"#
        let title = #"<choose><if disambiguate="true"><text variable="title"/></if></choose>"#
        let edition = #"<choose><if disambiguate="true"><text variable="edition"/></if></choose>"#
        let citation = "<group delimiter=\", \">\(names)\(title)\(edition)</group>"
        let bibliography = "<group display=\"block\">\(names)</group>" + title.replacingOccurrences(of:"variable=\"title\"",with:"variable=\"title\" display=\"block\"") + edition.replacingOccurrences(of:"variable=\"edition\"",with:"variable=\"edition\" display=\"block\"")
        let items = try [wrappers.helper.item("a",title:"First"),wrappers.helper.item("b",title:"Second"),wrappers.helper.item("c",title:"Same",family:"Park",extra:["edition":.number(3)]),wrappers.helper.item("d",title:"Same",family:"Park",extra:["edition":.number(4)])]
        let style = try wrappers.helper.style(citation,bibliography:bibliography,enabled:"false")
        let result = try wrappers.helper.format(items,style:style)
        #expect(result.citations[0].plainText() == "Gray, First; Gray, Second; Park, Same, 3; Park, Same, 4")
        #expect(result.bibliography.map { $0.parts.map { $0.body.plainText() } } == [["Gray","First"],["Gray","Second"],["Park","Same","3"],["Park","Same","4"]])
    }
    @Test func deepConditionalMacrosAndUnselectedExpansionRemainBounded() throws {
        var macros = "<macro name=\"m0\">\(wrappers.fields)</macro>"
        for n in 1...31 { macros += "<macro name=\"m\(n)\"><choose><if type=\"book\"><text macro=\"m\(n-1)\"/></if></choose></macro>" }
        let result = try wrappers.entry(#"<text macro="m31"/>"#,extra:["publisher":.string("Press")],macros:macros)
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha","Press"])
        var expanding = #"<macro name="e0"><text variable="title" display="block"/></macro>"#
        for n in 1...15 { expanding += "<macro name=\"e\(n)\"><text macro=\"e\(n-1)\"/><text macro=\"e\(n-1)\"/></macro>" }
        let body = #"<choose><if type="book"><text variable="title" display="block"/></if><else><text macro="e15"/></else></choose>"#
        #expect(throws: CSLError.self) { try wrappers.blocks.style(body,macros:expanding) }
    }
    @Test func selectedBlocksReachAllPublicationBackends() throws {
        let body = "<choose><if type=\"book\"><group prefix=\"[\" suffix=\"]\">\(wrappers.fields)</group></if><else><text value=\"Hidden\" display=\"block\"/></else></choose>"
        let source = try wrappers.record(["publisher":.string("Press")]), original = source.fields
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Alpha"))
            #expect(output.contains("Press"))
            #expect(!output.contains("Hidden"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
}
