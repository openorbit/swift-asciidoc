// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL title case")
struct CSLTitleCaseTests {
    func item(_ title: String, language: String? = nil) throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string("a"),"type":.string("book"),"title":.string(title)]
        if let language { fields["language"] = .string(language) }
        return try .init(fields:fields)
    }
    func output(_ title: String, language: String? = nil, defaultLocale: String? = nil, processorLocale: String? = nil) throws -> String {
        let attr = defaultLocale.map { " default-locale=\"\($0)\"" } ?? ""
        let locale = processorLocale ?? defaultLocale ?? "en-US"
        let style = try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"\(attr)>
        <citation><layout><text variable="title" text-case="title"/></layout></citation>
        </style>
        """,locale:processorLocale,localeXML:locale.hasPrefix("en") ? nil : "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(locale)\"/>")
        return try style.format(items:[item(title,language:language)],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText()
    }
    @Test(arguments:[
        ("the rise and fall of iPad: an API for NASA","The Rise and Fall of iPad: An API for NASA"),
        ("THE RISE AND FALL OF THINGS","The Rise and Fall of Things"),
        ("of things and of","Of Things and Of"),
        ("out-of-fashion initiatives: a second story","Out-of-Fashion Initiatives: A Second Story"),
        ("employee pro-environmental behavior","Employee Pro-Environmental Behavior"),
        ("studies according to findings and ahead of practice","Studies according to Findings and ahead of Practice"),
        ("the vis-à-vis comparison","The vis-à-vis Comparison"),
        ("“the history” of science","“The History” of Science"),
        ("the physical\u{00a0}volcanology of things","The Physical\u{00a0}Volcanology of Things"),
        ("an e\u{0301}lan and ßeta study","An Élan and SSeta Study"),
        ("a cat/mouse and self–esteem study","A Cat/Mouse and Self–Esteem Study"),
        ("an A.N. author and iPad","An A.N. Author and iPad"),
        ("","")])
    func englishTitles(_ example: (String,String)) throws {
        #expect(try output(example.0) == example.1)
    }
    @Test(arguments:[(nil as String?,nil as String?,true),("en-GB",nil,true),("de",nil,false),(nil,"fr-FR",false),("en-US","fr-FR",true),("fr","en-US",false),("","en-US",false)])
    func languageAndStyleDefaults(_ example: (String?,String?,Bool)) throws {
        #expect(try output("the history of things",language:example.0,defaultLocale:example.1) == (example.2 ? "The History of Things" : "the history of things"))
    }
    @Test func processorLocaleDoesNotChangeLanguageAssumption() throws {
        #expect(try output("the history of things",processorLocale:"fr-FR") == "The History of Things")
        #expect(try output("the history of things",defaultLocale:"fr-FR",processorLocale:"en-US") == "the history of things")
    }
    @Test func wordsCanCrossSemanticLeavesWithoutLosingFormattingOrLinks() {
        let input: [AdocInline] = [.text("an intr",span:nil),.emphasis([.text("oduction",span:nil)],span:nil),.text(" to ",span:nil),.link(target:"https://example.com/swift",text:[.text("swift",span:nil)],span:nil),.text(" and API",span:nil)]
        let result = CSLTitleCase.apply(input)
        #expect(result.plainText() == "An Introduction to Swift and API")
        #expect(result[1] == input[1])
        #expect(result[3] == .link(target:"https://example.com/swift",text:[.text("Swift",span:nil)],span:nil))
    }
    @Test func scientificAndCodeSpansKeepTheirCase() {
        let result = CSLTitleCase.apply([.text("notes on ",span:nil),.superscript([.text("mRNA",span:nil)],span:nil),.text(" and ",span:nil),.mono([.text("iPad",span:nil)],span:nil),.text(" in biology",span:nil)])
        #expect(result.plainText() == "Notes on mRNA and iPad in Biology")
        #expect(result[1] == .superscript([.text("mRNA",span:nil)],span:nil))
    }
    @Test func titleCaseReachesAllBackendsAndKeepsOwnAffixesLiteral() throws {
        let rule = "<text variable=\"title\" text-case=\"title\" font-style=\"italic\" prefix=\"the \" suffix=\" and\"/>"
        let style = try CSLTests().style(rule,bibliography:rule)
        let items = try [item("history of science")]
        let result = try style.format(items:items,citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[the History of Science and]")
        #expect(result.bibliography[0].body.plainText() == "the History of Science and")
        #expect(result.bibliography[0].body.contains { if case .emphasis = $0 { return true }; return false })
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"History of Science").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("History of Science"))
    }
}
