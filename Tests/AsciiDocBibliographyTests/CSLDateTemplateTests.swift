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
    @Test(arguments:[false,true]) func externalLocaleAndPublicationBackends(_ range: Bool) throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><date variable=\"issued\" form=\"numeric\"/></layout></citation></style>"
        let locale = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"sv-SE\"><date form=\"numeric\" delimiter=\"-\"><date-part name=\"year\"/><date-part name=\"month\" form=\"numeric-leading-zeros\"/><date-part name=\"day\" form=\"numeric-leading-zeros\"/></date></locale>"
        let style = try CSLStyle(xml:xml,locale:"sv-SE",localeXML:locale)
        var items = try CSLTests().items()
        if range {
            var fields = items[0].fields
            fields["issued"] = .object(["date-parts":.array([.array([.number(2024),.number(6),.number(2)]),.array([.number(2024),.number(6),.number(5)])])])
            items[0] = try CSLItem(fields:fields)
        }
        let expected = range ? "2024-06-02–05" : "2024-06-02"
        let processor = BibliographyProcessor(catalog:try .init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a]."))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains(expected))
        }
        let pdf = try NativePDFRenderer().render(document)
        #expect(String(decoding:pdf.layoutJSON,as:UTF8.self).contains(expected))
    }
    @Test(arguments:[([2024,6,2],[2024,6,5],"June 2–5, 2024"),([2024,6,2],[2024,7,5],"June 2–July 5, 2024"),([2024,6,2],[2025,7,5],"June 2, 2024–July 5, 2025"),([2024,6,2],[2024,6,2],"June 2, 2024")])
    func compactRanges(_ example: ([Int],[Int],String)) throws {
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"issued":.object(["date-parts":.array([example.0,example.1].map { .array($0.map { .number(Decimal($0)) }) })])])
        let style = try CSLTests().style("<date variable=\"issued\" form=\"text\"/>")
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"one")])],includeBibliography:false)
        #expect(result.citations[0].plainText() == "["+example.2+"]")
    }
    @Test func explicitOrderAndCustomRangeDelimiters() throws {
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"issued":.object(["date-parts":.array([.array([.number(2024),.number(6),.number(2)]),.array([.number(2024),.number(6),.number(5)])])])])
        let style = try CSLTests().style("<date variable=\"issued\"><date-part name=\"day\" suffix=\" \" range-delimiter=\" to \"/><date-part name=\"month\" suffix=\" \"/><date-part name=\"year\"/></date>")
        #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"one")])],includeBibliography:false).citations[0].plainText() == "[2 to 5 June 2024]")
    }
    @Test(arguments:["<date variable=\"issued\" form=\"bogus\"/>","<date variable=\"issued\" form=\"text\"><date-part name=\"month\" suffix=\"!\"/></date>","<date variable=\"issued\" date-parts=\"year\"/>"])
    func malformedCallsFail(_ rule: String) {
        #expect(throws:CSLError.self) { try CSLTests().style(rule) }
    }
}
