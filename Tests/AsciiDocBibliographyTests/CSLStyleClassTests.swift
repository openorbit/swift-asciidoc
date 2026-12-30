// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL style classes and optional bibliographies")
struct CSLStyleClassTests {
    func style(_ kind: String = "in-text", bibliography: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="\(kind)">
        <citation><layout prefix="(" suffix=")" delimiter="; "><text variable="title"/></layout></citation>
        \(bibliography)
        </style>
        """)
    }
    func processor(_ kind: String = "in-text", bibliography: String = "") throws -> BibliographyProcessor {
        try .init(catalog:.init(sources:[.init(name:"data",items:CSLTests().items())]),contexts:[.init(style:style(kind,bibliography:bibliography))])
    }
    @Test(arguments:["in-text","note"])
    func citationOnlyStylesFormatWithoutInventedBibliographyOrDestinations(_ kind: String) throws {
        let style = try style(kind)
        #expect(!style.hasBibliography)
        #expect(style.citationClass.rawValue == kind)
        let result = try style.format(items:CSLTests().items(),citations:[.init(items:[.init(id:"a"),.init(id:"b")])])
        #expect(result.citations[0].plainText() == "(A *literal* & honest title; Second work)")
        #expect(result.bibliography.isEmpty)
        #expect(!result.citations[0].contains { if case .xref = $0 { true } else { false } })
    }
    @Test func omittedBibliographyDoesNotRenderItsContentsOrCreateDeadLinks() throws {
        let bibliography = "<bibliography><layout><text term=\"unavailable-term\"/></layout></bibliography>"
        let style = try style(bibliography:bibliography)
        let result = try style.format(items:CSLTests().items(),citations:[.init(items:[.init(id:"b")])],includeBibliography:false)
        #expect(result.bibliography.isEmpty)
        #expect(result.citations[0].plainText() == "(Second work)")
        #expect(!result.citations[0].contains { if case .xref = $0 { true } else { false } })
        #expect(throws:CSLError.self) { try style.format(items:CSLTests().items(),citations:[.init(items:[.init(id:"b")])]) }
    }
    @Test func inTextCitationsNeedNoBibliographyDirective() throws {
        let p = try processor()
        let document = try p.process(AdocParser().parse(text:"See cite:[b]."))
        guard case .paragraph(let paragraph) = document.blocks.first else { Issue.record("Missing paragraph"); return }
        #expect(paragraph.text.plain == "See (Second work).")
        #expect(document.blocks.count == 1)
        _ = try NativePDFRenderer().render(document)
    }
    @Test func noteStyleCreatesNotesAndReusesAnExistingNoteContext() throws {
        let p = try processor("note")
        let document = try p.process(AdocParser().parse(text:"First cite:[b]. An existing note.footnote:[See *cite:[a]*.]"))
        guard case .paragraph(let paragraph) = document.blocks.first else { Issue.record("Missing paragraph"); return }
        let notes = paragraph.text.inlines.compactMap { node -> [AdocInline]? in
            if case .footnote(let content,_,_,_) = node { return content }; return nil
        }
        #expect(notes.count == 2)
        #expect(notes[0].plainText() == "(Second work)")
        #expect(notes[1].plainText() == "See (A *literal* & honest title).")
        guard case .strong(let content,_) = notes[1].dropFirst().first else { Issue.record("Missing inherited note formatting"); return }
        #expect(!content.contains { if case .footnote = $0 { true } else { false } })
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        #expect((layout["footnoteSources"] as? [[String:Any]])?.count == 2)
    }
    @Test(arguments:NativePDFNotePlacement.allCases)
    func generatedNoteCitationsUseTheSelectedPDFNotePlacement(_ placement: NativePDFNotePlacement) throws {
        let document = try processor("note").process(AdocParser().parse(text:"See cite:[b]."))
        _ = try NativePDFRenderer(options:.init(notePlacement:placement)).render(document)
    }
    @Test func noteStylesKeepAnOptionalBibliographyAndItsLinks() throws {
        let p = try processor("note",bibliography:"<bibliography><layout><text variable=\"title\"/></layout></bibliography>")
        let document = try p.process(AdocParser().parse(text:"See cite:[b].\n\nbibliography::[]"))
        guard case .paragraph(let paragraph) = document.blocks.first,
              case .footnote(let content,_,_,_) = paragraph.text.inlines.dropFirst().first,
              case .xref = content.dropFirst().first else { Issue.record("Missing linked note citation"); return }
        #expect(document.blocks.count == 2)
        _ = try NativePDFRenderer().render(document)
    }
    @Test func citationOnlyStyleRejectsBibliographyAndBibitemRequests() throws {
        let p = try processor("note")
        for source in ["cite:[b]\n\nbibliography::[]", "bibitem:[b]"] {
            #expect(throws:CSLError.self) { try p.process(AdocParser().parse(text:source)) }
        }
    }
    @Test(arguments:["<citation><layout/></citation>","<bibliography/>","<bibliography><layout/><layout/></bibliography>"])
    func duplicateOrMalformedLayoutsStillFail(_ extra: String) {
        #expect(throws:CSLError.self) { try style(bibliography:extra) }
    }
    @Test func conditionalDisambiguationDoesNotExpandAUniqueCitation() throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout><choose><if disambiguate=\"true\"><text term=\"ibid\"/></if><else><text variable=\"title\"/></else></choose></layout></citation></style>"
        let style = try CSLStyle(xml:xml)
        let item = try CSLYearSuffixTests().item("a",title:"Unique")
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "Unique")
    }

    @Test func configuredNoteOnlyStyleWorksAcrossBackendsIncludingCaptionsAndCells() throws {
        let url = try CSLReferenceTests().resource("csl-notes","adoc")
        let document = AdocParser().parse(text:try String(contentsOf:url,encoding:.utf8),preprocessorOptions:.init(sourceURL:url),xadOptions:.init(enabled:true))
        let processed = try BibliographyProcessor.prepare(document,sourceURL:url)
        #expect(try BibliographyProcessor.prepare(processed,sourceURL:url) == processed)
        let resolution = FootnoteResolver().resolve(processed)
        #expect(resolution.definitions.map(\.id) == [1,2,3,4,5])
        #expect(resolution.definitions[1].content.plainText().hasPrefix("For background, see D. Müller"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            for id in 1...5 {
                #expect(output.contains(backend == .html5 ? "id=\"_footnoteref_\(id)\"" : "xml:id=\"_footnotedef_\(id)\""))
            }
            #expect(!output.contains("_footnotedef_0"))
            #expect(!output.contains("#csl-") && !output.contains("linkend=\"csl-"))
            #expect(!output.contains("csl-bibliography") && !output.contains("<bibliolist"))
            #expect(output.contains("cite:[paper]")) // Source body stays literal.
        }
        let pdf = try NativePDFRenderer().render(document,sourceURL:url)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        #expect((layout["footnoteSources"] as? [[String:Any]])?.count == 5)
        #expect((layout["bibliographyEntries"] as? [[String:Any]])?.isEmpty == true)
    }
}
