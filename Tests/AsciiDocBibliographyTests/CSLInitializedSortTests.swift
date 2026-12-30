// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL initialized names in macro sort keys")
struct CSLInitializedSortTests {
    func item(_ id: String, given: String, second: String? = nil, role: String = "author") throws -> CSLItem {
        var names: [CSLValue] = [.object(["family":.string("Gray"),"given":.string(given)])]
        if let second { names.append(.object(["family":.string(second)])) }
        return try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(id),role:.array(names)])
    }
    func style(_ name: String = #"initialize-with=". ""#, key: String = #"macro="names""#, root: String = "", citation: String = "", bibliography: String = "", macro: String? = nil, extraKeys: String = "", descending: Bool = false) throws -> CSLStyle {
        let macro = macro ?? "<names variable=\"author\"><name \(name)/></names>"
        let sort = "<sort><key \(key) sort=\"\(descending ? "descending" : "ascending")\"/>\(extraKeys)</sort>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(root)><macro name=\"names\">\(macro)</macro><citation \(citation)>\(sort)<layout delimiter=\", \"><text variable=\"title\"/></layout></citation><bibliography \(bibliography)>\(sort)<layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func format(_ items: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test(arguments:[". ",".",""])
    func initializedFirstNamesLetLaterNamesDetermineOrder(_ terminator: String) throws {
        let items = try [item("Zulu",given:"James",second:"Zulu"),item("Alpha",given:"John",second:"Alpha")]
        let result = try format(items,style:style("initialize-with=\"\(terminator)\""))
        #expect(result.citations[0].plainText() == "Alpha, Zulu")
        #expect(result.bibliography.map(\.id) == ["Alpha","Zulu"])
        #expect(items[0]["author"]?.array?.first?.object?["given"]?.string == "James")
    }
    @Test func fullGivenNamesRemainAvailableThroughDirectKeysAndInitializeFalse() throws {
        let items = try [item("Zulu",given:"James",second:"Zulu"),item("Alpha",given:"John",second:"Alpha")]
        for style in [try style(key:#"variable="author""#,root:#"initialize-with=". ""#),try style(#"initialize-with=". " initialize="false""#),try style("")] {
            #expect(try format(items,style:style).bibliography.map(\.id) == ["Zulu","Alpha"])
        }
        #expect(try format(items,style:style(#"form="short" initialize-with=". ""#)).bibliography.map(\.id) == ["Alpha","Zulu"])
    }
    @Test func inheritedOptionsHaveIndependentCitationAndBibliographyScopes() throws {
        let items = try [item("Zulu",given:"James",second:"Zulu"),item("Alpha",given:"John",second:"Alpha")]
        let result = try format(items,style:style("",root:#"initialize-with=". ""#,bibliography:#"initialize="false""#))
        #expect(result.citations[0].plainText() == "Alpha, Zulu")
        #expect(result.bibliography.map(\.id) == ["Zulu","Alpha"])
        let local = try format(items,style:style(#"initialize="true""#,root:#"initialize-with=". " initialize="false""#))
        #expect(local.bibliography.map(\.id) == ["Alpha","Zulu"])
    }
    @Test func existingInitialsNormalizeAndHyphenRulesAffectOnlyTheDerivedKeys() throws {
        let initials = try [item("Zulu",given:"J.Q.",second:"Zulu"),item("Alpha",given:"J. Q.",second:"Alpha")]
        for initialize in ["true","false"] {
            #expect(try format(initials,style:style("initialize-with=\". \" initialize=\"\(initialize)\"")).bibliography.map(\.id) == ["Alpha","Zulu"])
        }
        let hyphens = try [item("Zulu",given:"Jean-Luc",second:"Zulu"),item("Alpha",given:"John Luke",second:"Alpha")]
        #expect(try format(hyphens,style:style(root:#"initialize-with-hyphen="false""#)).bibliography.map(\.id) == ["Alpha","Zulu"])
    }
    @Test func initializationReachesNestedSubstitutesAndDoesNotMutateRichInput() throws {
        let items = try [item("Zulu",given:"<i>James</i>",second:"Zulu",role:"editor"),item("Alpha",given:"John",second:"Alpha",role:"editor")]
        let original = items
        let macro = #"<group><names variable="author"><substitute><names variable="editor"><name initialize-with=". "/></names></substitute></names></group>"#
        let result = try format(items,style:style(macro:macro))
        #expect(result.bibliography.map(\.id) == ["Alpha","Zulu"])
        #expect(items == original)
    }
    @Test(arguments:[false,true])
    func completeTiesUseSecondaryKeysAndMissingValuesStayLast(_ descending: Bool) throws {
        let items = try [item("Zulu",given:"James"),CSLItem(fields:["id":.string("Missing"),"type":.string("book"),"title":.string("Missing")]),item("Alpha",given:"John")]
        let result = try format(items,style:style(extraKeys:#"<key variable="title"/>"#,descending:descending))
        #expect(result.bibliography.map(\.id) == ["Alpha","Zulu","Missing"])
    }
    @Test func sortedBibliographiesReachAllThreeBackends() throws {
        let items = try [item("Zulu",given:"James",second:"Zulu"),item("Alpha",given:"John",second:"Alpha")]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"bibliography::[include=all]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let a = try #require(output.range(of:">Alpha<")), z = try #require(output.range(of:">Zulu<"))
            #expect(a.lowerBound < z.lowerBound)
        }
        let pdf = try NativePDFRenderer().render(document)
        let json = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(json["bibliographyEntries"] as? [[String:Any]])
        let bodies = entries.map { entry in
            ((entry["paragraphs"] as? [[String:Any]]) ?? []).map { paragraph in
                ((paragraph["runs"] as? [[String:Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }.joined(separator:" ")
        }
        #expect(bodies == ["Alpha","Zulu"])
    }
}
