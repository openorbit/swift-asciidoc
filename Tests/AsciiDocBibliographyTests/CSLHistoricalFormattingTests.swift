// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography

@Suite("Historical CSL formatting compatibility")
struct CSLHistoricalFormattingTests {
    func style(_ rule: String, extra: String = "", historical: Bool = true, bibliography: String? = nil, citationOptions: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation \(citationOptions)><layout>\(rule)</layout></citation><bibliography><layout>\(bibliography ?? rule)</layout></bibliography></style>",inputOptions:historical ? .historicalFormatting : [])
    }
    func result(_ rule: String, fields: [String:CSLValue] = [:], historical: Bool = true, extra: String = "") throws -> CSLResult {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book")].merging(fields,uniquingKeysWith:{ _,new in new })), original = source.fields
        let result = try style(rule,extra:extra,historical:historical).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source.fields == original)
        return result
    }
    @Test func invalidCalendarValuesAreBlankButDateShapesStayStrict() throws {
        let rule = #"<text value="("/><date variable="issued"><date-part name="month"/></date><text value=")"/>"#
        for (month,expected) in [(-1,"()"),(13,"(Spring)"),(17,"(Spring)"),(20,"(Winter)"),(60,"()"),(24,"(Winter)")] {
            let fields: [String:CSLValue] = ["issued":.object(["date-parts":.array([.array([.number(1965),.number(Decimal(month)),.number(0)])])])]
            #expect(try result(rule,fields:fields).citations[0].plainText() == expected)
            if ![13,24].contains(month) { #expect(throws:CSLError.self) { try result(rule,fields:fields,historical:false) } }
        }
        #expect(throws:CSLError.self) { try result(rule,fields:["issued":.object(["date-parts":.array([.array([.number(1965),.string("bad")])])])]) }
        let day = #"<date variable="issued"><date-part name="year"/><date-part name="day" prefix="/"/></date>"#
        #expect(try result(day,fields:["issued":.object(["date-parts":.array([.array([.number(2000),.number(1),.number(0)])])])]).citations[0].plainText() == "2000")
    }
    @Test func compoundNumbersUseTheirOwnGrammarWithoutChangingNumericPredicates() throws {
        let rule = #"<number variable="edition" form="ordinal"/>"#
        #expect(try result(rule,fields:["edition":.string("7, p. 3-8")]).citations[0].plainText() == "7th, pp. 3–8")
        #expect(try result(rule,fields:["edition":.string("7, p. 3-8")],historical:false).citations[0].plainText() == "7, p. 3-8")
        #expect(CSLNumber("7, p. 3-8") == nil)
        #expect(try result(#"<text variable="issue"/>"#,fields:["issue":.string("3-4")]).citations[0].plainText() == "3–4")
        #expect(try result(#"<text variable="title"/>"#,fields:["title":.string("Model 3-4")]).citations[0].plainText() == "Model 3-4")
    }
    @Test func emptyCombinedRoleLabelsKeepBothNameLists() throws {
        let extra = #"<locale><terms><term name="editortranslator"/></terms></locale>"#
        let names: CSLValue = .array([.object(["given":.string("John"),"family":.string("Doe")])])
        let fields = ["editor":names,"translator":names]
        let rule = #"<names variable="editor translator" delimiter=", "><name/><label prefix=" (" suffix=")"/></names>"#
        #expect(try result(rule,fields:fields,extra:extra).citations[0].plainText() == "John Doe (editor), John Doe (translator)")
        #expect(try result(rule,fields:fields,historical:false,extra:extra).citations[0].plainText() == "John Doe")
    }
    @Test func whitespaceOnlyTermsAndGuillemetSpacingFollowExplicitCompatibility() throws {
        let extra = "<locale><terms><term name=\"and others\">\n   </term></terms></locale>"
        #expect(try result(#"<text term="and others"/>"#,extra:extra).citations[0].plainText().isEmpty)
        #expect(try result(#"<text term="and others"/>"#,historical:false,extra:extra).citations[0].plainText() == "\n   ")
        let title: [String:CSLValue] = ["title":.string("His « Anonymous » Life")]
        #expect(try result(#"<text variable="title"/>"#,fields:title).citations[0].plainText() == "His « Anonymous » Life")
        #expect(try result(#"<text variable="title"/>"#,fields:title,historical:false).citations[0].plainText() == "His « Anonymous » Life")
    }
    @Test func historicalModifierLettersAndBaselineMarkupHaveExplicitExportPolicies() throws {
        let letters = try result(#"<text variable="title"/>"#,fields:["title":.string("ˀˁۥۦ")]).citations[0]
        #expect(HtmlInlineRenderer().render(letters,context:.init()) == "<sup>ʔ</sup><sup>ʕ</sup><sup>و</sup><sup>ي</sup>")
        let rule = #"<group vertical-align="sup"><text value="A"/><text value="B" vertical-align="baseline"/><text value="C"/></group>"#
        let nodes = try result(rule).citations[0]
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == "<sup>A</sup>B<sup>C</sup>")
        #expect(HtmlInlineRenderer(historicalCSLAlignment:true).render(nodes,context:.init()) == #"<sup>A<span style="baseline">B</span>C</sup>"#)
        let current = try result(rule,historical:false).citations[0]
        #expect(HtmlInlineRenderer(historicalCSLAlignment:true).render(current,context:.init()) == "<sup>A</sup>B<sup>C</sup>")
    }
}
