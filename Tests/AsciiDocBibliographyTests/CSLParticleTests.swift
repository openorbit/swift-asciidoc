// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL structured name particles")
struct CSLParticleTests {
    func style(_ mode: String?, form: String = "long", inverted: Bool = true, macroSort: Bool = false) throws -> CSLStyle {
        let rule = "<names variable=\"author\"><name form=\"\(form)\" \(inverted ? "name-as-sort-order=\"all\"" : "")/></names>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(mode.map { "demote-non-dropping-particle=\"\($0)\"" } ?? "")><macro name=\"names\">\(rule)</macro><citation><layout><text macro=\"names\"/></layout></citation><bibliography><sort><key \(macroSort ? "macro=\"names\"" : "variable=\"author\"")/></sort><layout><text macro=\"names\"/></layout></bibliography></style>")
    }
    func item(_ id: String = "one", family: String = "Gogh", given: String = "Vincent", particle: String = "van", dropping: String = "", suffix: String = "") throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"author":.array([.object(["family":.string(family),"given":.string(given),"non-dropping-particle":.string(particle),"dropping-particle":.string(dropping),"suffix":.string(suffix)])])])
    }
    @Test(arguments:[("never","van Gogh, Vincent, III"),("sort-only","van Gogh, Vincent, III"),("display-and-sort","Gogh, Vincent van, III")])
    func invertedDisplay(_ example: (String,String)) throws {
        let result = try style(example.0).format(items:[item(suffix:"III")],citations:[.init(items:[.init(id:"one")])])
        #expect(result.citations[0].plainText() == example.1)
    }
    @Test func defaultNaturalShortAndDroppingParticles() throws {
        let person = try item()
        #expect(try style(nil).format(items:[person],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Gogh, Vincent van")
        #expect(try style(nil,inverted:false).format(items:[person],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Vincent van Gogh")
        #expect(try style(nil,form:"short").format(items:[person],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "van Gogh")
        let dropping = try item(family:"Beethoven",given:"Ludwig",particle:"",dropping:"von")
        #expect(try style("never").format(items:[dropping],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Beethoven, Ludwig von")
        #expect(try style(nil,form:"short").format(items:[dropping],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Beethoven")
    }
    @Test(arguments:[false,true])
    func displayAndSortPoliciesAreIndependent(_ macro: Bool) throws {
        let items = try [item("g"),item("s",family:"Smith",given:"Amy",particle:""),item("a",family:"Adams",given:"Zoe",particle:"")]
        for mode in ["never","sort-only","display-and-sort"] {
            let result = try style(mode,macroSort:macro).format(items:items,citations:[],includeUncited:true)
            #expect(result.bibliography.map(\.id) == (mode == "never" ? ["a","s","g"] : ["a","g","s"]))
        }
    }
    @Test func particlePunctuationDoesNotAcquireExtraSpaces() throws {
        for (particle,family,given,expected) in [("al-","Hakim","Tawfiq","Tawfiq al-Hakim"),("d’","Alembert","Jean","Jean d’Alembert")] {
            #expect(try style(nil,inverted:false).format(items:[item(family:family,given:given,particle:particle)],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == expected)
        }
    }
    @Test func explicitShortMacroSortDoesNotIntroduceGivenNameTieBreakers() throws {
        let result = try style("sort-only",form:"short",macroSort:true).format(items:[item("z",given:"Zoe"),item("a",given:"Amy")],citations:[],includeUncited:true)
        #expect(result.bibliography.map(\.id) == ["z","a"])
    }
    @Test func sortPartsHaveSeparatePrioritiesAndCorporateNamesKeepTheirDisplay() throws {
        let company = try CSLItem(fields:["id":.string("c"),"type":.string("book"),"author":.array([.object(["literal":.string("The Adams Archive")])])])
        let items = try [item("v",given:"Amy"),item("d",given:"Zoe",particle:"de"),item("n",given:"Zoe",particle:""),company]
        let result = try style("sort-only").format(items:items,citations:[],includeUncited:true)
        #expect(result.bibliography.map(\.id) == ["c","n","d","v"])
        #expect(result.bibliography[0].body.plainText() == "The Adams Archive")
    }
    @Test func invalidModeFails() {
        #expect(throws:CSLError.self) { try style("sometimes") }
    }
    @Test func particlesReachAllBackends() throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style("display-and-sort"))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[one]\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("Gogh, Vincent van"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gogh, Vincent van"))
    }
}
