// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography titles and block destinations")
struct CSLBibliographyHeadingTests {
    func style(_ layout: String = "plain") throws -> CSLStyle {
        let body: String, options: String
        switch layout {
        case "flush", "margin":
            options = "second-field-align=\"\(layout)\""
            body = #"<text variable="citation-number" suffix=". "/><text variable="title"/>"#
        case "blocks":
            options = ""
            body = #"<group display="block"><text variable="title"/></group><group display="indent"><text value="Details"/></group>"#
        case "empty":
            options = ""
            body = #"<choose><if type="personal_communication" match="none"><text variable="title"/></if></choose>"#
        default: options = ""; body = #"<text variable="title"/>"#
        }
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><text variable=\"title\"/></layout></citation><bibliography \(options)><layout>\(body)</layout></bibliography></style>")
    }
    func document(_ layout: String = "plain", title: Bool = true, anchor: Bool = true) throws -> AdocDocument {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string(layout == "empty" ? "personal_communication" : "book"),"title":.string("Alpha")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style(layout))])
        let reference = anchor ? "See xref:refs[reference list]; cite:[a]." : "See cite:[a]."
        let metadata = (anchor ? "[[refs]]\n" : "") + (title ? ".Resources & _sources_\n" : "")
        return try processor.process(AdocParser().parse(text:reference+"\n\n"+metadata+"bibliography::[]"))
    }
    func render(_ document: AdocDocument, backend: Backend = .latex) throws -> String {
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
    }
    @Test(arguments:["plain","flush","margin","blocks","empty"])
    func authoredTitlesAndAnchorsSurviveEveryBibliographyLayout(_ layout: String) throws {
        let document = try document(layout)
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try render(document,backend:backend)
            #expect(output.components(separatedBy:"Resources").count == 2)
            if backend == .latex {
                #expect(output.contains(#"\textbf{ Resources \& \textit{sources} }"#))
                #expect(output.components(separatedBy:#"\phantomsection\label{refs}"#).count == 2)
                #expect(output.contains(#"\hyperref[refs]{reference list}"#))
                if layout == "empty" {
                    #expect(!output.contains(#"\begin{description}"#) && !output.contains(#"\begin{list}"#))
                } else {
                    let heading = try #require(output.range(of:"Resources"))
                    let list = try #require(output.range(of:layout == "margin" ? #"\begin{list}"# : #"\begin{description}"#))
                    #expect(heading.lowerBound < list.lowerBound)
                }
            }
        }
        let result = try NativePDFRenderer().render(document)
        let native = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        let heading = try #require(native.lines.first { $0.kind == .heading })
        #expect(heading.runs.map(\.text).joined() == "Resources & sources")
        #expect(native.destinations.contains { $0.id == "refs" && $0.blockID == heading.blockID })
        #expect(native.links.contains { $0.target.value == "refs" && $0.text == "reference list" })
    }
    @Test(arguments:[(false,false),(false,true),(true,false),(true,true)])
    func titleAndAnchorRemainIndependentAndOptional(_ example: (Bool,Bool)) throws {
        let document = try document(title:example.0,anchor:example.1)
        let output = try render(document)
        #expect(output.contains("Resources") == example.0)
        #expect(output.contains(#"\label{refs}"#) == example.1)
        #expect(output.components(separatedBy:#"\begin{description}"#).count == 2)
        let result = try NativePDFRenderer().render(document)
        let native = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        #expect(native.lines.contains { $0.kind == .heading } == example.0)
        #expect(native.destinations.contains { $0.id == "refs" } == example.1)
    }
}
