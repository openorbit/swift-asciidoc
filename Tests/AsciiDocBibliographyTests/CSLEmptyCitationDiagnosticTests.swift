// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Empty CSL citation publication diagnostics")
struct CSLEmptyCitationDiagnosticTests {
    let message = "[CSL STYLE ERROR: reference with no printed form.]"
    func item(_ id: String = "a", dated: Bool = false) throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string(id),"type":.string("book"),"title":.string("Known")]
        if dated { fields["issued"] = .object(["date-parts":.array([.array([.number(2024)])])]) }
        return try .init(fields:fields)
    }
    func style(note: Bool = false, rule: String? = nil, options: String = "") throws -> CSLStyle {
        let rule = rule ?? #"<date variable="issued" prefix="(" suffix=")"><date-part name="year"/></date>"#
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\"><citation \(options)><layout delimiter=\"; \">\(rule)</layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    @Test(arguments:[false,true])
    func emptyRawClustersHaveAlignedDiagnosticsAndVisibleFallback(_ bibliography: Bool) throws {
        let source = try item(), original = source.fields
        let result = try style().format(items:[source],citations:[.init(items:[.init(id:"a")])],includeBibliography:bibliography)
        #expect(result.citations[0].isEmpty)
        #expect(result.citationDiagnostics == [.noPrintedForm])
        #expect(result.visibleCitations[0].plainText() == message)
        #expect(!HtmlInlineRenderer().render(result.visibleCitations[0],context:.init()).contains("href="))
        #expect(source.fields == original)
    }
    @Test func nonemptyAndPartiallyPrintedClustersKeepTheirFormatting() throws {
        let result = try style().format(items:[item(),item("b",dated:true)],citations:[.init(items:[.init(id:"a")]),.init(items:[.init(id:"b")]),.init(items:[.init(id:"a"),.init(id:"b")])],linkCitations:false)
        #expect(result.citationDiagnostics == [.noPrintedForm,nil,nil])
        #expect(result.visibleCitations.map { $0.plainText() } == [message,"(2024)","(2024)"])
        #expect(result.visibleCitations[1] == result.citations[1])
        #expect(result.visibleCitations[2] == result.citations[2])
        let spaces = try style(rule:#"<text value=" " font-style="italic"/>"#).format(items:[item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(spaces.citationDiagnostics == [nil])
        #expect(spaces.visibleCitations == spaces.citations)
    }
    @Test func publicationFallbackDoesNotEnterAmbiguityProbes() throws {
        let rule = #"<date variable="issued"><date-part name="year"/></date><text variable="year-suffix"/>"#
        let result = try style(rule:rule,options:#"disambiguate-add-year-suffix="true""#).format(items:[item(),item("b")],citations:[.init(items:[.init(id:"a")]),.init(items:[.init(id:"b")])])
        #expect(result.citations.allSatisfy { $0.isEmpty })
        #expect(result.citationDiagnostics == [.noPrintedForm,.noPrintedForm])
        #expect(result.visibleCitations.map { $0.plainText() } == [message,message])
    }
    @Test func incrementalChangesUsePublicationTextWhileSnapshotsRetainRawData() throws {
        var session = try CSLCitationSession(style:style(),items:[item(),item("b",dated:true)],includeBibliography:false)
        let first = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        #expect(first.result.citations[0].isEmpty)
        #expect(first.changes[0].inlines.plainText() == message)
        #expect(try session.reorder(session.order).changes.isEmpty)
        let printed = try session.update(id:"one",citation:.init(items:[.init(id:"b")]))
        #expect(printed.changes[0].inlines.plainText() == "(2024)")
        #expect(printed.result.citationDiagnostics == [nil])
        let missing = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        #expect(missing.changes[0].inlines.plainText() == message)
        let empty = try session.reorder([])
        #expect(empty.result.visibleCitations.isEmpty && empty.result.citationDiagnostics.isEmpty)
    }
    @Test(arguments:[false,true])
    func noteAndInTextDiagnosticsReachEveryPublicationBackend(_ note: Bool) throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style(note:note))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains(message))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(message))
    }
}
