// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL structured particle boundaries in sort keys")
struct CSLParticleSortBoundaryTests {
    let helper = CSLNameSortPunctuationTests()
    @Test(arguments:[false,true])
    func particlesKeepComparisonBoundariesUnderEveryDemotionMode(_ macro: Bool) throws {
        let records = try [helper.item("Day",family:"Day"),helper.item("d",family:"Wade",extra:["non-dropping-particle":.string("d’")]),helper.item("Alberts",family:"Alberts"),helper.item("al",family:"One",extra:["non-dropping-particle":.string("al-")])]
        for mode in ["never","sort-only","display-and-sort"] {
            let expected = mode == "never" ? ["al","Alberts","d","Day"] : ["Alberts","Day","al","d"]
            for descending in [false,true] {
                let ids = descending ? Array(expected.reversed()) : expected
                let style = try helper.style(macro:macro,descending:descending,root:"demote-non-dropping-particle=\"\(mode)\"")
                let result = try helper.format(records,style:style)
                #expect(result.bibliography.map(\.id) == ids)
                #expect(result.citations[0].plainText() == ids.joined(separator:", "))
            }
        }
    }
    @Test(arguments:[false,true])
    func combinedSecondaryParticlesRemainSeparateWords(_ macro: Bool) throws {
        let records = try [helper.item("da",family:"Vale",given:"John",extra:["dropping-particle":.string("da"),"non-dropping-particle":.string("van")]),helper.item("d",family:"Vale",given:"John",extra:["dropping-particle":.string("d’"),"non-dropping-particle":.string("van")])]
        let result = try helper.format(records,style:helper.style(macro:macro,root:#"demote-non-dropping-particle="sort-only""#))
        #expect(result.bibliography.map(\.id) == ["d","da"])
        let short = try helper.format(records,style:helper.style(macro:true,root:#"demote-non-dropping-particle="sort-only""#,name:#"form="short""#))
        #expect(short.bibliography.map(\.id) == ["da","d"])
    }
    @Test func rawFamilyParsingRemainsOptInAndExplicitFieldsKeepPriority() throws {
        for flag in [nil,Optional(CSLValue.bool(false)),Optional(CSLValue.bool(true))] {
            var extra: [String:CSLValue] = [:]
            extra["parse-names"] = flag
            let records = try [helper.item("d",family:"d'Wade",extra:extra),helper.item("de",family:"de' Fray",extra:extra)]
            let original = records
            let result = try helper.format(records,style:helper.style(root:#"demote-non-dropping-particle="never""#))
            #expect(result.bibliography.map(\.id) == (flag == .bool(true) ? ["d","de"] : ["de","d"]))
            #expect(records == original)
        }
        let extra: [String:CSLValue] = ["parse-names":.bool(true),"non-dropping-particle":.string("")]
        let explicit = try [helper.item("d",family:"d'Wade",extra:extra),helper.item("de",family:"de' Fray",extra:extra)]
        #expect(try helper.format(explicit,style:helper.style(root:#"demote-non-dropping-particle="never""#)).bibliography.map(\.id) == ["de","d"])
    }
    @Test func displayKeepsTightParticleJoinsAcrossEveryBackend() throws {
        let records = try [helper.item("Day",family:"Day",given:"John"),helper.item("d",family:"Wade",given:"John",extra:["non-dropping-particle":.string("d’")])]
        let style = try CSLNameCountTests().style(#"<names variable="author"/>"#,attributes:#"demote-non-dropping-particle="never""#,sort:#"<sort><key variable="author"/></sort>"#)
        let result = try helper.format(records,style:style)
        #expect(result.bibliography.map { $0.body.plainText() } == ["John d’Wade","John Day"])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"bibliography::[include=all]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let d = try #require(output.range(of:">John d’Wade<")), day = try #require(output.range(of:">John Day<"))
            #expect(d.lowerBound < day.lowerBound)
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("John d’Wade")); #expect(!json.contains("John d’ Wade"))
    }
}
