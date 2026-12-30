// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL dates containing only uncertainty metadata")
struct CSLMetadataOnlyDateTests {
    let helper = CSLSeasonTests()
    let flags: [CSLValue] = [.bool(true),.number(1),.string("TRUE"),.bool(false),.number(0),.string("false"),.null,.array([])]

    @Test func metadataOnlyDatesSuppressDateAndGroupAffixesForEveryDateVariable() throws {
        for variable in CSLDateContent.variables.sorted() {
            for flag in flags {
                for representation: [String:CSLValue] in [[:],["raw":.string("")],["literal":.string("")],["raw":.string(""),"literal":.string("")]] {
                    var date = representation; date["circa"] = flag
                    let source = try CSLRawLiteralDateTests().item(date,variable:variable), original = source.fields
                    for format in [#"form="text""#,#"form="numeric""#] {
                        let rule = "<text value=\"Keep\"/><group prefix=\"(\" suffix=\")\"><text value=\"unwanted\"/><date variable=\"\(variable)\" \(format) prefix=\"date:\" suffix=\"!\"/></group>"
                        let output = try CSLNameCountTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
                        #expect(output.citations[0].plainText() == "Keep")
                        #expect(output.bibliography[0].body.plainText() == "Keep")
                    }
                    #expect(source.fields == original)
                }
            }
        }
    }

    @Test func sourcePresenceAndUncertaintyConditionsRetainTheirFlagSemantics() throws {
        let rule = #"<choose><if variable="issued"><text value="present "/></if></choose><choose><if is-uncertain-date="issued"><text value="uncertain"/></if><else><text value="certain"/></else></choose><date variable="issued"><date-part name="year"/></date>"#
        let style = try CSLNameCountTests().style(rule)
        for flag in flags {
            let date: CSLValue = .object(["circa":flag])
            let source = try helper.item("a",date)
            let output = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            let expected = CSLInputFlag.isTrue(flag) ? "present uncertain" : "present certain"
            #expect(output.citations[0].plainText() == expected)
            #expect(source["issued"] == date)
        }
        #expect(try helper.result(.object(["circa":.bool(true),"raw":.string("2024")])).citations[0].plainText() == "[2024]")
        #expect(try helper.result(.object(["circa":.bool(true),"raw":.string("late 2024")])).citations[0].plainText() == "[late 2024]")
        #expect(try helper.result(helper.date([[2000]],season:.number(2))).citations[0].plainText() == "[Summer 2000]")
    }

    @Test func metadataOnlyDatesHaveMissingDirectAndMacroKeysInBothDirections() throws {
        let items = try [helper.item("metadata",.object(["circa":.bool(true)])),helper.item("new",helper.date([[2001]])),helper.item("old",helper.date([[1999]]))]
        for descending in [false,true] {
            for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
                let expected = (descending ? ["new","old"] : ["old","new"])+["metadata"]
                try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending),expected:expected)
            }
        }
    }

    @Test func emptyDatesAllowSubstitutesWithoutMaskingMalformedDateRepresentations() throws {
        let source = try helper.item("a",.object(["circa":.bool(true)]))
        let rule = #"<names variable="author"><substitute><date variable="issued"><date-part name="year"/></date><text variable="title"/></substitute></names>"#
        #expect(try CSLNameCountTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "a")
        let invalid: [[String:CSLValue]] = [
            ["circa":.bool(true),"raw":.number(1)],
            ["circa":.bool(true),"literal":.bool(false)],
            ["circa":.bool(true),"date-parts":.null],
            ["circa":.bool(true),"date-parts":.array([.array([])])],
            ["circa":.bool(true),"date-parts":.array([.array([.string("bad")])])],
            ["circa":.bool(true),"season":.number(1)],
            ["circa":.bool(true),"custom":.string("unknown date representation")]
        ]
        for date in invalid {
            #expect(throws:CSLError.self) { try helper.result(.object(date)) }
        }
    }

    @Test func sessionsAndAllPublicationBackendsPreserveMetadataWithoutDateArtifacts() throws {
        let source = try helper.item("a",.object(["circa":.bool(true)])), original = source.fields
        let rule = #"<text value="Keep"/><group prefix="(" suffix=")"><text value="UNWANTED"/><date variable="issued" form="text"/></group>"#
        let style = try CSLNameCountTests().style(rule)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "Keep")
        #expect(added.result.bibliography[0].body.plainText() == "Keep")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Keep") && !output.contains("UNWANTED"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("Keep") && !layout.contains("UNWANTED"))
        #expect(source.fields == original)
    }
}
