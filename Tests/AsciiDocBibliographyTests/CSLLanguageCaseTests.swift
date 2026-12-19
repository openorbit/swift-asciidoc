// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL language-aware casing")
struct CSLLanguageCaseTests {
    func style(_ form: String, locale: String = "en-US") throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text">
        <citation><layout><text variable="title" text-case="\(form)"/></layout></citation>
        <bibliography><layout><text variable="title" text-case="\(form)"/></layout></bibliography>
        </style>
        """,locale:locale,localeXML:locale == "en-US" ? nil : "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(locale)\"/>")
    }
    func output(_ text: String, form: String, language: String? = "tr", locale: String = "en-US") throws -> CSLResult {
        try style(form,locale:locale).format(items:[CSLTitleCaseTests().item(text,language:language)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[("uppercase","iki ılık","İKİ ILIK"),("lowercase","İKİ ILIK","iki ılık"),("capitalize-first","iki ılık","İki ılık"),("capitalize-all","iki ılık","İki Ilık"),("sentence","İKİ ILIK","İki ılık")])
    func explicitFormsUseItemLanguage(_ example: (String,String,String)) throws {
        let result = try output(example.1,form:example.0)
        #expect(result.citations[0].plainText() == example.2)
        #expect(result.bibliography[0].body.plainText() == example.2)
    }
    @Test func selectedLocaleIsFallbackAndItemLanguageOverridesIt() throws {
        for language: String? in [nil, ""] {
            #expect(try output("iki",form:"uppercase",language:language,locale:"tr").citations[0].plainText() == "İKİ")
        }
        #expect(try output("iki",form:"uppercase",language:"en",locale:"tr").citations[0].plainText() == "IKI")
        #expect(try output("iki",form:"uppercase",language:"original-one hello").citations[0].plainText() == "IKI")
        #expect(try output("iki çalışma",form:"title").citations[0].plainText() == "iki çalışma")
    }
    @Test func nestedCasingRetainsProtectedOffsetsAfterExpansion() throws {
        let style = try CSLTests().style(#"<group text-case="lowercase"><text variable="title" text-case="uppercase"/></group>"#)
        let item = try CSLTitleCaseTests().item("ß <span class='nocase'>iİ</span> iki",language:"tr")
        let result = try style.format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "[ss iİ iki]")
        #expect(item["title"]?.string == "ß <span class='nocase'>iİ</span> iki")
    }
    @Test func semanticWordCasingKeepsScientificCodeAndCombiningStyles() {
        let nodes: [AdocInline] = [.text("iki ",span:nil),.mono([.text("iRNA",span:nil)],span:nil),.superscript([.text("i",span:nil)],span:nil),.text(" e",span:nil),.strong([.text("\u{301}",span:nil)],span:nil),.text("lan",span:nil)]
        let result = CSLWordCase.apply(nodes,form:.capitalizeAll,locale:Locale(identifier:"tr"))
        #expect(result.plainText() == "İki iRNAi Élan")
        #expect(result[1] == nodes[1])
        #expect(result[2] == nodes[2])
        #expect(result[4] == nodes[4])
    }
    @Test func allBackendsReceiveTheSameCasedText() throws {
        let item = try CSLTitleCaseTests().item("iki ılık",language:"tr")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style("uppercase"))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"İKİ ILIK").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("İKİ ILIK"))
    }
}
