// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native XAD note policies")
struct NotePolicyTests {
    private func render(_ source: String, sink: String? = nil, placement: NativePDFNotePlacement = .footnotes,
                        columns: Int = 1, geometry: NativePDFPageGeometry? = nil) throws -> PageLayout {
        let noteSink = try sink.map { try NativePDFNoteSink(expression: $0) }
        let result = try NativePDFRenderer(options: .init(pageGeometry: geometry, columns: columns, notePlacement: placement, noteSink: noteSink)).render(
            AdocParser().parse(text: source, xadOptions: .init(enabled: true)),
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        return try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON)
    }

    @Test
    func notesAndObjectsShareOneSourceOrderedCounter() throws {
        let layout = try render("""
        = Shared
        :imagesdir: Images
        :counters: {items:{start:0,format:"Item {n}"}}
        :counter-map: {figure:"items",footnote:"items",listing:"items"}

        .Figure footnote:shared[A shared note.]
        image::badge.png[Badge,width=60]

        .Source
        ----
        code
        ----

        Reference footnote:[Another note.] and reuse footnote:shared[].
        """)
        #expect(layout.registeredObjects.filter { $0.object.counter == "items" }.map { $0.object.number } == [0, 2])
        #expect(layout.footnoteSources.map(\.number) == [1, 3])
        #expect(layout.footnoteSources.map(\.numberLabel) == ["Item 1", "Item 3"])
        let markers = layout.lines.flatMap(\.runs).filter { $0.footnote != nil }
        #expect(markers.map(\.text) == ["Item 1", "Item 3", "Item 1"])
        #expect(markers.allSatisfy { $0.footnote?.counter == "items" })
        #expect(layout.footnotes.flatMap(\.lineIndices).contains { layout.lines[$0].text.hasPrefix("Item 1 ") })
    }

    @Test
    func sectionCountersGiveNamedNotesOneIdentityPerNumberingScope() throws {
        let source = """
        = Scoped
        :counters: {notes:{within:"section",start:0,format:"N{n}"}}
        :counter-map: {footnote:"notes"}

        Preamble footnote:x[].

        == First

        Definition footnote:x[Shared text.] and new footnote:[First new note.].

        === Child

        Again footnote:x[].

        == Second

        New footnote:[Second new note.] and shared footnote:x[].
        """
        let layout = try render(source, sink: "sink(kind:\"endnote\",scope:\"chapter\")")
        #expect(layout.notePlacement == .sectionEndnotes)
        #expect(layout.endnotes.map { $0.entry.number } == [0, 0, 1, 0, 1])
        #expect(layout.endnotes.map { $0.entry.numberLabel } == ["N0", "N0", "N1", "N0", "N1"])
        #expect(Set(layout.endnotes.map { $0.entry.noteID }).count == 5)
        #expect(layout.endnotes[1].entry.referenceIDs.count == 2)
        #expect(layout.endnoteSources.filter { $0.runs.map(\.text).joined() == "Shared text." }.count == 3)
        #expect(throws: NativePDFError.self) { try render(source, placement: .documentEndnotes) }
    }

    @Test
    func zeroAndNegativeNumbersDoNotCollideWithSemanticBlockDestinations() throws {
        let layout = try render("""
        = Numbers
        :counters: {n:{start:-1,format:"{n}"}}
        :counter-map: {footnote:"n"}

        [[first]]
        First footnote:[Minus one.] and second footnote:[Zero.].
        """)
        #expect(layout.footnoteSources.map(\.number) == [-1, 0])
        #expect(layout.footnotes.flatMap(\.lineIndices).allSatisfy { layout.lines[$0].blockID < 0 })
        let destination = try #require(layout.destinations.first { $0.id == "first" })
        #expect(layout.lines.first { $0.blockID == destination.blockID }?.kind == .paragraph)
    }

    @Test
    func tableNotesParticipateInTheSameSequence() throws {
        let layout = try render("""
        = Table notes
        :counters: {n:{start:7,format:"[{n}]"}}
        :counter-map: {table:"n",footnote:"n"}

        .Data footnote:[Caption note.]
        |===
        | Cell footnote:[Cell note.]
        |===
        """, sink: "sink(kind:\"endnote\",scope:\"doc\")")
        #expect(layout.registeredObjects.first { $0.object.kind == "table" }?.object.number == 7)
        #expect(layout.endnotes.map { $0.entry.number } == [8, 9])
        #expect(layout.endnotes.map { $0.entry.label } == ["[8] ", "[9] "])
    }

    @Test
    func formattedMarkersRemainAtomicAcrossWrappingAndGeneratedPasses() throws {
        let source = """
        = Formatted
        :counters: {n:{start:8,format:"Note {n}"}}
        :counter-map: {footnote:"n"}

        toc::[]

        == A heading

        A sufficiently long paragraph preceding a reference footnote:x[A note.] then reuse footnote:x[].
        """
        let layout = try render(source, sink: "sink(kind:\"endnote\",scope:\"doc\")")
        #expect(layout.endnotes.count == 1 && layout.endnotes[0].entry.number == 8)
        #expect(layout.lines.flatMap(\.runs).filter { $0.footnote != nil }.map(\.text) == ["Note 8", "Note 8"])
        #expect(layout.generation?.stabilized == true)
        let fonts = try FontCatalog()
        let ref = FootnoteReference(noteID: "1", occurrenceID: "one", number: 8, numberLabel: "Note 8")
        let lines = try LineBreaker(fonts: fonts).wrap([.init(text: String(repeating: "m", count: 40), style: .regular),
            .init(text: "Note 8", style: .regular, footnote: ref)], size: 12, width: 48)
        #expect(lines.flatMap { $0 }.filter { $0.footnote != nil }.map(\.text) == ["Note 8"])
    }

    @Test
    func formattedContinuationsKeepDistinctIdentitiesWhenNumbersRepeat() throws {
        let body = String(repeating: "Measured supporting evidence stays in order. ", count: 50)
        let source = "= Continuations\n:counters: {n:{within:\"section\",start:0,format:\"N{n}\"}}\n:counter-map: {footnote:\"n\"}\n\n== First\n\nA footnote:x[\(body)].\n\npagebreak::[]\n\n== Second\n\nAgain footnote:x[]."
        let layout = try render(source, geometry: .init(width: 260, height: 280, left: 20, right: 20, top: 20, bottom: 20))
        #expect(layout.footnoteSources.map(\.number) == [0, 0])
        #expect(Set(layout.footnoteSources.map(\.id)).count == 2)
        #expect(Set(layout.lines.filter { $0.kind == .footnote }.map(\.blockID)).count == 2)
        let note = try #require(layout.footnotes.first { $0.continuesFromPrevious })
        let heading = try #require(note.continuationLineIndex)
        #expect(layout.lines[heading].text == "N0 (continued)")
        #expect(layout.footnotes.allSatisfy { $0.numberLabel == "N0" })
    }

    @Test
    func literalSinksValidateScopeAndRoundTripThroughTheCoreAST() throws {
        let expression = "sink(kind:\"endnote\", scope:\"doc\")"
        let (program, warnings) = LayoutDSLParser().parse(text: expression)
        #expect(warnings.isEmpty)
        guard case .node(let node) = try #require(program?.expressions.first) else { Issue.record("Expected sink"); return }
        let sink = try NativePDFNoteSink(node: node)
        #expect(try JSONDecoder().decode(NativePDFNoteSink.self, from: JSONEncoder().encode(sink)) == sink)
        let layout = try render("Reference footnote:[A note.].", sink: expression, placement: .sectionEndnotes)
        #expect(layout.notePlacement == .documentEndnotes && layout.noteSink == sink)
        #expect(try render("Reference footnote:[A note.].", sink: "sink(kind:\"footnote\",scope:\"page\")").footnotes.count == 1)
        #expect(throws: NativePDFError.self) { try render("Body.", sink: "sink(kind:\"footnote\",scope:\"page\")", columns: 2) }
    }

    @Test(arguments: ["pages[sink(kind:\"endnote\",scope:\"doc\")]", "sink(kind:\"endnote\",scope:\"part\")",
        "sink(kind:\"footnote\",scope:\"doc\")", "sink(kind:\"endnote\",scope:\"page\")", "sink(kind:\"endnote\",kind:\"footnote\")",
        "sink(kind:get(\"note.kind\"),scope:\"doc\")", "sink(kind:\"endnote\",scope:\"doc\")[text(\"x\")]", "sink(kind:\"endnote\",scope:\"doc\""])
    func unsupportedSinkProgramsFail(_ expression: String) {
        #expect(throws: NativePDFError.self) { try NativePDFNoteSink(expression: expression) }
    }

    @Test(arguments: [":counter-placement: {footnote:\"none\"}", ":objects: {footnote:{label:{show:false}}}",
        ":counters: {n:{format:\"  \"}}", ":counters: {n:{format:\"Note\\n{n}\"}}"])
    func hiddenOrInvalidNoteLabelsFail(_ attribute: String) {
        #expect(throws: NativePDFError.self) {
            try render("= Invalid\n:counters: {n:{format:\"{n}\"}}\n:counter-map: {footnote:\"n\"}\n" + attribute + "\n\nReference footnote:[A note.].")
        }
    }

    @Test
    func sharedSequenceOverflowFailsAndUnknownScopesWarn() throws {
        let document = AdocParser().parse(text: "= Overflow\n:counters: {n:{format:\"{n}\"}}\n:counter-map: {footnote:\"n\"}\n\nA footnote:[One.] B footnote:[Two.].", xadOptions: .init(enabled: true))
        var counters = try CounterConfiguration.resolve(document)
        counters.policies["n"] = .init(withinSection: false, start: Int.max, format: "{n}")
        #expect(throws: NativePDFError.self) { try SemanticFlow.blocks(from: document, counters: counters) }
        let layout = try render("= Scope\n:counters: {n:{within:\"unknown\",format:\"{n}\"}}\n:counter-map: {footnote:\"n\"}\n\nA footnote:[One.].")
        #expect(layout.generation?.warnings.count == 1)
        #expect(throws: NativePDFError.self) { try JSONDecoder().decode(NativePDFNoteSink.self, from: Data(#"{"kind":"endnote","scope":"part"}"#.utf8)) }
    }
}
