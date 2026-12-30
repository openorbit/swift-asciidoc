// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Unprinted CSL bibliography entries")
struct CSLOmittedEntryTests {
    func items() throws -> [CSLItem] {
        try [("a","book","Anderson"),("b","personal_communication","Brown"),("c","book","Crane")].map { id,type,family in
            try CSLItem(fields:["id":.string(id),"type":.string(type),"title":.string(id),"author":.array([.object(["family":.string(family)])])])
        }
    }
    func style(numbered: Bool = false, blocks: Bool = false, repeated: Bool = false) throws -> CSLStyle {
        let names = #"<names variable="author"><name form="short"/></names>"#
        let body = numbered ? #"<text variable="citation-number" suffix=". "/>"# + names : names
        return try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text">
        <macro name="number"><text variable="citation-number"/></macro>
        <citation><sort><key variable="citation-number"/></sort><layout delimiter="; "><group font-style="italic">\(names)</group></layout></citation>
        <bibliography \(repeated ? "subsequent-author-substitute=\"—\"" : "")><layout><choose><if type="personal_communication" match="none"><group \(blocks ? "display=\"block\"" : "")>\(body)</group></if></choose></layout></bibliography>
        </style>
        """)
    }
    func format(_ selected: CSLStyle, values: [CSLItem]? = nil) throws -> CSLResult {
        let values = try values ?? items()
        return try selected.format(items:values,citations:[.init(items:values.map { .init(id:$0.id) })],destination: { "entry-"+$0 })
    }
    @Test(arguments:[false,true])
    func emptyEntriesAreRetainedForInspectionAndOmittedFromPublication(_ blocks: Bool) throws {
        let result = try format(style(blocks:blocks))
        #expect(result.bibliography.map(\.id) == ["a","b","c"])
        #expect(result.bibliography.map(\.isOmitted) == [false,true,false])
        #expect(result.visibleBibliography.map(\.id) == ["a","c"])
        #expect(result.citations[0].plainText() == "Anderson; Brown; Crane")
        let html = HtmlInlineRenderer().render(result.citations[0],context:.init())
        #expect(html.contains("entry-a") && html.contains("entry-c"))
        #expect(!html.contains("entry-b"))
        #expect(html.contains("<em>Brown</em>"))
        var calls = 0
        _ = try style(blocks:blocks).format(items:items(),citations:[.init(items:[.init(id:"b")])],linkCitations:false,destination: { id in calls += 1; return id })
        #expect(calls == 0)
    }
    @Test func numberedOutputKeepsItsSlotsWhileSortKeysAndUnusedMacrosDoNot() throws {
        let selected = try style(numbered:true)
        #expect(selected.rendersCitationNumbers())
        let result = try format(selected)
        #expect(result.visibleBibliography.map(\.id) == ["a","b","c"])
        #expect(result.bibliography.allSatisfy { !$0.isOmitted })
        #expect(result.bibliography[2].body.plainText() == "3. Crane")
        #expect(try style().rendersCitationNumbers() == false)
    }
    @Test func omissionPreservesSelectedRecordAdjacencyForRepeatedAuthors() throws {
        var values = try items()
        var third = values[2].fields
        third["author"] = values[0]["author"]
        values[2] = try CSLItem(fields:third)
        let result = try format(style(repeated:true),values:values)
        #expect(result.visibleBibliography.map { $0.body.plainText() } == ["Anderson","Anderson"])
    }
    @Test func aVisibleLabelIsNotAnOmittedEntry() throws {
        let selected = try CSLTests().style(#"<text variable="id"/>"#,bibliography:#"<text variable="id" display="left-margin"/>"#)
        let result = try format(selected)
        #expect(result.visibleBibliography.count == 3)
        #expect(result.bibliography.allSatisfy { !$0.isOmitted })
    }
    @Test(arguments:[false,true])
    func publicationBackendsReceiveNoDanglingLinksOrEmptyRows(_ allOmitted: Bool) throws {
        let values = try allOmitted ? [items()[1]] : items()
        let originals = values.map(\.fields)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:values)]),contexts:[.init(style:style())])
        let source = allOmitted ? "See cite:[b].\n\nInline bibitem:[b].\n\nbibliography::[]" : "See cite:[a,b,c].\n\nbibliography::[]"
        let document = try processor.process(AdocParser().parse(text:source))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Brown"))
            if allOmitted {
                if backend == .latex { #expect(!output.contains(#"\begin{itemize}"#) && !output.contains(#"\begin{description}"#)) }
                if backend == .docbook5 { #expect(!output.contains("<itemizedlist") && !output.contains("<bibliolist")) }
            }
        }
        let pdf = try NativePDFRenderer().render(document)
        #expect(pdf.data.starts(with:Data("%PDF".utf8)))
        #expect(values.map(\.fields) == originals)
    }
}
