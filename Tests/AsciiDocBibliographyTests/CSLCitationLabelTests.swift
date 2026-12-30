// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL generated and supplied citation labels")
struct CSLCitationLabelTests {
    let helper = CSLYearSuffixTests()
    let rule = #"<text variable="citation-label"/>"#
    func record(_ fields: [String:CSLValue]) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book")].merging(fields,uniquingKeysWith: { _,new in new }))
    }
    func people(_ families: [String]) -> CSLValue { .array(families.map { .object(["family":.string($0)]) }) }
    @Test(arguments:[(1,"Gray03"),(2,"GrPa03"),(3,"GrPL03"),(4,"GPLC03"),(5,"GPLC03")])
    func nameCountSelectsTheDefaultWidthPattern(_ example: (Int,String)) throws {
        let item = try helper.item("a",year:2003,extra:["author":people(Array(["Gray","Park","Lind","Chen","Smith"].prefix(example.0)))])
        let result = try helper.format([item],style:helper.style(rule,bibliography:rule))
        #expect(result.citations[0].plainText() == example.1)
        #expect(result.bibliography[0].body.plainText() == example.1)
    }
    @Test func explicitLabelsTakePriorityAndCanHaveComputedSuffixes() throws {
        let items = try [helper.item("b",year:1990,extra:["citation-label":.string("Manual2000")]),helper.item("a",year:2010,extra:["citation-label":.string("Manual2000")])]
        let original = items
        let style = try helper.style(rule,bibliography:rule,sort:#"<sort><key variable="id"/></sort>"#)
        let result = try helper.format(items,style:style)
        #expect(result.citations[0].plainText() == "Manual2000b; Manual2000a")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Manual2000a","Manual2000b"])
        #expect(items == original)
        let rich = try [helper.item("a",extra:["citation-label":.string("<i>Key</i>")]),helper.item("b",extra:["citation-label":.string("<i>Key</i>")])]
        let richResult = try helper.format(rich,style:helper.style(rule))
        #expect(HtmlInlineRenderer().render(richResult.citations[0],context:.init()) == "<em>Key</em>a; <em>Key</em>b")
        #expect(CSLCitationLabel.base(try record(["citation-label":.number(123)])) == "123")
        let empty = try helper.item("a",extra:["citation-label":.string("")])
        #expect(CSLCitationLabel.base(empty) == "Gray00")
        #expect(try helper.format(items,style:helper.style(rule,enabled:"false")).citations[0].plainText() == "Manual2000; Manual2000")
    }
    @Test func nameAndTitleFallbacksPreserveStructuredSource() throws {
        let source = try record(["author":.array([]),"editor":people(["Editor"]),"translator":people(["Translator"])])
        let original = source.fields
        #expect(CSLCitationLabel.base(source) == "Edit00")
        #expect(CSLCitationLabel.base(try record(["translator":people(["Translator"])])) == "Tran00")
        #expect(CSLCitationLabel.base(try record(["title":.string("the rise of science")] )) == "Rise00")
        #expect(CSLCitationLabel.base(try record(["title":.string("<i>Interesting</i> Book")] )) == "Inte00")
        #expect(CSLCitationLabel.base(try record([:])) == "00")
        #expect(source.fields == original)
    }
    @Test func particlesPunctuationMononymsAndUnicodeUseDerivedLabelText() throws {
        for (family,label) in [("von Gray","Gray00"),("de la Gray","Gray00"),("O’Vale","Oval00"),("Éclair","Écla00"),("灰色","灰色00")] {
            #expect(CSLCitationLabel.base(try record(["author":people([family])])) == label)
        }
        #expect(CSLCitationLabel.base(try record(["author":.array([.object(["given":.string("Aurora")])])])) == "Auro00")
        #expect(CSLCitationLabel.base(try record(["author":.array([.object(["literal":.string("The Academy of Science")])])])) == "Acad00")
        #expect(CSLCitationLabel.base(try record(["author":.array([.object(["family":.string("Gray"),"non-dropping-particle":.string("von")])])])) == "Gray00")
    }
    @Test func yearUsesFirstEndpointAndHandlesMissingShortAndNegativeYears() throws {
        for (year,label) in [(2003,"Gray03"),(79,"Gray79"),(-44,"Gray44"),(5,"Gray5"),(0,"Gray00")] {
            #expect(CSLCitationLabel.base(try helper.item("a",year:year)) == label)
        }
        #expect(CSLCitationLabel.base(try record(["author":people(["Gray"]),"issued":.object(["literal":.string("Spring")])])) == "Gray00")
        let range = CSLValue.object(["date-parts":.array([.array([.number(1998)]),.array([.number(2002)])])])
        #expect(CSLCitationLabel.base(try record(["author":people(["Gray"]),"issued":range])) == "Gray98")
    }
    @Test func eachLabelIncludesItsSuffixIndependentlyOfDatePlacement() throws {
        let items = try [helper.item("a"),helper.item("b")]
        let repeated = #"<group delimiter="/"><text variable="citation-label"/><text variable="citation-label"/></group>"#
        #expect(try helper.format(items,style:helper.style(repeated)).citations[0].plainText() == "Gray00a/Gray00a; Gray00b/Gray00b")
        let explicit = #"<group delimiter="/"><text variable="citation-label"/><text variable="year-suffix"/></group>"#
        #expect(try helper.format(items,style:helper.style(explicit)).citations[0].plainText() == "Gray00a/a; Gray00b/b")
    }
    @Test func directAndMacroSortsKeepSuffixOrderBeyondZ() throws {
        let items = try (0..<28).reversed().map { try helper.item(String(format:"%02d",$0)) }
        for key in [#"variable="citation-label""#,#"macro="label""#] {
            let style = try helper.style(rule,sort:#"<sort><key variable="id"/></sort>"#,citationSort:"<sort><key \(key)/></sort>",extra:"<macro name=\"label\">\(rule)</macro>")
            let result = try helper.format(items,style:style)
            let labels = (0..<28).map { "Gray00"+CSLYearSuffix.label($0) }
            #expect(result.citations[0].plainText() == labels.joined(separator:"; "))
        }
    }
    @Test func computedLabelsParticipateInConditionsAndIncludedUncitedAmbiguity() throws {
        let items = try [helper.item("a"),helper.item("b")]
        let rule = #"<choose><if variable="citation-label"><text variable="citation-label"/></if><else><text value="BAD"/></else></choose>"#
        let style = try helper.style(rule)
        #expect(try style.format(items:items,citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0].plainText() == "Gray00")
        #expect(try style.format(items:items,citations:[.init(items:[.init(id:"a")])],includeUncited:true,linkCitations:false).citations[0].plainText() == "Gray00a")
    }
    @Test func labelsAndStyleFormattingReachAllPublicationBackends() throws {
        let items = try [helper.item("a",year:2003),helper.item("b",year:2004)]
        let rule = #"<text variable="citation-label" font-style="italic"/>"#
        let style = try helper.style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Gray03").count >= 3)
            #expect(rendered.components(separatedBy:"Gray04").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray03"))
    }
}
