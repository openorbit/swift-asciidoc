import Foundation
import AsciiDocCore
import Testing
@testable import AsciiDocNativePDF

@Suite("Native PDF bibliographies")
struct BibliographyTests {
    private func render(_ source: String, geometry: NativePDFPageGeometry = .init(), style: NativePDFStyle = .init(),
                        notes: NativePDFNotePlacement = .footnotes, sink: NativePDFNoteSink? = nil, book: NativePDFBookLayout? = nil) throws -> PageLayout {
        let document = AdocParser().parse(text:source,xadOptions:.init(enabled:true))
        let result = try NativePDFRenderer(options:.init(style:style,pageGeometry:geometry,notePlacement:notes,noteSink:sink,bookLayout:book)).render(document)
        return try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
    }
    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of:"\u{00AD}",with:"").split(whereSeparator:\.isWhitespace).joined(separator:" ")
    }
    private func check(_ layout: PageLayout, style: NativePDFStyle = .init()) throws {
        #expect(!layout.bibliographyEntries.isEmpty)
        var groups: [Int: [Double]] = [:]
        for entry in layout.bibliographyEntries {
            let lines = entry.lineIndices.map { layout.lines[$0] }
            let first = try #require(lines.first)
            #expect(lines.allSatisfy { $0.kind == .bibliography })
            #expect(lines.allSatisfy { $0.size == style[.bibliography as NativePDFTextRole].size })
            #expect(first.marker?.text == entry.label)
            #expect(lines.dropFirst().allSatisfy { $0.marker == nil })
            for paragraph in entry.paragraphs {
                let painted = lines.filter { $0.blockID == paragraph.blockID }.map(\.logicalText).joined(separator:" ")
                #expect(normalized(painted) == normalized(paragraph.runs.map(\.logicalText).joined()))
            }
            for line in lines {
                let origin = layout.columnX(line.column,page:line.page)
                groups[entry.groupID,default:[]].append(line.x-origin)
                #expect(line.width <= line.availableWidth+0.00001)
                #expect(line.top >= layout.top-0.00001)
                #expect(line.top+line.leading <= layout.height-layout.bottom+0.00001)
                if let marker = line.marker {
                    #expect(abs(marker.x+marker.width+style.bibliographyLabelGap-line.x)<0.00001)
                    #expect(marker.x >= origin-0.00001)
                }
            }
            if let key = entry.key {
                let destination = try #require(layout.destinations.first { $0.id == key })
                #expect(destination.label == entry.label)
                #expect(destination.page == first.page && destination.column == first.column)
                #expect(abs(destination.x-(first.marker?.x ?? first.x))<0.00001)
            }
        }
        for indents in groups.values {
            #expect(indents.allSatisfy { abs($0-indents[0])<0.00001 })
        }
    }

    @Test
    func authoredDefaultAndCustomLabelsResolveForwardAndRepeatedCitations() throws {
        let layout = try render("""
        See <<alpha>>, <<beta>>, <<alpha>>, and <<beta,custom citation text>>.

        [bibliography]
        * [[[alpha]]] Ada. _First work_. 2024.
        * [[[beta,7]]] Bob. *Second work*. https://example.com[Publisher].
        """)
        #expect(layout.bibliographyEntries.map(\.key) == ["alpha","beta"])
        #expect(layout.bibliographyEntries.map(\.label) == ["[alpha]","[7]"])
        let citations = layout.links.filter { $0.target.kind == .internalID }
        #expect(citations.map(\.text) == ["[alpha]","[7]","[alpha]","custom citation text"])
        #expect(layout.links.contains { $0.target.kind == .uri })
        #expect(layout.lines.flatMap(\.runs).contains { $0.style == .italic && $0.text.contains("First") })
        #expect(layout.lines.flatMap(\.runs).contains { $0.style == .bold && $0.text.contains("Second") })
        try check(layout)
    }

    @Test(arguments:["bibliography", ".bibliography"])
    func standardSectionFormsRenderTheirBibliographyAndLeaveFollowingListsOrdinary(_ style: String) throws {
        let layout = try render("""
        [\(style)]
        == References

        * [[[a]]] A work.

        === Articles

        * [[[b,Ünicode]]] Another work.

        == Following

        * An ordinary bullet.
        """)
        #expect(layout.bibliographyEntries.count == 2)
        #expect(layout.bookmarks.map(\.title) == ["References","Articles","Following"])
        #expect(layout.lines.last?.marker?.text == "•")
        #expect(layout.lines.last?.kind == .paragraph)
        try check(layout)
    }

    @Test
    func keysCanContainColonsAndFileLikeSuffixesWhenTheyIdentifyLocalEntries() throws {
        let layout = try render("""
        See <<author:2024>> and <<source.adoc>>.

        [bibliography]
        * [[[author:2024,Author 2024]]] A work.
        * [[[source.adoc]]] Another work.
        """)
        #expect(layout.links.map(\.text) == ["[Author 2024]","[source.adoc]"])
        try check(layout)
    }

    @Test
    func wrappedEntriesHaveOneLabelAndHangingIndentsAcrossColumnsAndPages() throws {
        let long = Array(repeating:"A long bibliographic entry preserves every word while wrapping into additional columns and pages.",count:16).joined(separator:" ")
        let layout = try render("[bibliography]\n* [[[long,Long label]]] \(long)\n* [[[short,2]]] Final entry.",
            geometry:.init(width:420,height:300,left:25,right:25,top:25,bottom:25,columns:2,columnGap:18))
        #expect(layout.pageCount > 1)
        let entry = try #require(layout.bibliographyEntries.first)
        let lines = entry.lineIndices.map { layout.lines[$0] }
        #expect(Set(lines.map(\.column)).count == 2)
        #expect(lines.filter { $0.marker != nil }.count == 1)
        for page in 0..<layout.pageCount {
            for column in 0..<layout.columns {
                let fragment = lines.filter { $0.page == page && $0.column == column }
                #expect(fragment.isEmpty || fragment.count >= 2)
            }
        }
        try check(layout)
    }

    @Test
    func paragraphContinuationsUseTheSameEntryIndentAndDoNotRepeatLabels() throws {
        let layout = try render("""
        [bibliography]
        * [[[a]]] First paragraph of a reference.
        +
        A second paragraph with https://example.com[an external link].
        * [[[b]]] Another entry.
        """)
        let entry = try #require(layout.bibliographyEntries.first)
        #expect(entry.paragraphs.count == 2)
        #expect(entry.lineIndices.filter { layout.lines[$0].marker != nil }.count == 1)
        try check(layout)
    }

    @Test
    func bibliographyTitlesAndUnanchoredEntriesPreserveSourceOrder() throws {
        let layout = try render("""
        .Further reading
        [bibliography]
        * An unanchored recommendation.
        * [[[key]]] A linked work.
        """)
        #expect(layout.lines.first?.text == "Further reading")
        #expect(layout.bibliographyEntries.map(\.key) == [nil,"key"])
        #expect(layout.bibliographyEntries.first?.label == nil)
        try check(layout)
    }

    @Test
    func distinctBibliographyListsMeasureTheirOwnLabelGutters() throws {
        let layout = try render("""
        [bibliography]
        * [[[a,An extended label]]] A work.

        A separating paragraph.

        [bibliography]
        * [[[b,1]]] Another work.
        """)
        #expect(Set(layout.bibliographyEntries.map(\.groupID)).count == 2)
        let first = try #require(layout.bibliographyEntries.first?.lineIndices.first)
        let last = try #require(layout.bibliographyEntries.last?.lineIndices.first)
        #expect(layout.lines[first].indent > layout.lines[last].indent)
        try check(layout)
    }

    @Test(arguments:NativePDFNotePlacement.allCases)
    func citationsResolveFromNotesAndTablesWhileEntriesCanHaveTheirOwnNotes(_ placement: NativePDFNotePlacement) throws {
        let source = """
        Body.footnote:[See <<ref>>.]

        |===
        | Citation | <<ref>>
        |===

        [bibliography]
        * [[[ref,Ref]]] A work.footnote:[A bibliographic note with <<other>>.]
        * [[[other]]] Another work.
        """
        let layout = try render(source,notes:placement)
        #expect(layout.links.filter { $0.target.kind == .internalID && $0.target.value == "ref" }.count == 2)
        #expect(layout.links.contains { $0.target.value == "other" })
        try check(layout)
    }

    @Test
    func customTypographyGapsAndDuplexBookPagesUseFinalEntryCoordinates() throws {
        var style = NativePDFStyle()
        style[.bibliography] = .init(size:12,leading:18,spaceAfter:11)
        style.bibliographyLabelGap = 12
        style.bibliographyMinimumLabelWidth = 30
        let layout = try render("""
        Front matter.

        [[body]]
        == Body

        See <<a>>.

        [bibliography]
        * [[[a,1]]] A work.
        """,geometry:.init(left:70,right:40,duplex:true),style:style,book:.init(bodyStartID:"body"))
        #expect(layout.pageSequences.count == 2)
        #expect(layout.bibliographyEntries.first?.lineIndices.first.map { layout.lines[$0].page > 0 } == true)
        try check(layout,style:style)
    }

    @Test
    func bibliographyEquationsAndSoftHyphensRetainTheirSource() throws {
        let source = """
        [bibliography]
        * [[[eq]]] A work on $\\frac{x^2}{1+y}$ and inter\u{00AD}operability.
        """
        let layout = try render(source)
        #expect(layout.equations.count == 1)
        #expect(layout.equations.first?.box.rules.isEmpty == false)
        try check(layout)
    }

    @Test(arguments:[
        "See <<missing>>.\n\n[bibliography]\n* [[[known]]] A work.",
        "[bibliography]\n* [[[dup]]] A work.\n* [[[dup]]] Another work.",
        "[[dup]]\nA paragraph.\n\n[bibliography]\n* [[[dup]]] A work.",
        "[bibliography]\n. [[[ordered]]] An invalid numbered bibliography.",
        "[bibliography]\n* [[[empty]]]",
        "[bibliography]\n* [[[key]]] A work.\n+\n----\ncode\n----",
        "[bibliography,start=3]\n* [[[key]]] A work."
    ])
    func invalidBibliographiesFailExplicitly(_ source: String) {
        #expect(throws:NativePDFError.self) { try render(source) }
    }

    @Test
    func labelsTooWideForTheirRegionFailInsteadOfOverlappingTheBody() {
        #expect(throws:NativePDFError.self) { try render("[bibliography]\n* [[[key,"+String(repeating:"Long",count:30)+"]]] A work.") }
    }
}
