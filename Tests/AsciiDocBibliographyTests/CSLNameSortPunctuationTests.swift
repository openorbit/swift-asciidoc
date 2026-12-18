// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL name sort punctuation")
struct CSLNameSortPunctuationTests {
    func item(_ id: String, family: String? = nil, given: String = "", literal: String? = nil, extra: [String:CSLValue] = [:]) throws -> CSLItem {
        var name = extra
        if let literal { name["literal"] = .string(literal) }
        if let family { name["family"] = .string(family); name["given"] = .string(given) }
        return try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(id),"author":.array([.object(name)])])
    }
    func style(macro: Bool = false, descending: Bool = false, root: String = "", name: String = "", secondary: String = #"<key variable="title" sort="descending"/>"#) throws -> CSLStyle {
        let key = macro ? #"macro="names""# : #"variable="author""#
        let sort = "<sort><key \(key) sort=\"\(descending ? "descending" : "ascending")\"/>\(secondary)</sort>"
        let macros = "<macro name=\"names\"><names variable=\"author\"><name \(name)/></names></macro>"
        return try CSLNameCountTests().style(#"<text variable="title"/>"#,attributes:root,macros:macros,sort:sort)
    }
    func format(_ records: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test(arguments:[false,true])
    func namesWithEditorialBracketsAndLeadingApostrophesSortByTheirText(_ macro: Bool) throws {
        let records = try [item("t",family:"’t Horne"),item("v",family:"Voss"),item("i",family:"in ’t Horne"),item("k",family:"Kline"),item("df",family:"de’ Fray"),item("dw",family:"d’Wade"),item("f",family:"[F]lint")]
        for descending in [false,true] {
            let expected = ["df","dw","f","i","k","t","v"]
            let ids = descending ? Array(expected.reversed()) : expected
            let result = try format(records,style:style(macro:macro,descending:descending))
            #expect(result.bibliography.map(\.id) == ids)
            #expect(result.citations[0].plainText() == ids.joined(separator:", "))
        }
    }
    @Test(arguments:[false,true])
    func interiorPunctuationTiesUseSecondaryKeysAndSpacesRemainDistinct(_ macro: Bool) throws {
        let records = try [item("0",family:"DeVries"),item("1",family:"De-Vries"),item("2",family:"De Vries"),item("3",family:"[De]Vries"),item("4",family:"De.Vries"),item("5",family:"De_Vries"),item("6",family:"De/Vries"),item("7",family:"De,Vries")]
        #expect(try format(records,style:style(macro:macro)).bibliography.map(\.id) == ["2","7","6","5","4","3","1","0"])
        let stable = try format(Array(records.prefix(2)),style:style(macro:macro,secondary:""))
        #expect(stable.bibliography.map(\.id) == ["0","1"])
    }
    @Test func particlesJoinBeforeNormalizationAndDemotionKeepsItsOwnScope() throws {
        let records = try [item("v",family:"Voss"),item("t",family:"Horne",extra:["non-dropping-particle":.string("’t")]),item("d",family:"Wade",extra:["non-dropping-particle":.string("d’")]),item("dc",family:"Day")]
        #expect(try format(records,style:style(root:#"demote-non-dropping-particle="never""#)).bibliography.map(\.id) == ["d","dc","t","v"])
        #expect(try format(records,style:style(root:#"demote-non-dropping-particle="sort-only""#)).bibliography.map(\.id) == ["dc","t","v","d"])
    }
    @Test func givenPartsSuffixesAndInitializedMacroKeysIgnorePunctuation() throws {
        let given = try [item("0",family:"Gray",given:"J-P"),item("1",family:"Gray",given:"J.P.")]
        #expect(try format(given,style:style()).bibliography.map(\.id) == ["1","0"])
        let suffixes = try [item("0",family:"Gray",extra:["suffix":.string("Jr.")]),item("1",family:"Gray",extra:["suffix":.string("Jr")])]
        #expect(try format(suffixes,style:style()).bibliography.map(\.id) == ["1","0"])
        #expect(try format(given,style:style(macro:true,name:#"initialize-with=".""#)).bibliography.map(\.id) == ["1","0"])
    }
    @Test func recognizedMarkupAndCorporateArticlesUseDerivedComparisonText() throws {
        let personal = try [item("g",family:"Gray"),item("b",family:"<i>Beta</i>")]
        #expect(try format(personal,style:style()).bibliography.map(\.id) == ["b","g"])
        let literal = try [item("z",literal:"The <i>Zebra</i> Group"),item("a",literal:"<b>Alpha</b> Group"),item("b",literal:"An Echo Group")]
        let original = literal
        #expect(try format(literal,style:style()).bibliography.map(\.id) == ["a","b","z"])
        #expect(literal == original)
        let entities = try [item("0",literal:"A&amp;amp;B"),item("1",literal:"AazB")]
        #expect(try format(entities,style:style()).bibliography.map(\.id) == ["0","1"])
    }
    @Test func sortingKeepsDisplayedNamesAndAllPublicationBackendsIntact() throws {
        let records = try [item("f",family:"[F]lint"),item("d",family:"Doe")]
        let sort = #"<sort><key variable="author"/></sort>"#
        let style = try CSLNameCountTests().style(#"<names variable="author"/>"#,sort:sort)
        let result = try format(records,style:style)
        #expect(result.bibliography.map { $0.body.plainText() } == ["Doe","[F]lint"])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"bibliography::[include=all]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let d = try #require(output.range(of:">Doe<")), f = try #require(output.range(of:">[F]lint<"))
            #expect(d.lowerBound < f.lowerBound)
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("[F]lint")); #expect(json.contains("Doe"))
    }
}
