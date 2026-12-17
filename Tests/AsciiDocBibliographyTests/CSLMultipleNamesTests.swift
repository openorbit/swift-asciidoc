// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL multiple name variables")
struct CSLMultipleNamesTests {
    func people(_ names: [String]) -> CSLValue { CSLNameLabelTests().people(names) }
    func item(_ fields: [String:CSLValue]) throws -> CSLItem { try CSLNameLabelTests().item(fields) }
    func result(_ rule: String, fields: [String:CSLValue], attributes: String = "", extra: String = "") throws -> CSLResult {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(attributes)>\(extra)<citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>")
        return try style.format(items:[item(fields)],citations:[.init(items:[.init(id:"one")])],linkCitations:false)
    }
    @Test func variablesRenderInOrderWithSeparateNameAndListDelimiters() throws {
        let rule = #"<names variable="translator editor" delimiter="; "><name form="short" delimiter=" / "/><label prefix=" (" suffix=")"/></names>"#
        let r = try result(rule,fields:["editor":people(["Gray","Chen"]),"translator":people(["Park"])])
        #expect(r.citations[0].plainText() == "Park (translator); Gray / Chen (editors)")
        #expect(r.bibliography[0].body == r.citations[0])
    }
    @Test func emptyRolesDoNotLeaveDelimitersOrInvokePrematureSubstitution() throws {
        let rule = #"<group prefix="[" suffix="]"><names variable="author editor translator" delimiter="; "><name/><substitute><text variable="title"/></substitute></names></group>"#
        #expect(try result(rule,fields:["author":.array([]),"translator":people(["Park"])]).citations[0].plainText() == "[Park]")
        #expect(try result(rule,fields:[:]).citations[0].plainText() == "[A work]")
        let empty = #"<group prefix="[" suffix="]"><text value="by "/><names variable="author editor" delimiter="; "><name/></names></group>"#
        #expect(try result(empty,fields:[:]).citations[0].isEmpty)
    }
    @Test func listDelimiterInheritanceRespectsContainersAndLocalOverrides() throws {
        let fields = ["author":people(["Gray","Chen"]),"editor":people(["Park"])]
        let rule = #"<names variable="author editor"><name/></names>"#
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" names-delimiter=\" ROOT \" name-delimiter=\" / \"><citation names-delimiter=\" CITE \"><layout>\(rule)</layout></citation><bibliography names-delimiter=\" BIB \"><layout>\(rule)</layout></bibliography></style>")
        let r = try style.format(items:[item(fields)],citations:[.init(items:[.init(id:"one")])])
        #expect(r.citations[0].plainText() == "Gray / Chen CITE Park")
        #expect(r.bibliography[0].body.plainText() == "Gray / Chen BIB Park")
        #expect(try result(rule,fields:fields,attributes:#"names-delimiter=" ROOT " name-delimiter=" / ""#).citations[0].plainText() == "Gray / Chen ROOT Park")
        #expect(try result(rule.replacingOccurrences(of:"author editor\"",with:"author editor\" delimiter=\" LOCAL \""),fields:fields,attributes:#"names-delimiter=" ROOT ""#).citations[0].plainText() == "Gray, Chen LOCAL Park")
    }
    @Test func shorthandSubstitutesInheritRulesAndTheirOwnListsKeepRoleLabels() throws {
        let rule = #"<names variable="author" delimiter="; "><name form="short" delimiter=" / "/><label form="short" prefix=" (" suffix=")"/><substitute><names variable="editor translator"/></substitute></names>"#
        #expect(try result(rule,fields:["editor":people(["Gray","Chen"]),"translator":people(["Park"])]).citations[0].plainText() == "Gray / Chen (eds.); Park (trans.)")
        #expect(try result(rule,fields:["author":people(["Author"]),"editor":people(["Gray"])]).citations[0].plainText() == "Author")
    }
    @Test func abbreviationAndFirstNameInversionRestartForEachRole() throws {
        func full(_ names: [String]) -> CSLValue { .array(names.map { .object(["family":.string($0),"given":.string("Ada")]) }) }
        let rule = #"<names variable="editor translator" delimiter="; "><name name-as-sort-order="first" et-al-min="3" et-al-use-first="1"/><label prefix=" (" suffix=")"/></names>"#
        #expect(try result(rule,fields:["editor":full(["Gray","Chen","Park"]),"translator":full(["Lind","Smith"])]).citations[0].plainText() == "Gray, Ada et al. (editors); Lind, Ada, Ada Smith (translators)")
    }
    @Test(arguments:["editor translator","translator editor"])
    func identicalEditorTranslatorListsCollapseBeforeAbbreviation(_ variables: String) throws {
        let fields = ["editor":people(["Gray","Chen","Park"]),"translator":people(["Gray","Chen","Park"])]
        let rule = "<names variable=\"\(variables)\" delimiter=\"; \"><name et-al-min=\"3\" et-al-use-first=\"1\"/><label form=\"short\" prefix=\" (\" suffix=\")\"/></names>"
        #expect(try result(rule,fields:fields).citations[0].plainText() == "Gray et al. (eds. & trans.)")
        let override = #"<locale><terms><term name="editortranslator" form="short"><single>combined</single><multiple>combined roles</multiple></term></terms></locale>"#
        #expect(try result(rule,fields:fields,extra:override).citations[0].plainText() == "Gray et al. (combined roles)")
        let noLabel = "<names variable=\"\(variables)\" delimiter=\"; \"><name/></names>"
        #expect(try result(noLabel,fields:fields).citations[0].plainText() == "Gray, Chen, Park")
    }
    @Test func unequalFullListsAndOtherRoleCombinationsDoNotCollapse() throws {
        let rule = #"<names variable="editor translator" delimiter="; "><name et-al-min="3" et-al-use-first="1"/><label prefix=" (" suffix=")"/></names>"#
        #expect(try result(rule,fields:["editor":people(["Gray","Chen","Park"]),"translator":people(["Gray","Chen","Lind"])]).citations[0].plainText() == "Gray et al. (editors); Gray et al. (translators)")
        let identical = ["author":people(["Gray"]),"editor":people(["Gray"]),"translator":people(["Gray"])]
        let three = #"<names variable="author editor translator" delimiter="; "><name/></names>"#
        #expect(try result(three,fields:identical).citations[0].plainText() == "Gray; Gray; Gray")
        #expect(try result(three.replacingOccurrences(of:"author editor translator",with:"author editor"),fields:identical).citations[0].plainText() == "Gray; Gray")
    }
    @Test func emptyCombinedTermSuppressesOnlyTheLabelAndPreservesSource() throws {
        let fields = ["editor":people(["Gray"]),"translator":people(["Gray"])]
        let source = try item(fields), original = source.fields
        let rule = #"<names variable="editor translator" delimiter="; "><name/><label prefix=" (" suffix=")"/></names>"#
        let style = try CSLNameCountTests().style(rule,macros:#"<locale><terms><term name="editortranslator"/></terms></locale>"#)
        let rendered = try style.format(items:[source],citations:[.init(items:[.init(id:"one")])])
        #expect(rendered.citations[0].plainText() == "Gray")
        #expect(source.fields == original)
    }
    @Test func countsSumAbbreviatedListsAndCountCombinedRolesOnce() throws {
        let fields = ["author":people(["A","B","C","D"]),"editor":people(["E","F"]),"translator":people(["E","F"])]
        let rule = #"<names variable="author editor" delimiter="; "><name form="count" et-al-min="4" et-al-use-first="3"/></names>"#
        #expect(try result(rule,fields:fields).citations[0].plainText() == "5")
        #expect(try result(rule.replacingOccurrences(of:"author editor",with:"editor translator"),fields:fields).citations[0].plainText() == "2")
        #expect(try result(rule.replacingOccurrences(of:"author editor",with:"author editor translator"),fields:fields).citations[0].plainText() == "7")
    }
    @Test func structuredSortsUseAllRolesWithoutRoleLabelsAndCountsSortNumerically() throws {
        let items = try [CSLEmptySortKeyTests().item("late",["editor":people(["Same"]),"translator":people(["Zulu"]) ]),CSLEmptySortKeyTests().item("early",["editor":people(["Same"]),"translator":people(["Alpha"]) ])]
        let macro = #"<names variable="editor translator" delimiter="; "><name/><label prefix=" (" suffix=")"/></names>"#
        try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("editor",macro:macro),expected:["early","late"])
        let counted = try [CSLEmptySortKeyTests().item("ten",["author":people((1...8).map { "A\($0)" }),"editor":people(["B","C"]) ]),CSLEmptySortKeyTests().item("three",["author":people(["A"]),"editor":people(["B","C"]) ])]
        let count = #"<names variable="author editor"><name form="count"/></names>"#
        try CSLEmptySortKeyTests().check(counted,style:CSLEmptySortKeyTests().style("author",macro:count),expected:["three","ten"])
    }
    @Test func caseProtectionAndFormattingSurviveListJoining() throws {
        let rule = #"<names variable="author editor" delimiter="; " text-case="uppercase" prefix="[" suffix="]"><name><name-part name="family" font-weight="bold"/></name></names>"#
        let r = try result(rule,fields:["author":people(["Gray"]),"editor":people(["<span class='nocase'>eBay</span>"])])
        #expect(r.citations[0].plainText() == "[GRAY; eBay]")
        #expect(HtmlInlineRenderer().render(r.citations[0],context:.init()) == "[<strong>GRAY</strong>; <strong>eBay</strong>]")
    }
    @Test(arguments:[""," ","editor editor","editor\ttranslator editor"])
    func invalidVariableListsFailWhenUnused(_ variables: String) {
        #expect(throws:CSLError.self) { try CSLTests().style("<choose><if type=\"book\"><text value=\"ok\"/></if><else><names variable=\"\(variables)\"/></else></choose>") }
    }
    @Test func multipleRoleOutputReachesAllBackends() throws {
        let record = try item(["editor":people(["Gray"]),"translator":people(["Park"])])
        let rule = #"<names variable="editor translator" delimiter="; "><name/><label prefix=" (" suffix=")"/></names>"#
        let style = try CSLNameCountTests().style(rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[record])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Gray (editor); Park (translator)").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray (editor); Park (translator)"))
    }
}
