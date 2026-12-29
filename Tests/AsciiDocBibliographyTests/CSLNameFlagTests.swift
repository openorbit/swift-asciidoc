// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL name flag representations")
struct CSLNameFlagTests {
    let helper = CSLRepeatedAuthorTests()
    let rule = #"<names variable="author"><name/></names>"#
    let trueFlags: [CSLValue] = [.bool(true),.number(1),.string("1"),.string("true"),.string("TRUE")]

    func person(_ flag: CSLValue? = nil, suffix: String? = "Jr.") -> [String:CSLValue] {
        var fields: [String:CSLValue] = ["given":.string("John"),"family":.string("Doe")]
        fields["suffix"] = suffix.map(CSLValue.string)
        fields["comma-suffix"] = flag
        return fields
    }
    func item(_ id: String, _ person: [String:CSLValue]) throws -> CSLItem {
        try helper.item(id,["author":.array([.object(person)])])
    }

    @Test func supportedTrueFlagsRenderTheSameCommaWithoutChangingSource() throws {
        for flag in trueFlags {
            let source = try item("a",person(flag)), original = source.fields
            let result = try helper.format([source],style:helper.style(rule))
            #expect(result.citations[0].plainText() == "John Doe, Jr.")
            #expect(result.bibliography[0].body.plainText() == "John Doe, Jr.")
            #expect(source.fields == original)
            #expect(try JSONDecoder().decode([CSLItem].self,from:JSONEncoder().encode([source])) == [source])
        }
    }

    @Test func missingFalseAndUnsupportedFlagsDoNotAcquireAComma() throws {
        let flags: [CSLValue?] = [nil,.null,.bool(false),.number(0),.number(2),.string("0"),.string("false"),.string("FALSE"),.string(""),.string("yes"),.array([]),.object([:])]
        for flag in flags {
            let result = try helper.format([item("a",person(flag))],style:helper.style(rule))
            #expect(result.citations[0].plainText() == "John Doe Jr.")
        }
    }

    @Test func explicitFlagsRemainAuthoritativeDuringLegacySuffixRescue() throws {
        for flag in trueFlags + [.bool(false),.number(0),.string("false"),.string("0")] {
            var name = person(flag,suffix:nil); name["given"] = .string("John,! Jr.")
            let expected = trueFlags.contains(flag) ? "John Doe, Jr." : "John Doe Jr."
            #expect(try helper.format([item("a",name)],style:helper.style(rule)).citations[0].plainText() == expected)
            #expect(CSLNameParts.parsed(name)["comma-suffix"] == flag)
        }
    }

    @Test(arguments:["complete-all","complete-each","partial-each","partial-first"])
    func repeatedAuthorIdentityUsesFlagMeaningInsteadOfItsJSONType(_ mode: String) throws {
        let items = try trueFlags.enumerated().map { try item(String($0.offset),person($0.element)) }
        let original = items
        let result = try helper.format(items,style:helper.style(rule,ruleName:mode))
        #expect(result.bibliography.map { $0.body.plainText() } == ["John Doe, Jr."] + Array(repeating:"—",count:items.count-1))
        #expect(result.bibliography.allSatisfy { $0.citation.plainText() == "John Doe, Jr." })
        #expect(items == original)

        let noSuffix = try [item("a",person(.string("true"),suffix:nil)),item("b",person(nil,suffix:nil))]
        #expect(try helper.format(noSuffix,style:helper.style(rule,ruleName:mode)).bibliography.map { $0.body.plainText() } == ["John Doe","—"])
        let institution = try [item("a",["family":.string("Group"),"comma-suffix":.bool(true)]),item("b",["literal":.string("Group")])]
        #expect(try helper.format(institution,style:helper.style(rule,ruleName:mode)).bibliography.map { $0.body.plainText() } == ["Group","—"])
        let changedPunctuation = try [item("a",person(.bool(true))),item("b",person(.bool(false)))]
        #expect(try helper.format(changedPunctuation,style:helper.style(rule,ruleName:mode)).bibliography.map { $0.body.plainText() } == ["John Doe, Jr.","John Doe Jr."])
    }

    @Test func sessionEditsAndEveryPublicationBackendUseTheSameFlagMeaning() throws {
        let items = try [item("a",person(.string("true"))),item("b",person(.number(1)))]
        let style = try helper.style(rule,marker:"REPEATED")
        var session = try CSLCitationSession(style:style,items:items,linkCitations:false)
        let first = try session.update(id:"first",citation:.init(items:[.init(id:"a"),.init(id:"b")]))
        #expect(first.result.bibliography.map { $0.body.plainText() } == ["John Doe, Jr.","REPEATED"])
        let removed = try session.update(id:"first",citation:.init(items:[.init(id:"b")]))
        #expect(removed.result.bibliography.map { $0.body.plainText() } == ["John Doe, Jr."])
        let document = try CSLBlockLayoutTests().document(items,style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("John Doe, Jr.") && output.contains("REPEATED"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("John Doe, Jr.") && layout.contains("REPEATED"))
    }
}
