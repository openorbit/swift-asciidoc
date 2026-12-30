// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL lowercase particles during given-name initialization")
struct CSLInitializedParticleTests {
    func format(_ given: String, mark: String = ". ", initialize: Bool = true, hyphenate: Bool = true, name: String = "", role: String = "author") throws -> CSLResult {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),role:.array([.object(["family":.string("Gray"),"given":.string(given)])])])
        let rule = "<names variable=\"author\"><name initialize-with=\"\(mark)\" initialize=\"\(initialize)\">\(name)</name><substitute><names variable=\"editor\"/></substitute></names>"
        let style = try CSLNameCountTests().style(rule,attributes:"initialize-with-hyphen=\"\(hyphenate)\"")
        return try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[(". ","J. B. de C. M. Gray"),(".","J.B. de C.M. Gray"),("","JB de CM Gray")])
    func particlesStayFullBetweenInitialsWithEveryTerminator(_ example: (String,String)) throws {
        let result = try format("John Bertrand de Cusance Morant",mark:example.0)
        #expect(result.citations[0].plainText() == example.1)
        #expect(result.bibliography[0].body.plainText() == example.1)
        #expect(result.bibliography[0].citation.plainText() == example.1)
    }
    @Test(arguments:[("John van der Peter","J. van der P. Gray"),("John de. Peter","J. de. P. Gray"),("John al-Rahman","J. al-Rahman Gray"),("John d’Angelo","J. d’Angelo Gray"),("John DE Peter","J. D. P. Gray"),("Émile de Édouard","É. de É. Gray")])
    func lowercaseWordsRetainTheirOwnPunctuationAndCase(_ example: (String,String)) throws {
        #expect(try format(example.0).citations[0].plainText() == example.1)
    }
    @Test func lowercaseOnlyNamesRemainFullWithoutInventedLeadingSpace() throws {
        #expect(try format("john peter").citations[0].plainText() == "john peter Gray")
        #expect(try format("j. P.",mark:"").citations[0].plainText() == "j. P Gray")
    }
    @Test func compoundNamesAndInitializeFalseKeepTheirSeparateRules() throws {
        #expect(try format("Jean-luc").citations[0].plainText() == "J. Gray")
        #expect(try format("Jean-Luc").citations[0].plainText() == "J.-L. Gray")
        #expect(try format("Jean-Luc",hyphenate:false).citations[0].plainText() == "J. L. Gray")
        #expect(try format("John al-Rahman",hyphenate:false).citations[0].plainText() == "J. al-Rahman Gray")
        #expect(try format("Jean-luc",initialize:false).citations[0].plainText() == "Jean-luc Gray")
        #expect(try format("John de P",initialize:false).citations[0].plainText() == "John de P. Gray")
        #expect(try format("John de. P",mark:"",initialize:false).citations[0].plainText() == "John de. P Gray")
    }
    @Test func namePartsAndRoleSubstitutionUseTheSameInitialization() throws {
        let result = try format("John de Peter",name:#"<name-part name="given" font-style="italic"/>"#,role:"editor")
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<em>J. de P.</em> Gray")
    }
    @Test func macroSortKeysRetainDistinguishingParticlesWithoutMutatingSource() throws {
        let helper = CSLInitializedSortTests()
        let items = try [helper.item("Alpha",given:"John do Peter"),helper.item("Zulu",given:"John de Peter")]
        let original = items
        let result = try helper.format(items,style:helper.style(extraKeys:#"<key variable="title"/>"#))
        #expect(result.bibliography.map(\.id) == ["Zulu","Alpha"])
        #expect(result.citations[0].plainText() == "Zulu, Alpha")
        #expect(items == original)
    }
    @Test func preservedParticlesReachEveryPublicationBackend() throws {
        let rule = #"<names variable="author"><name initialize-with=". "/></names>"#
        let style = try CSLNameCountTests().style(rule)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["family":.string("Gray"),"given":.string("John de Peter")])])])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("J. de P. Gray"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("J. de P. Gray"))
    }
}
