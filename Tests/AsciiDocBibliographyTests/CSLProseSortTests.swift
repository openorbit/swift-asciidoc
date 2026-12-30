// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL prose comparison keys")
struct CSLProseSortTests {
    let helper = CSLYearSuffixTests()
    func style(_ body: String = #"<text variable="title"/>"#, direct: String? = nil, descending: Bool = false, secondary: Bool = false, macros: String = "") throws -> CSLStyle {
        let key = direct.map { "variable=\"\($0)\"" } ?? #"macro="prose""#
        let sort = "<sort><key \(key) sort=\"\(descending ? "descending" : "ascending")\"/>\(secondary ? "<key variable=\"edition\"/>" : "")</sort>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(macros)<macro name=\"prose\">\(body)</macro><citation>\(sort)<layout delimiter=\"; \"><text macro=\"prose\"/></layout></citation><bibliography>\(sort)<layout><text macro=\"prose\"/></layout></bibliography></style>")
    }
    func result(_ records: [CSLItem], style: CSLStyle) throws -> CSLResult { try helper.format(records,style:style) }
    @Test(arguments:[false,true])
    func rawAndMacroTitlesIgnoreProsePunctuationWithoutChangingDisplay(_ direct: Bool) throws {
        let records = try [helper.item("c",title:"Simple 'title' here C"),helper.item("a",title:"Simple title, here A"),helper.item("b",title:"Simple title here B",extra:["type":.string("article-journal")])], original = records
        let body = #"<choose><if type="article-journal"><text variable="title" quotes="true"/></if><else><text variable="title"/></else></choose>"#
        for descending in [false,true] {
            let output = try result(records,style:style(body,direct:direct ? "title" : nil,descending:descending))
            #expect(output.bibliography.map(\.id) == (descending ? ["c","b","a"] : ["a","b","c"]))
            #expect(output.citations[0].plainText() == (descending ? "Simple “title” here C; “Simple title here B”; Simple title, here A" : "Simple title, here A; “Simple title here B”; Simple “title” here C"))
        }
        #expect(records == original)
    }
    @Test func punctuationTiesUseSecondaryKeysAndStableOrder() throws {
        let records = try [helper.item("a",title:"O'Vale",extra:["edition":.number(3)]),helper.item("b",title:"O’Vale",extra:["edition":.number(1)]),helper.item("c",title:"O-Vale",extra:["edition":.number(2)])]
        #expect(try result(records,style:style()).bibliography.map(\.id) == ["a","b","c"])
        #expect(try result(records,style:style(secondary:true)).bibliography.map(\.id) == ["b","c","a"])
        #expect(try result(records,style:style(direct:"title",secondary:true)).bibliography.map(\.id) == ["b","c","a"])
    }
    @Test func generatedQuoteTermsDoNotSortLiteralFallbacksBeforeProse() throws {
        let records = try [helper.item("a",title:"Alpha",extra:["volume":.number(1)]),helper.item("b",title:"Beta")]
        let body = #"<choose><if variable="volume"><text value="Zulu" quotes="true"/></if><else><text variable="title"/></else></choose>"#
        #expect(try result(records,style:style(body)).bibliography.map(\.id) == ["b","a"])
        #expect(try result(records,style:style(body)).bibliography[1].body.plainText() == "“Zulu”")
    }
    @Test func punctuationOnlyAndRichEmptyKeysSortLastInBothDirections() throws {
        let records = try [helper.item("empty",title:"<i></i>"),helper.item("punct",title:"‘’—[]"),helper.item("b",title:"Beta"),helper.item("a",title:"Alpha")]
        for direct in [false,true] { for descending in [false,true] {
            #expect(try result(records,style:style(direct:direct ? "title" : nil,descending:descending)).bibliography.map(\.id) == (descending ? ["b","a","empty","punct"] : ["a","b","empty","punct"]))
        } }
    }
    @Test func macroComponentsRetainNumericAndDateComparisonKeys() throws {
        let records = try [helper.item("a",title:"'Same'",year:2001,extra:["edition":.number(-2)]),helper.item("b",title:"Same",year:2000,extra:["edition":.number(10)]),helper.item("c",title:"Same",year:2000,extra:["edition":.number(2)])]
        let body = #"<group delimiter=" | "><text variable="title"/><date variable="issued"><date-part name="year"/></date><number variable="edition"/></group>"#
        #expect(try result(records,style:style(body)).bibliography.map(\.id) == ["c","b","a"])
    }
    @Test func identifiersAndNumberMacrosKeepTheirExistingPunctuation() throws {
        let records = try [helper.item("a",extra:["edition":.number(-2),"DOI":.string("10/a-b")]),helper.item("b",extra:["edition":.number(2),"DOI":.string("10/ab")])]
        #expect(try result(records,style:style(#"<number variable="edition"/>"#)).bibliography.map(\.id) == ["a","b"])
        #expect(try result(records,style:style(#"<text variable="DOI"/>"#,direct:"DOI")).bibliography.map(\.id) == ["a","b"])
    }
    @Test func richShortTitlesAndNestedMacrosUseTheSameComparison() throws {
        let records = try [helper.item("b",title:"Alpha",extra:["shortTitle":.string("<i>‘Beta’</i>")]),helper.item("a",title:"Zulu",extra:["shortTitle":.string("&quot;Alpha&quot;")])]
        var macros = #"<macro name="m0"><text variable="title" form="short" quotes="true"/></macro>"#
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let output = try result(records,style:style(#"<text macro="m12"/>"#,macros:macros))
        #expect(output.bibliography.map(\.id) == ["a","b"])
        #expect(output.bibliography[0].body.plainText() == "“‘Alpha’”")
    }
    @Test func sortedBibliographyIsSharedAcrossAllBackends() throws {
        let records = try [helper.item("b",title:"‘Beta’"),helper.item("a",title:"Alpha")]
        let style = try self.style()
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[b,a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let first = try #require(output.range(of:"id=\"csl--61\""))
            let second = try #require(output.range(of:"id=\"csl--62\""))
            #expect(first.lowerBound < second.lowerBound)
            #expect(output.contains("“Beta”"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Alpha"))
    }
}
