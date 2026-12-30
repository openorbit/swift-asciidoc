// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL substituted-variable suppression")
struct CSLSubstituteSuppressionTests {
    let titleFallback = #"<names variable="author"><substitute><text variable="title"/></substitute></names>"#
    func item(_ fields: [String:CSLValue] = [:]) throws -> CSLItem { try CSLEmptySortKeyTests().item("one",fields) }
    func output(_ rule: String, fields: [String:CSLValue] = [:], macros: String = "") throws -> String {
        let style = try CSLNameCountTests().style(rule,macros:macros)
        return try style.format(items:[item(fields)],citations:[.init(items:[.init(id:"one")])],linkCitations:false).citations[0].plainText()
    }
    @Test func substitutionSuppressesLaterUsesButRetainsEarlierAndOrdinaryRepeats() throws {
        let title = #"<text variable="title"/>"#
        #expect(try output("<group delimiter=\" | \">\(titleFallback)\(title)</group>") == "one")
        #expect(try output("<group delimiter=\" | \">\(title)\(title)\(titleFallback)\(title)</group>") == "one | one | one")
        #expect(try output("<group delimiter=\" | \">\(titleFallback)\(title)</group>",fields:["author":CSLNameLabelTests().people(["Gray"])]) == "Gray | one")
    }
    @Test func suppressionStartsInsideTheSelectedCandidateAndCrossesNestedMacros() throws {
        let rule = #"<group delimiter=" | "><names variable="author"><substitute><text macro="editors"/><text variable="title"/></substitute></names><names variable="editor"/><text variable="title"/></group>"#
        let macros = #"<macro name="inner"><names variable="editor"><name/><label prefix=" (" suffix=")"/></names></macro><macro name="editors"><text macro="inner"/><text macro="inner"/></macro>"#
        #expect(try output(rule,fields:["editor":CSLNameLabelTests().people(["Gray"])],macros:macros) == "Gray (editor) | one")
        #expect(try output(rule,macros:macros) == "one")
    }
    @Test func conditionsKeepSourcePresenceWhileSuppressedGroupsAndLabelsDisappear() throws {
        let rule = #"<group delimiter=" | "><names variable="author"><substitute><number variable="edition"/></substitute></names><group prefix="[" suffix="]"><text value="edition "/><number variable="edition"/><label variable="edition"/></group><choose><if variable="edition" is-numeric="edition"><text value="present"/></if><else><text value="missing"/></else></choose></group>"#
        #expect(try output(rule,fields:["edition":.number(2)]) == "2 | present")
    }
    @Test func combinedNamesAndAggregateCountsConsumeTheirOriginalRoles() throws {
        let people = CSLNameLabelTests().people(["Gray","Chen"])
        let fields = ["editor":people,"translator":people]
        for form in ["long","count"] {
            let rule = "<group delimiter=\" | \"><names variable=\"author\"><name form=\"\(form)\"/><substitute><names variable=\"editor translator\"/></substitute></names><names variable=\"editor\"/><names variable=\"translator\"/></group>"
            #expect(try output(rule,fields:fields) == (form == "count" ? "2" : "Gray, Chen"))
        }
        let nested = #"<group delimiter=" | "><names variable="author"><substitute><names variable="editor"><substitute><names variable="translator"/></substitute></names></substitute></names><names variable="translator"/><names variable="editor"/></group>"#
        #expect(try output(nested,fields:["translator":people]) == "Gray, Chen")
        let customRole = #"<group delimiter=" | "><names variable="author"><substitute><names variable="editortranslator"/></substitute></names><names variable="editortranslator"/><names variable="editor"/></group>"#
        #expect(try output(customRole,fields:["editortranslator":CSLNameLabelTests().people(["Custom"]),"editor":CSLNameLabelTests().people(["Editor"])]) == "Custom | Editor")
        let laterFallback = #"<group delimiter=" | "><names variable="author"><substitute><names variable="editor"/></substitute></names><names variable="editor"><substitute><text variable="publisher"/></substitute></names></group>"#
        #expect(try output(laterFallback,fields:["editor":people,"publisher":.string("Press")]) == "Gray, Chen | Press")
    }
    @Test func dateAndNumberSubstitutesAreConsumedButLabelOnlyCandidatesDoNotConsumeValues() throws {
        let date: CSLValue = .object(["date-parts":.array([.array([.number(2025)])])])
        let rule = #"<group delimiter=" | "><names variable="author"><substitute><group delimiter="/"><date variable="issued"><date-part name="year"/></date><number variable="edition"/></group></substitute></names><date variable="issued"><date-part name="year"/></date><number variable="edition"/></group>"#
        #expect(try output(rule,fields:["issued":date,"edition":.number(3)]) == "2025/3")
        let label = #"<group delimiter=" | "><names variable="author"><substitute><label variable="page"/></substitute></names><text variable="page"/></group>"#
        #expect(try output(label,fields:["page":.string("12")]) == "page | 12")
        let invisible = #"<group delimiter=" | "><names variable="author"><substitute><group strip-periods="true"><text variable="publisher"/></group></substitute></names><text variable="publisher"/></group>"#
        #expect(try output(invisible,fields:["publisher":.string("...")]) == "...")
    }
    @Test func eachOccurrenceEntryHelperAndSortKeyHasIndependentSuppression() throws {
        let macros = "<macro name=\"fallback\">\(titleFallback)<text variable=\"title\"/></macro>"
        let rule = #"<group delimiter=" | "><text macro="fallback"/><text variable="title"/></group>"#
        let sort = #"<sort><key macro="fallback"/><key variable="title"/></sort>"#
        let style = try CSLNameCountTests().style(rule,macros:macros,sort:sort)
        let records = try [CSLEmptySortKeyTests().item("Beta"),CSLEmptySortKeyTests().item("Alpha")]
        let citations: [CSLCitation] = [.init(items:[.init(id:"Beta"),.init(id:"Alpha"),.init(id:"Beta")]),.init(items:[.init(id:"Beta")])]
        let result = try style.format(items:records,citations:citations)
        #expect(result.citations.map { $0.plainText() } == ["Alpha, Beta, Beta","Beta"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Alpha","Beta"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Alpha","Beta"])
        #expect(try style.format(items:records,citations:citations).citations == result.citations)
        #expect(records[0]["title"] == .string("Beta"))
        // A second macro key must see a publisher consumed by the first key.
        let secondary = #"<sort><key macro="fallback"/><key macro="title"/></sort>"#
        let definitions = #"<macro name="fallback"><names variable="author"><substitute><text variable="publisher"/></substitute></names></macro><macro name="title"><choose><if variable="edition"><text variable="publisher"/></if></choose></macro>"#
        let tied = try [CSLEmptySortKeyTests().item("Alpha",["publisher":.string("Same")]),CSLEmptySortKeyTests().item("Zeta",["publisher":.string("Same"),"edition":.number(1)])]
        try CSLEmptySortKeyTests().check(tied,style:CSLNameCountTests().style(#"<text variable="title"/>"#,macros:definitions,sort:secondary),expected:["Zeta","Alpha"])
    }
    @Test func flushMarginFieldsFollowSourceOrderBeforeTheBody() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><text variable=\"title\"/></layout></citation><bibliography second-field-align=\"flush\"><layout>\(titleFallback)<text variable=\"title\"/><text variable=\"publisher\"/></layout></bibliography></style>")
        let r = try style.format(items:[item(["publisher":.string("Press")])],citations:[.init(items:[.init(id:"one")])])
        #expect(r.bibliography[0].label.plainText() == "one")
        #expect(r.bibliography[0].body.plainText() == "Press")
    }
    @Test func substitutedRichValuesReachEveryBackendOnlyOncePerOccurrence() throws {
        let rule = "<group delimiter=\" | \">\(titleFallback)<text variable=\"title\"/></group>"
        let style = try CSLNameCountTests().style(rule)
        let rich = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string("A <i>rich</i> title")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[rich])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:backend == .html5 ? "A <em>rich</em> title" : "A <emphasis role=\"italic\">rich</emphasis> title").count == 3)
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        let bodies = entries.map { entry in
            ((entry["paragraphs"] as? [[String:Any]]) ?? []).map { paragraph in
                ((paragraph["runs"] as? [[String:Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }.joined(separator:" ")
        }
        #expect(bodies == ["A rich title"])
    }
}
