// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL approximate-date conditions")
struct CSLUncertainDateTests {
    func date(_ circa: CSLValue? = nil) -> CSLValue {
        var fields: [String:CSLValue] = ["date-parts":.array([.array([.number(2020)])])]
        fields["circa"] = circa
        return .object(fields)
    }
    func item(_ fields: [String:CSLValue]) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book")].merging(fields,uniquingKeysWith: { _,new in new }))
    }
    func result(_ rule: String, fields: [String:CSLValue]) throws -> CSLResult {
        try CSLNameCountTests().style(rule).format(items:[item(fields)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[CSLValue.bool(true),.number(1),.string("1"),.string("true"),.string("TRUE")])
    func supportedFlagRepresentationsSelectApproximateBranch(_ flag: CSLValue) throws {
        let rule = #"<choose><if is-uncertain-date="issued"><text term="circa" suffix=" "/></if></choose><date variable="issued"><date-part name="year"/></date>"#
        let value = try result(rule,fields:["issued":date(flag)])
        #expect(value.citations[0].plainText() == "circa 2020")
        #expect(value.bibliography[0].body.plainText() == "circa 2020")
    }
    @Test func missingEmptyAndFalseDatesDoNotBecomeApproximate() throws {
        let rule = #"<choose><if is-uncertain-date="issued"><text value="uncertain"/></if><else><text value="certain"/></else></choose>"#
        let dates: [CSLValue?] = [nil,.null,.object([:]),.string("circa 2020"),.object(["literal":.string("ca. 2020")]),date(),date(.bool(false)),date(.number(0)),date(.string("0")),date(.string("false")),date(.string("")),date(.array([])),date(.object([:]))]
        for date in dates {
            var fields: [String:CSLValue] = [:]; fields["issued"] = date
            #expect(try result(rule,fields:fields).citations[0].plainText() == "certain")
        }
    }
    @Test func listsAndOtherConditionsShareMatchSemantics() throws {
        for (match,expected) in [("all","no"),("any","yes"),("none","no")] {
            let rule = "<choose><if is-uncertain-date=\"issued original-date\" match=\"\(match)\"><text value=\"yes\"/></if><else><text value=\"no\"/></else></choose>"
            #expect(try result(rule,fields:["issued":date(.bool(true)),"original-date":date()]).citations[0].plainText() == expected)
        }
        let rule = #"<choose><if is-uncertain-date="issued" type="book" match="all"><text value="both"/></if><else-if is-uncertain-date="original-date"><text value="original"/></else-if><else><text value="none"/></else></choose>"#
        #expect(try result(rule,fields:["issued":date(.bool(true))]).citations[0].plainText() == "both")
        #expect(try result(rule,fields:["original-date":date(.bool(true))]).citations[0].plainText() == "original")
        let whitespace = "<choose><if is-uncertain-date=\"issued&#9;original-date\" match=\"any\"><text value=\"yes\"/></if></choose>"
        #expect(try result(whitespace,fields:["original-date":date(.bool(true))]).citations[0].plainText() == "yes")
    }
    @Test func uncertaintyIsOnlyAConditionAndDoesNotMutateSourceOrDates() throws {
        let source = try item(["issued":date(.bool(true))]), original = source.fields
        let rule = #"<date variable="issued"><date-part name="year"/></date>"#
        let value = try CSLNameCountTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(value.citations[0].plainText() == "2020")
        #expect(source.fields == original)
    }
    @Test(arguments:[""," ","title","issued title"])
    func invalidDateVariableListsFailEvenInUnusedBranches(_ variables: String) {
        #expect(throws:CSLError.self) {
            try CSLTests().style("<choose><if type=\"book\"><text value=\"ok\"/></if><else-if is-uncertain-date=\"\(variables)\"><text value=\"bad\"/></else-if></choose>")
        }
    }
    @Test func circaFormsAndLocaleOverridesUseNormalTermFallback() throws {
        let helper = CSLEnglishLabelTests()
        for (form,text) in [("long","circa"),("short","c."),("symbol","c."),("verb","circa"),("verb-short","circa")] {
            #expect(try helper.output("<text term=\"circa\" form=\"\(form)\"/>") == text)
        }
        let locale = #"<locale><terms><term name="circa" form="short">approx.</term></terms></locale>"#
        #expect(try helper.output(#"<text term="circa" form="short"/>"#,extra:locale) == "approx.")
        let empty = #"<locale><terms><term name="circa" form="short"/></terms></locale>"#
        #expect(try helper.output(#"<text term="circa" form="short" prefix="[" suffix="]"/>"#,extra:empty).isEmpty)
    }
    @Test func approximateDateTextReachesAllPublicationBackends() throws {
        let rule = #"<choose><if is-uncertain-date="issued"><text term="circa" suffix=" "/></if></choose><date variable="issued"><date-part name="year"/></date>"#
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item(["issued":date(.bool(true))])])]),contexts:[.init(style:CSLNameCountTests().style(rule))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"circa 2020").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("circa 2020"))
    }
}
