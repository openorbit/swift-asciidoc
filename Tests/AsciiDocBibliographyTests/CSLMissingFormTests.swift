// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Numbered CSL missing-form diagnostics")
struct CSLMissingFormTests {
    let message = "2. [CSL STYLE ERROR: reference with no printed form.]"
    @Test func rawRecordsAndPublicationDiagnosticsRemainDistinct() throws {
        let result = try CSLOmittedEntryTests().format(CSLOmittedEntryTests().style(numbered:true))
        #expect(result.bibliography[1].body.isEmpty)
        #expect(result.bibliography[1].diagnostic == .noPrintedForm(citationNumber:2))
        #expect(result.bibliography[1].isOmitted == false)
        #expect(result.visibleBibliography.map(\.id) == ["a","b","c"])
        #expect(result.visibleBibliography[1].body.plainText() == message)
        #expect(result.visibleBibliography[1].diagnostic == result.bibliography[1].diagnostic)
        #expect(result.visibleBibliography[2].body.plainText() == "3. Crane")
        #expect(result.citations[0].plainText() == "Anderson; Brown; Crane")
    }
    @Test func unnumberedOmissionsAndVisibleLabelsDoNotAcquireDiagnostics() throws {
        let omitted = try CSLOmittedEntryTests().format(CSLOmittedEntryTests().style())
        #expect(omitted.bibliography[1].isOmitted)
        #expect(omitted.bibliography.allSatisfy { $0.diagnostic == nil })
        let labelOnly = try CSLTests().style(#"<text variable="citation-number"/>"#,bibliography:#"<text variable="citation-number" display="left-margin"/>"#)
        let result = try CSLOmittedEntryTests().format(labelOnly)
        #expect(result.bibliography.allSatisfy { $0.diagnostic == nil })
    }
    @Test func sortedNumberingAndStructuredLayoutsUseTheReservedSlot() throws {
        let names = #"<names variable="author"><name form="short"/></names>"#
        let rule = #"<choose><if type="personal_communication" match="none"><group display="block"><text variable="citation-number" suffix=". "/>"# + names + #"</group></if></choose>"#
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout>\(names)</layout></citation><bibliography><sort><key variable=\"type\" sort=\"descending\"/></sort><layout>\(rule)</layout></bibliography></style>"
        let result = try CSLOmittedEntryTests().format(CSLStyle(xml:xml))
        #expect(result.visibleBibliography.map(\.id) == ["b","a","c"])
        #expect(result.visibleBibliography[0].body.plainText() == "1. [CSL STYLE ERROR: reference with no printed form.]")
        #expect(result.bibliography[0].diagnostic == .noPrintedForm(citationNumber:1))
        #expect(result.bibliography[0].parts.isEmpty)
        #expect(result.visibleBibliography[2].body.plainText() == "3. Crane")
    }
    @Test func diagnosticsAndInlineBibitemsReachEveryPublicationBackend() throws {
        let items = try CSLOmittedEntryTests().items(), originals = items.map(\.fields)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:CSLOmittedEntryTests().style(numbered:true))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b,c].\n\nInline bibitem:[b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.components(separatedBy:message).count == 3)
        }
        let pdf = try NativePDFRenderer().render(document)
        #expect(String(decoding:pdf.layoutJSON,as:UTF8.self).contains(message))
        #expect(items.map(\.fields) == originals)
    }
}
