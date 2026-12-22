// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL initialization and inherited name options")
struct CSLInitializationTests {
    func style(root: String = "", citation: String = "", bibliography: String = "", names: String = "", name: String = "") throws -> CSLStyle {
        let rule = "<names variable=\"author\" \(names)><name \(name)/></names>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(root)><macro name=\"names\">\(rule)</macro><citation \(citation)><layout><text macro=\"names\"/></layout></citation><bibliography \(bibliography)><layout><text macro=\"names\"/></layout></bibliography></style>")
    }
    func item(_ given: String = "Jean-Luc Peter") throws -> CSLItem {
        try CSLItem(fields:["id":.string("one"),"type":.string("book"),"author":.array([.object(["given":.string(given),"family":.string("Doe")])])])
    }
    func format(_ style: CSLStyle, given: String = "Jean-Luc Peter") throws -> CSLResult {
        try style.format(items:[item(given)],citations:[.init(items:[.init(id:"one")])])
    }
    @Test(arguments:[(".","J.-L.P. Doe"),(". ","J.-L. P. Doe"),("","J-LP Doe")])
    func initializationUsesTheSpecifiedTerminator(_ example: (String,String)) throws {
        #expect(try format(style(root:"initialize-with=\"\(example.0)\"")).citations[0].plainText() == example.1)
    }
    @Test func hyphensAndInitializeFalse() throws {
        #expect(try format(style(root:"initialize-with=\". \" initialize-with-hyphen=\"false\"")).citations[0].plainText() == "J. L. P. Doe")
        #expect(try format(style(root:"initialize-with=\".\" initialize=\"false\""),given:"James T Kirk").citations[0].plainText() == "James T. Kirk Doe")
        #expect(try format(style(root:"initialize-with=\".\" initialize=\"false\""),given:"M.E").citations[0].plainText() == "M.E. Doe")
    }
    @Test(arguments:[(".","Ph.M.E. Doe"),(". ","Ph. M. E. Doe"),("","PhME Doe")])
    func periodMarkedInitialGroupsKeepTheirLetters(_ example: (String,String)) throws {
        for initialize in ["true","false"] {
            #expect(try format(style(root:"initialize-with=\"\(example.0)\" initialize=\"\(initialize)\""),given:"Ph. M.E.").citations[0].plainText() == example.1)
        }
        #expect(try format(style(root:"initialize-with=\".\""),given:"ME.").citations[0].plainText() == "ME. Doe")
    }
    @Test func eachLowerLevelOverridesOnlyItsOwnOptions() throws {
        let style = try style(root:"initialize-with=\". \" name-as-sort-order=\"all\"",citation:"initialize-with=\"\"",bibliography:"initialize=\"false\"",names:"sort-separator=\": \"")
        let result = try format(style)
        #expect(result.citations[0].plainText() == "Doe: J-LP")
        #expect(result.bibliography[0].body.plainText() == "Doe: Jean-Luc Peter")
        #expect(try format(self.style(root:"initialize-with=\". \"",citation:"initialize-with=\"\"",name:"initialize-with=\".\"")).citations[0].plainText() == "J.-L.P. Doe")
    }
    @Test func formAndDelimiterAliasesHaveTheirOwnScopes() throws {
        let s = try style(root:"name-form=\"short\" name-delimiter=\"; \"",names:"delimiter=\" / \"")
        var fields = try item().fields
        fields["author"] = .array([.object(["family":.string("Doe"),"given":.string("Jane")]),.object(["family":.string("Roe"),"given":.string("John")])])
        #expect(try s.format(items:[CSLItem(fields:fields)],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Doe; Roe")
    }
    @Test(arguments:["initialize=\"yes\"","initialize-with-hyphen=\"yes\"","name-form=\"unknown\""])
    func malformedOptionsFail(_ option: String) {
        #expect(throws:CSLError.self) { try style(root:option) }
    }
    @Test func inheritedOptionsReachAllPublicationBackends() throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style(root:"initialize-with=\". \""))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one]\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("J.-L. P. Doe"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("J.-L. P. Doe"))
    }
}
