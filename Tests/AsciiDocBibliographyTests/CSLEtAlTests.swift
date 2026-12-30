// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL name-list abbreviation")
struct CSLEtAlTests {
    func item(_ count: Int) throws -> CSLItem {
        try CSLItem(fields:["id":.string("one"),"type":.string("book"),"author":.array(Array(["Gray","Chen","Park","Lind","Smith"].prefix(count)).map { .object(["family":.string($0),"given":.string("Ada")]) })])
    }
    func style(_ options: String = "", name: String = "form=\"short\"", extra: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" et-al-min=\"3\" et-al-use-first=\"2\" \(options)><citation><layout><names variable=\"author\"><name \(name)/>\(extra)</names></layout></citation></style>")
    }
    func format(_ style: CSLStyle, count: Int = 5) throws -> [AdocInline] {
        try style.format(items:[item(count)],citations:[.init(items:[.init(id:"one")])]).citations[0]
    }
    @Test(arguments:[("contextual","Gray, Chen, et al."),("always","Gray, Chen, et al."),("never","Gray, Chen et al.")])
    func inheritedDelimiterModes(_ example: (String,String)) throws {
        #expect(try format(style("delimiter-precedes-et-al=\"\(example.0)\"")).plainText() == example.1)
    }
    @Test func invertedNameDelimitersAndLocalOverride() throws {
        let local = "form=\"long\" name-as-sort-order=\"first\" et-al-use-first=\"1\" delimiter-precedes-et-al=\"after-inverted-name\""
        #expect(try format(style(name:local)).plainText() == "Gray, Ada, et al.")
        #expect(try format(style(name:local.replacingOccurrences(of:"1\" delimiter",with:"2\" delimiter"))).plainText() == "Gray, Ada, Ada Chen et al.")
        #expect(try format(style(name:"form=\"short\" et-al-use-first=\"1\" delimiter-precedes-et-al=\"always\"")).plainText() == "Gray, et al.")
    }
    @Test func ellipsisRetainsTheLastNameWithoutDuplicatingIt() throws {
        #expect(try format(style("et-al-use-last=\"true\"")).plainText() == "Gray, Chen, … Smith")
        #expect(try format(style("et-al-use-last=\"true\""),count:3).plainText() == "Gray, Chen, Park")
        #expect(try format(style(),count:2).plainText() == "Gray, Chen")
    }
    @Test func styledTermsAreIndependentOfNameFormatting() throws {
        let result = try format(style(name:"form=\"short\" font-weight=\"bold\"",extra:"<et-al font-style=\"italic\"/>"))
        #expect(HtmlInlineRenderer().render(result,context:.init()) == "<strong>Gray, Chen</strong>, <em>et al.</em>")
        #expect(try format(style(extra:"<et-al term=\"and others\"/>")).plainText() == "Gray, Chen, and others")
    }
    @Test(arguments:["et-al-use-last=\"yes\"","delimiter-precedes-et-al=\"bogus\""])
    func malformedRulesFail(_ option: String) {
        #expect(throws:CSLError.self) { try style(option) }
    }
    @Test(arguments:["term=\"unknown\"","display=\"left-margin\""])
    func unsupportedTermRulesFailEvenWhenUnused(_ attribute: String) {
        #expect(throws:CSLError.self) { try style("et-al-use-last=\"true\"",extra:"<et-al \(attribute)/>") }
    }
    @Test(arguments:[false,true]) func lastAuthorAndStyledTermsReachAllBackends(_ useLast: Bool) throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item(5)])]),contexts:[.init(style:style(useLast ? "et-al-use-last=\"true\"" : "",extra:"<et-al font-style=\"italic\"/>"))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains("Gray, Chen, "))
            if useLast { #expect(result.contains("… Smith")) }
            else { #expect(result.contains("<em>et al.</em>") || result.contains("<emphasis>et al.</emphasis>")) }
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(useLast ? "… Smith" : "et al."))
    }
}
