import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF
@testable import NativePDFSpecimens

@Suite("Native generated lists and counters")
struct GeneratedContentTests {
    private func render(_ source: String, options: NativePDFOptions = .init()) throws -> (NativePDFResult, PageLayout) {
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        let result = try NativePDFRenderer(options: options).render(document,
            sourceURL: NativePDFSpike.resource("image-specimen", extension: "adoc"))
        return (result, try JSONDecoder().decode(PageLayout.self, from: result.layoutJSON))
    }

    @Test
    func sharedNamedCounterUsesDocumentOrderAcrossKinds() throws {
        let (_, layout) = try render("""
        = Counters
        :counters: {shared:{within:"doc",start:7,format:"Object {n}"}}
        :counter-map: {listing:"shared",table:"shared"}

        .Source
        ----
        code
        ----

        .Data
        |===
        | One | Two
        |===
        """)
        #expect(layout.registeredObjects.map { $0.object.number } == [7, 8])
        #expect(layout.registeredObjects.map { $0.object.label } == ["Object 7", "Object 8"])
        #expect(layout.lines.contains { $0.text == "Object 7: Source" })
        #expect(layout.lines.contains { $0.text == "Object 8: Data" })
        #expect(layout.generation?.passes == 1)
    }

    @Test
    func sectionScopeResetsOnlyAtTopLevelSections() throws {
        let (_, layout) = try render("""
        = Scoped
        :counters: {samples:{within:"section",start:1,format:"Listing {n}"}}
        :counter-map: {listing:"samples"}

        .Prelude
        ----
        code
        ----

        == First

        .First sample
        ----
        code
        ----

        === Child

        .Child sample
        ----
        code
        ----

        == Second

        .Second sample
        ----
        code
        ----
        """)
        #expect(layout.registeredObjects.filter { $0.object.kind == "listing" }.map { $0.object.number } == [1, 1, 2, 1])
    }

    @Test
    func referenceTextAndHiddenLabelsRemainIndependentOfCounters() throws {
        let (_, layout) = try render("""
        = Labels
        :counters: {samples:{format:"Listing {n}"}}
        :counter-map: {listing:"samples"}
        :objects: {listing:{label:{show:false}}}

        xref:sample[] and xref:explicit[].

        [[sample]]
        .Source
        ----
        code
        ----

        [[explicit,Authored reference]]
        .Second source
        ----
        code
        ----
        """)
        #expect(layout.lines.first { $0.kind == .paragraph }?.text == "Listing 1: Source and Authored reference.")
        #expect(layout.lines.filter { $0.kind == .caption }.map(\.text) == ["Source", "Second source"])
        #expect(layout.registeredObjects.filter { $0.object.kind == "listing" }.map { $0.object.label } == ["Listing 1", "Listing 2"])
    }

    @Test
    func collectionOrderDoesNotChangeSourceCounterAssignment() throws {
        let (_, layout) = try render("""
        = Collection
        :counters: {req:{start:10,format:"R{n}"}}
        :counter-map: {requirements:"req"}

        listof::requirements[title=Requirements]

        [collect=requirements,order=2]
        Later in the list.

        [collect=requirements,order=1]
        Earlier in the list.
        """)
        let objects = layout.registeredObjects.map(\.object)
        #expect(objects.map(\.number) == [10, 11])
        #expect(layout.generatedEntries.map(\.objectID) == [objects[1].id, objects[0].id])
        #expect(layout.generatedEntries.allSatisfy { $0.displayedPage == 1 })
        #expect(layout.generation?.stabilized == true)
    }

    @Test
    func digitGrowthAndWrappedEntriesConvergeToActualPages() throws {
        let title = String(repeating: "A measured section title ", count: 3)
        var source = "= Many pages\n\ntoc::[]\n\n"
        for index in 1...12 { source += "pagebreak::[]\n\n== \(index) \(title)\n\nText.\n\n" }
        let (_, layout) = try render(source, options: .init(pageGeometry: .init(width: 290, height: 330,
            left: 20, right: 20, top: 30, bottom: 30)))
        #expect(layout.pageCount > 10)
        #expect((layout.generation?.passes ?? 0) >= 3)
        #expect(layout.generatedEntries.contains { $0.labelLineIndices.count > 1 })
        let positions = Dictionary(uniqueKeysWithValues: layout.registeredObjects.map { ($0.object.id, $0) })
        for entry in layout.generatedEntries {
            #expect(entry.displayedPage == positions[entry.objectID]!.page + 1)
            let lines = entry.labelLineIndices.map { layout.lines[$0] }
            #expect(Set(lines.map(\.page)).count == 1 && Set(lines.map(\.column)).count == 1)
            #expect(layout.lines[entry.numberLineIndex].baseline == lines.last?.baseline)
        }
    }

    @Test
    func contentsDepthAndEmptyListsDoNotCollectTheirOwnTitles() throws {
        let (_, layout) = try render("toc::[levels=1]\n\nlistof::figure[]\n\n== Parent\n\nText.\n\n=== Child\n\nText.")
        #expect(layout.registeredObjects.map { $0.object.title } == ["Parent", "Child"])
        #expect(layout.generatedEntries.count == 1)
        #expect(layout.lines.contains { $0.text == "No entries." })
    }

    @Test
    func boundedPassesFailExplicitlyAndNumberingIsRepeatable() throws {
        #expect(throws: NativePDFError.self) { try render("toc::[]\n\n== Section\n\nBody.", options: .init(maximumLayoutPasses: 1)) }
        let source = "= Repeat\n:counters: {s:{format:\"Section {n}\"}}\n:counter-map: {heading:\"s\"}\n\ntoc::[]\n\n== One\n\nText."
        let (_, first) = try render(source)
        let (_, second) = try render(source)
        #expect(first.registeredObjects == second.registeredObjects)
        #expect(first.lines.filter { $0.kind == .heading }.map(\.text) == ["Contents", "Section 1 One"])
    }

    @Test
    func unknownScopeAndInvalidOrderUseDocumentFallbackWithWarnings() throws {
        let (result, layout) = try render("""
        = Fallback
        :counters: {r:{within:"unknown",format:"R{n}"}}
        :counter-map: {requirements:"r"}

        [collect=requirements,order=bad]
        One.

        == Section

        [collect=requirements]
        Two.
        """)
        #expect(result.warnings.count == 2)
        #expect(layout.registeredObjects.filter { $0.object.counter == "r" }.map { $0.object.number } == [1, 2])
    }

    @Test(arguments: [
        ":counters: {x:{format:\"{chapter}.{n}\"}}", ":counters: {x:{start:1.5}}", ":counters: {x:{start:true}}",
        ":counter-map: {figure:\"undefined\"}", ":counter-placement: {heading:\"right-margin\"}",
        ":counters: {page:{within:\"section\",format:\"{n}\"}}", ":objects: {figure:{caption:{position:\"margin\"}}}"
    ])
    func unsupportedPoliciesFail(_ attributes: String) {
        #expect(throws: NativePDFError.self) { try render("= Invalid\n\(attributes)\n\nBody.") }
    }

    @Test
    func unknownSourceAndCounterOverflowFail() {
        #expect(throws: NativePDFError.self) { try render("listof::misspelled[]") }
        #expect(throws: NativePDFError.self) {
            try render("= Empty\n:imagesdir: Images\n\nlistof::custom[]\n\n[collect=custom]\nimage::badge.png[]")
        }
        let doc = AdocDocument(typedAttributes: ["counters": .dictionary(["x": .dictionary(["start": .number(1)])]),
            "counter-map": .dictionary(["paragraph": .string("x")])])
        // A shared sequence must fail rather than wrap at its integer boundary.
        #expect(throws: NativePDFError.self) {
            var config = try CounterConfiguration.resolve(doc)
            config.policies["x"] = .init(withinSection: false, start: Int.max, format: "{n}")
            var blocks = [FlowBlock(id: 0, kind: .paragraph, runs: [.init(text: "One", style: .regular)],
                objects: [.init(id: "one", blockID: 0, kind: "paragraph", title: "One", level: 0, startsSection: false, collection: nil, order: 0, canShowLabel: true)]),
                FlowBlock(id: 1, kind: .paragraph, runs: [.init(text: "Two", style: .regular)],
                objects: [.init(id: "two", blockID: 1, kind: "paragraph", title: "Two", level: 0, startsSection: false, collection: nil, order: 0, canShowLabel: true)])]
            try config.apply(to: &blocks)
        }
    }
}
