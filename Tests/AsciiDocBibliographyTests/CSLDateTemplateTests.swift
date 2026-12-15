// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocRender
import AsciiDocNativePDF
import AsciiDocCore
@testable import AsciiDocBibliography

@Suite("Localized CSL dates")
struct CSLDateTemplateTests {
    func output(_ rule: String, extra: String = "", parts: [CSLValue] = [.number(2024),.number(6),.number(2)]) throws -> String {
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"issued":.object(["date-parts":.array([.array(parts)])])])
        return try CSLTests().style(rule,extra:extra).format(items:[item],citations:[.init(items:[.init(id:"one")])],includeBibliography:false).citations[0].plainText()
    }
    @Test func builtinFormatsAndPartialDates() throws {
        #expect(try output("<date variable=\"issued\" form=\"text\"/>") == "[June 2, 2024]")
        #expect(try output("<date variable=\"issued\" form=\"numeric\"/>") == "[06/02/2024]")
        #expect(try output("<date variable=\"issued\" form=\"text\" date-parts=\"year-month\"/>") == "[June 2024]")
        #expect(try output("<date variable=\"issued\" form=\"numeric\"/>",parts:[.number(2024)]) == "[2024]")
    }
    @Test func localeOrderAndStyleOverrides() throws {
        let locale = "<locale><date form=\"text\" delimiter=\" \"><date-part name=\"day\"/><date-part name=\"month\"/><date-part name=\"year\"/></date></locale>"
        #expect(try output("<date variable=\"issued\" form=\"text\" prefix=\"(\" suffix=\")\"><date-part name=\"year\" form=\"short\"/><date-part name=\"month\" form=\"short\"/></date>",extra:locale) == "[(2 Jun. 24)]")
        #expect(try output("<date variable=\"issued\" form=\"text\" date-parts=\"year\"/>",extra:locale) == "[2024]")
    }
    @Test func localeSpecificityBeatsFileOrder() throws {
        let exact = "<locale xml:lang=\"en-US\"><date form=\"numeric\" delimiter=\"-\"><date-part name=\"year\"/><date-part name=\"month\" form=\"numeric\"/></date></locale>"
        let generic = "<locale><date form=\"numeric\"><date-part name=\"year\"/></date></locale>"
        #expect(try output("<date variable=\"issued\" form=\"numeric\"/>",extra:exact+generic) == "[2024-6]")
    }
    @Test func externalLocaleAndPublicationBackends() throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><date variable=\"issued\" form=\"numeric\"/></layout></citation></style>"
        let locale = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"sv-SE\"><date form=\"numeric\" delimiter=\"-\"><date-part name=\"year\"/><date-part name=\"month\" form=\"numeric-leading-zeros\"/><date-part name=\"day\" form=\"numeric-leading-zeros\"/></date></locale>"
        let style = try CSLStyle(xml:xml,locale:"sv-SE",localeXML:locale)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLTests().items())]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a]."))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains("2024-06-02"))
        }
        let pdf = try NativePDFRenderer().render(document)
        #expect(String(decoding:pdf.layoutJSON,as:UTF8.self).contains("2024-06-02"))
    }
    @Test(arguments:["<date variable=\"issued\" form=\"bogus\"/>","<date variable=\"issued\" form=\"text\"><date-part name=\"month\" suffix=\"!\"/></date>","<date variable=\"issued\" date-parts=\"year\"/>"])
    func malformedCallsFail(_ rule: String) {
        #expect(throws:CSLError.self) { try CSLTests().style(rule) }
    }
}
