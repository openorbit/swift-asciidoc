// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL substitution of individual repeated names")
struct CSLRepeatedNameRuleTests {
    let helper = CSLRepeatedAuthorTests()
    let modes = ["complete-each","partial-each","partial-first"]
    func records(_ lists: [[String]]) throws -> [CSLItem] {
        try lists.enumerated().map { try helper.item("r\($0.offset)",["author":helper.people($0.element)]) }
    }
    func bodies(_ items: [CSLItem], mode: String, rule: String = #"<names variable="author"><name and="text"/></names>"#, marker: String? = "—") throws -> [String] {
        try helper.format(items,style:helper.style(rule,marker:marker,ruleName:mode)).bibliography.map { $0.body.plainText() }
    }
    @Test(arguments:[
        ("complete-all",["Gray","—","Gray, Chen, and Park","Gray and Lind","Gray, Smith, and Young","—","Gray, Zulu, et al.","—"]),
        ("complete-each",["Gray","—","Gray, Chen, and Park","Gray and Lind","Gray, Smith, and Young","—, —, and —","Gray, Zulu, et al.","—, —, et al."]),
        ("partial-each",["Gray","—","—, Chen, and Park","— and Lind","—, Smith, and Young","—, —, and —","—, Zulu, et al.","—, —, et al."]),
        ("partial-first",["Gray","—","—, Chen, and Park","— and Lind","—, Smith, and Young","—, Smith, and Young","—, Zulu, et al.","—, Zulu, et al."])
    ])
    func allFourRulesFollowTheirMatchingAndAbbreviationSemantics(_ example: (String,[String])) throws {
        let items = try records([["Gray"],["Gray"],["Gray","Chen","Park"],["Gray","Lind"],["Gray","Smith","Young"],["Gray","Smith","Young"],["Gray","Zulu","One","Two"],["Gray","Zulu","Three","Four"]])
        let rule = #"<names variable="author"><name and="text" et-al-min="4" et-al-use-first="2"/></names>"#
        #expect(try bodies(items,mode:example.0,rule:rule) == example.1)
    }
    @Test func prefixMatchingStopsAtTheFirstMismatchAndDoesNotComparePriorMarkers() throws {
        let items = try records([["Gray","Chen","Park"],["Gray","Lind","Park"],["Fox","Lind","Park"],["Fox","Lind","Park"]])
        #expect(try bodies(items,mode:"partial-each") == ["Gray, Chen, and Park","—, Lind, and Park","Fox, Lind, and Park","—, —, and —"])
        #expect(try bodies(items,mode:"partial-first") == ["Gray, Chen, and Park","—, Lind, and Park","Fox, Lind, and Park","—, Lind, and Park"])
        #expect(try bodies(items,mode:"complete-each") == ["Gray, Chen, and Park","Gray, Lind, and Park","Fox, Lind, and Park","—, —, and —"])
    }
    @Test func markersKeepListFormattingLabelsAndOuterAffixesWithoutNamePartFormatting() throws {
        let items = try [helper.item("a",["editor":helper.people(["Gray","Chen"])]),helper.item("b",["editor":helper.people(["Gray","Chen"])])]
        let rule = #"<names variable="editor" prefix="[" suffix="]" font-weight="bold"><name and="text"><name-part name="family" font-style="italic"/></name><label prefix=" (" suffix=")"/></names>"#
        let result = try helper.format(items,style:helper.style(rule,ruleName:"complete-each"))
        #expect(HtmlInlineRenderer().render(result.bibliography[0].body,context:.init()) == "[<strong><em>Gray</em> and <em>Chen</em> (editors)</strong>]")
        #expect(HtmlInlineRenderer().render(result.bibliography[1].body,context:.init()) == "[<strong>— and — (editors)</strong>]")
        let escaped = try helper.format(items,style:helper.style(rule,marker:"&lt;repeat &amp; ref&gt;",ruleName:"complete-each"))
        #expect(escaped.bibliography[1].body.plainText() == "[<repeat & ref> and <repeat & ref> (editors)]")
        #expect(HtmlInlineRenderer().render(escaped.bibliography[1].body,context:.init()).contains("&lt;repeat &amp; ref&gt;"))
    }
    @Test func emptyMarkersRetainTheChosenListPunctuation() throws {
        #expect(try bodies(records([["Gray","Chen"],["Gray","Chen"]]),mode:"complete-each",marker:"") == ["Gray and Chen"," and "])
        #expect(try bodies(records([["Gray","Chen","Park"],["Gray","Lind","Park"]]),mode:"partial-each",marker:"") == ["Gray, Chen, and Park","Lind, and Park"])
    }
    @Test(arguments:["complete-each","partial-each","partial-first"])
    func emptyNameFallbackReplacementsRemainSuccessfulAndKeepTheirIdentity(_ mode: String) throws {
        let items = try (0..<3).map { try helper.item("r\($0)",["editor":helper.people(["Gray"]),"publisher":.string("UNWANTED")]) }
        let rule = #"<group delimiter=" | "><names variable="author"><substitute><group><names variable="editor"/></group><text variable="publisher"/></substitute></names><names variable="editor"/></group>"#
        #expect(try bodies(items,mode:mode,rule:rule,marker:"") == ["Gray","",""])
        #expect(try bodies(items,mode:mode,rule:rule) == ["Gray","—","—"])
    }
    @Test(arguments:["complete-each","partial-each","partial-first"])
    func fieldFallbacksAreSingleValuesAndDoNotMatchPersonalNames(_ mode: String) throws {
        let rule = #"<group><names variable="author"><substitute><text variable="publisher"/></substitute></names></group><text variable="publisher"/>"#
        let items = try (0..<3).map { try helper.item("r\($0)",["publisher":.string("Same publisher")]) }
        #expect(try bodies(items,mode:mode,rule:rule) == ["Same publisher","—","—"])
        #expect(try bodies(items,mode:mode,rule:rule,marker:"") == ["Same publisher","",""])
        let mixed = try [helper.item("a",["publisher":.string("Gray")]),helper.item("b",["author":helper.people(["Gray"])])]
        #expect(try bodies(mixed,mode:mode,rule:rule) == ["Gray","Gray"])
    }
    @Test func shortSurnamesStillCompareGivenPartsAndRetainedLastNamesParticipate() throws {
        func name(_ given: String) -> CSLValue { .array([.object(["family":.string("Smith"),"given":.string(given)])]) }
        let items = try [helper.item("a",["author":name("Amy")]),helper.item("b",["author":name("Bob")])]
        let short = #"<names variable="author"><name form="short"/></names>"#
        for mode in modes { #expect(try bodies(items,mode:mode,rule:short) == ["Smith","Smith"]) }
        let last = #"<names variable="author"><name et-al-min="3" et-al-use-first="1" et-al-use-last="true"/></names>"#
        let values = try records([["Gray","Chen","Park"],["Gray","Lind","Smith"]])
        #expect(try bodies(values,mode:"partial-each",rule:last) == ["Gray, … Park","—, … Smith"])
        #expect(try bodies(values,mode:"complete-each",rule:last) == ["Gray, … Park","Gray, … Smith"])
    }
    @Test func matchingFollowsNameOrderAcrossRoleLists() throws {
        let items = try [helper.item("a",["author":helper.people(["Gray","Chen"]),"editor":helper.people(["Park"])]),helper.item("b",["author":helper.people(["Gray"]),"editor":helper.people(["Chen","Park"])]),helper.item("c",["author":helper.people(["Gray"]),"editor":helper.people(["Chen","Park"])])]
        let rule = #"<names variable="author editor" delimiter="; "><name and="text"/></names>"#
        #expect(try bodies(items,mode:"partial-each",rule:rule) == ["Gray and Chen; Park","—; — and —","—; — and —"])
        #expect(try bodies(items,mode:"partial-first",rule:rule) == ["Gray and Chen; Park","—; Chen and Park","—; Chen and Park"])
        #expect(try bodies(items,mode:"complete-each",rule:rule) == ["Gray and Chen; Park","—; — and —","—; — and —"])
        #expect(try bodies(items,mode:"complete-all",rule:rule) == ["Gray and Chen; Park","—","—"])
    }
    @Test func countsRemainScalarAndOnlyTheFirstNamesElementIsEligible() throws {
        let items = try [helper.item("a",["author":helper.people(["Gray","Chen"]),"editor":helper.people(["Park"])]),helper.item("b",["author":helper.people(["Gray","Chen"]),"editor":helper.people(["Park"])])]
        let count = #"<group delimiter=" | "><names variable="author"><name form="count"/></names><names variable="editor"/></group>"#
        let names = #"<group delimiter=" | "><names variable="author"><name and="text"/></names><names variable="editor"/></group>"#
        for mode in modes {
            #expect(try bodies(items,mode:mode,rule:count) == ["2 | Park","2 | Park"])
            #expect(try bodies(items,mode:mode,rule:names).last == (mode == "partial-first" ? "— and Chen | Park" : "— and — | Park"))
            #expect(try bodies(items,mode:mode,rule:names,marker:nil) == ["Gray and Chen | Park","Gray and Chen | Park"])
        }
    }
    @Test func casingAndProtectionApplyAfterReplacementWithoutMutatingSourceOrCitations() throws {
        let items = try records([["Gray","<span class='nocase'>iPad</span>"],["Gray","<span class='nocase'>eBay</span>"]])
        let original = items
        let rule = #"<names variable="author" text-case="uppercase"><name and="text"><name-part name="family"/></name></names>"#
        let result = try helper.format(items,style:helper.style(rule,marker:"repeat",ruleName:"partial-each"))
        #expect(result.bibliography.map { $0.body.plainText() } == ["GRAY AND iPad","REPEAT AND eBay"])
        #expect(result.citations[0].plainText() == "GRAY AND iPad | GRAY AND eBay")
        #expect(result.bibliography.map { $0.citation.plainText() } == ["GRAY AND iPad","GRAY AND eBay"])
        #expect(items == original)
    }
    @Test(arguments:["complete-each","partial-each","partial-first"])
    func deeplyNestedNameFallbacksStillRenderWithinTheStackLimit(_ mode: String) throws {
        let nesting = 12
        let macros = (0..<nesting).map { index in
            let body = index+1 == nesting ? #"<names variable="author"><substitute><names variable="editor"/></substitute></names>"# : "<text macro=\"m\(index+1)\"/>"
            return "<macro name=\"m\(index)\"><group>\(body)</group></macro>"
        }.joined()
        let items = try [helper.item("a",["editor":helper.people(["Gray"])]),helper.item("b",["editor":helper.people(["Gray"])])]
        let style = try helper.style(#"<text macro="m0"/>"#,marker:"",ruleName:mode,extra:macros)
        #expect(try helper.format(items,style:style).bibliography.map { $0.body.plainText() } == ["Gray",""])
    }
    @Test func individualNameMarkersReachAllBackendsAndRecomputeAfterEdits() throws {
        let items = try records([["Gray","Chen"],["Gray","Chen"],["Gray","Park"]])
        let style = try helper.style(ruleName:"complete-each")
        var session = try CSLCitationSession(style:style,items:items,linkCitations:false)
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"r0"),.init(id:"r1")]))
        #expect(session.result.bibliography.map { $0.body.plainText() } == ["Gray and Chen","— and —"])
        let update = try session.update(id:"one",citation:.init(items:[.init(id:"r0"),.init(id:"r2"),.init(id:"r1")]))
        #expect(update.result.bibliography.map { $0.body.plainText() } == ["Gray and Chen","Gray and Park","Gray and Chen"])
        #expect(update.bibliographyChanged)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:Array(items.prefix(2)))]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[r0,r1].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("— and —"))
            #expect(rendered.components(separatedBy:"Gray and Chen").count == 4)
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        let bodies = entries.map { entry in
            ((entry["paragraphs"] as? [[String:Any]]) ?? []).map { paragraph in
                ((paragraph["runs"] as? [[String:Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }.joined(separator:" ")
        }
        #expect(bodies == ["Gray and Chen","— and —"])
    }
}
