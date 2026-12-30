// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import AsciiDocBibliography

@Suite("Explicit legacy note metadata imports")
struct CSLNoteFieldTests {
    func item(_ note: String, extra: [String:CSLValue] = [:]) throws -> CSLItem {
        try .init(fields:["id":.string("a"),"type":.string("book"),"note":.string(note)].merging(extra,uniquingKeysWith:{ _,new in new }))
    }
    @Test func namesAccumulateAndLiteralNamesRemainStructured() throws {
        let source = try item("A prose note\nreviewed-author: Hall || W.C.\nreviewed-author: Institute\ngenre: Review"), original = source.fields
        let projected = try CSLNoteFields.project(source)
        #expect(projected["reviewed-author"] == .array([.object(["family":.string("Hall"),"given":.string("W.C.")]),.object(["literal":.string("Institute")])]))
        #expect(projected["genre"] == .string("Review"))
        #expect(projected["note"] == .string("A prose note"))
        #expect(source.fields == original)
    }
    @Test func populatedFieldsWinExceptDatesAndTypesAndUnrecognizedLinesRemain() throws {
        let note = "title: replacement\nevent-date: 2004-10-01/2004-10-14\ntype: article\nMixedKey: retained\ngenre: after prose"
        let source = try item(note,extra:["title":.string("Original"),"event-date":.object(["literal":.string("old")])])
        let value = try CSLNoteFields.project(source)
        #expect(value["title"] == .string("Original"))
        #expect(value.type == "article")
        #expect(value["event-date"] == .object(["raw":.string("2004-10-01/2004-10-14")]))
        #expect(value["note"] == .string("title: replacement\n\n\nMixedKey: retained\ngenre: after prose"))
        #expect(value["genre"] == nil)
        let protected = try CSLNoteFields.project(item("id: changed\nnote: hidden\nauthor: A || B || C"))
        #expect(protected.id == "a")
        #expect(protected["note"] == .string("id: changed\nnote: hidden\nauthor: A || B || C"))
    }
    @Test func emptyFieldsAreFilledAndExistingNameListsStayAuthoritative() throws {
        let source = try item("title: New\nvolume: 2\nauthor: Other",extra:["title":.string(""),"volume":.number(0),"author":.array([])])
        let value = try CSLNoteFields.project(source)
        #expect(value["title"] == .string("New"))
        #expect(value["volume"] == .string("2"))
        #expect(value["author"] == .array([]))
        #expect(value["note"] == .string("author: Other"))
    }
    @Test func projectionIsOptInAndFlowsThroughDatesNamesAndSessions() throws {
        let rule = #"<names variable="reviewed-author"><name initialize-with=". "/></names><date variable="event-date" prefix=" / "><date-part name="year"/></date>"#
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>"
        let source = try item("reviewed-author: Hall || W.C.\nevent-date: 2004-10-01"), original = source.fields
        let plain = try CSLStyle(xml:xml), imported = try CSLStyle(xml:xml,inputOptions:.noteFieldDirectives)
        #expect(try plain.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText().isEmpty)
        var session = try CSLCitationSession(style:imported,items:[source],linkCitations:false)
        let result = try session.update(id:"one",citation:.init(items:[.init(id:"a")])).result
        #expect(result.citations[0].plainText() == "W. C. Hall / 2004")
        #expect(result.bibliography[0].body.plainText() == "W. C. Hall / 2004")
        #expect(source.fields == original)
    }
}
