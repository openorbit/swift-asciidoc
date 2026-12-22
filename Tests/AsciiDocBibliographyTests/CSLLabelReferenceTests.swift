// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Native bibliography label cross-references")
struct CSLLabelReferenceTests {
    func document(_ label: [AdocInline], alignment: AdocBibliographyPresentation.Alignment = .flush) throws -> AdocDocument {
        var document = AdocParser().parse(text:"[bibliography]\n* [[[entry]]] Body.\n\n[[target]]\n== Target section\n\nText.\n")
        let index = try #require(document.blocks.firstIndex { if case .list = $0 { true } else { false } })
        guard case .list(var list) = document.blocks[index] else { throw CSLError("Expected bibliography") }
        list.items[0].bibliography = .init(label:label,citation:[.text("Entry",span:nil)],alignment:alignment)
        document.blocks[index] = .list(list)
        return document
    }
    @Test(arguments:[AdocBibliographyPresentation.Alignment.flush,.margin])
    func forwardReferencesResolveBeforeLabelMeasurement(_ alignment: AdocBibliographyPresentation.Alignment) throws {
        let source: [AdocInline] = [.xref(target:.init(raw:"target"),text:[],span:nil)]
        let document = try document(source,alignment:alignment)
        let result = try NativePDFRenderer(options:.init(pageGeometry:.init(width:500,height:400,left:150,right:40,top:40,bottom:40))).render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        let line = try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
        let marker = try #require(line.marker), link = try #require(layout.links.first { $0.target.value == "target" })
        #expect(marker.text == "Target section")
        #expect(link.text == marker.text)
        #expect(link.target.kind == .internalID)
        #expect(abs(marker.width-link.width) < 0.001 && abs(marker.x-link.x) < 0.001)
        #expect(layout.bibliographyEntries[0].label == marker.text)
        #expect(layout.destinations.contains { $0.id == "target" })
        #expect(String(decoding:result.data,as:UTF8.self).contains("/Dest"))
        guard case .list(let list) = document.blocks.first else { Issue.record("Expected bibliography"); return }
        #expect(list.items[0].bibliography?.label == source)
    }
    @Test func explicitStyledTextAndLocalLinksKeepTheirOwnLabels() throws {
        for label in [
            [AdocInline.xref(target:.init(raw:"target"),text:[.strong([.text("REF",span:nil)],span:nil)],span:nil)],
            [.link(target:"#target",text:[.text("REF",span:nil)],span:nil)]
        ] {
            let result = try NativePDFRenderer().render(document(label))
            let layout = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
            #expect(layout.lines.first { $0.marker != nil }?.marker?.text == "REF")
            #expect(layout.links.contains { $0.target.value == "target" && $0.text == "REF" })
        }
    }
    @Test func unresolvedAndCrossDocumentTargetsStillFail() throws {
        for target in ["missing","other.adoc#target"] {
            #expect(throws:NativePDFError.self) {
                try NativePDFRenderer().render(document([.xref(target:.init(raw:target),text:[],span:nil)]))
            }
        }
    }
    @Test func resolvedLabelControlsAndEmptyFallbacksAreRejected() throws {
        let runs = try SemanticFlow.runs([.xref(target:.init(raw:"target"),text:[],span:nil)],style:.regular)
        for text in ["","two\nlines","a\tb"] {
            #expect(throws:NativePDFError.self) { try BibliographyFlow.resolveLabel(runs,labels:["target":text]) }
        }
    }
}
