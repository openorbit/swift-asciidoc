// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL corporate repeat-name identity")
struct CSLCorporateRepeatIdentityTests {
    let helper = CSLRepeatedAuthorTests()
    let modes = ["complete-all","complete-each","partial-each","partial-first"]
    func family(_ text: String, extra: [String:CSLValue] = [:]) -> [String:CSLValue] {
        ["family":.string(text)].merging(extra) { _,new in new }
    }
    func literal(_ text: String) -> [String:CSLValue] { ["literal":.string(text)] }
    func item(_ id: String, _ names: [[String:CSLValue]], role: String = "author") throws -> CSLItem {
        try helper.item(id,[role:.array(names.map(CSLValue.object))])
    }
    @Test(arguments:["complete-all","complete-each","partial-each","partial-first"])
    func alternatingCorporateEncodingsShareIdentityAcrossRuns(_ mode: String) throws {
        let items = try [item("a",[family("Research Group")]),item("b",[literal("Research Group")]),item("c",[family("Research Group",extra:["given":.string(""),"suffix":.string(""),"parse-names":.bool(false)])])]
        let original = items
        let result = try helper.format(items,style:helper.style(ruleName:mode))
        #expect(result.bibliography.map { $0.body.plainText() } == ["Research Group","—","—"])
        #expect(result.citations[0].plainText() == "Research Group | Research Group | Research Group")
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Research Group","Research Group","Research Group"])
        #expect(items == original)
    }
    @Test func individualRulesKeepTheOriginalListAndPartialMatchingBoundaries() throws {
        let items = try [item("a",[family("Research Group"),family("Gray")]),item("b",[literal("Research Group"),family("Chen")]),item("c",[family("Research Group"),family("Chen")])]
        let rule = #"<names variable="author"><name and="text"/></names>"#
        let expectations = ["complete-all":["Research Group and Gray","Research Group and Chen","—"],"complete-each":["Research Group and Gray","Research Group and Chen","— and —"],"partial-each":["Research Group and Gray","— and Chen","— and —"],"partial-first":["Research Group and Gray","— and Chen","— and Chen"]]
        for mode in modes {
            #expect(try helper.format(items,style:helper.style(rule,ruleName:mode)).bibliography.map { $0.body.plainText() } == expectations[mode])
        }
    }
    @Test func personalPartsAndTextFallbacksRemainDistinct() throws {
        let pairs = [
            (family("Gray",extra:["given":.string("Ada")]),literal("Ada Gray")),
            (family("Group",extra:["non-dropping-particle":.string("the")]),literal("the Group")),
            (family("Gray",extra:["suffix":.string("Jr.")]),literal("Gray Jr.")),
            (["given":CSLValue.string("Mononym")],literal("Mononym"))
        ]
        for (personal,corporate) in pairs {
            let items = try [item("a",[personal]),item("b",[corporate])]
            for mode in modes {
                let output = try helper.format(items,style:helper.style(ruleName:mode))
                #expect(!output.bibliography[1].body.plainText().contains("—"))
            }
        }
        let fallback = #"<names variable="author"><substitute><text variable="publisher"/></substitute></names>"#
        let items = try [item("a",[literal("Research Group")]),helper.item("b",["publisher":.string("Research Group")])]
        #expect(try helper.format(items,style:helper.style(fallback)).bibliography.map { $0.body.plainText() } == ["Research Group","Research Group"])
    }
    @Test func richCorporateTextAndMarkerAffixesRetainTheirFormatting() throws {
        let text = "Research <i>Group</i>"
        let items = try [item("a",[family(text)]),item("b",[literal(text)])]
        let rule = #"<names variable="author" prefix="[" suffix="]" font-weight="bold"><name/></names>"#
        let result = try helper.format(items,style:helper.style(rule))
        #expect(HtmlInlineRenderer().render(result.bibliography[0].body,context:.init()) == "[<strong>Research <em>Group</em></strong>]")
        #expect(HtmlInlineRenderer().render(result.bibliography[1].body,context:.init()) == "[<strong>—</strong>]")
        #expect(try helper.format(items,style:helper.style(rule,marker:"")).bibliography[1].body.plainText() == "[]")
    }
    @Test func fallbackRolesAndSessionEditsRecomputeTheAdjacentMarkers() throws {
        let rule = #"<names variable="author"><name/><substitute><names variable="editor"/></substitute></names>"#
        let items = try [item("a",[family("Research Group")]),item("b",[literal("Research Group")],role:"editor"),item("c",[family("Other Group")])]
        let style = try helper.style(rule)
        var session = try CSLCitationSession(style:style,items:items,linkCitations:false)
        _ = try session.update(id:"first",citation:.init(items:[.init(id:"a"),.init(id:"b")]))
        let added = try session.update(id:"second",citation:.init(items:[.init(id:"c")]),before:[.init(id:"first")])
        #expect(added.result.bibliography.map { $0.body.plainText() } == ["Research Group","—","Other Group"])
        let reordered = try session.update(id:"first",citation:.init(items:[.init(id:"a"),.init(id:"c"),.init(id:"b")]))
        #expect(reordered.result.bibliography.map { $0.body.plainText() } == ["Research Group","Other Group","Research Group"])
    }
    @Test func corporateRepeatMarkersReachAllPublicationBackends() throws {
        let items = try [item("a",[family("Research Group")]),item("b",[literal("Research Group")])]
        let style = try helper.style(marker:"REPEATED")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"REPEATED").count == 2)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("REPEATED"))
    }
}
