// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL author and recipient role terms")
struct CSLAuthorRoleTermTests {
    let helper = CSLNameLabelTests()
    let terms = CSLEnglishLabelTests()
    @Test(arguments:["container-author","original-author","reviewed-author"])
    func authorRoleVerbsUseNormalFallbackInNameLabelsAndText(_ role: String) throws {
        let people = helper.people(["Gray","Chen"])
        for form in ["verb","verb-short"] {
            let rule = "<names variable=\"\(role)\"><label form=\"\(form)\" suffix=\" \"/><name and=\"text\"/></names>"
            #expect(try helper.citation(rule,names:[role:people]).plainText() == "[by Gray and Chen]")
            #expect(try terms.output("<text term=\"\(role)\" form=\"\(form)\" plural=\"true\"/>") == "by")
        }
    }
    @Test(arguments:["author","composer","container-author","original-author","recipient","reviewed-author"])
    func nounFormsStayEmptyAndDoNotPrintAffixes(_ role: String) throws {
        for form in ["long","short","symbol"] {
            let rule = "<names variable=\"\(role)\"><name/><label form=\"\(form)\" prefix=\" (\" suffix=\")\"/></names>"
            #expect(try helper.citation(rule,names:[role:helper.people(["Gray"])]).plainText() == "[Gray]")
            #expect(try terms.output("<text term=\"\(role)\" form=\"\(form)\" prefix=\"[\" suffix=\"]\"/>").isEmpty)
        }
        if role == "author" {
            #expect(try terms.output(#"<text term="author" form="verb-short" prefix="[" suffix="]"/>"#).isEmpty)
        }
    }
    @Test(arguments:[("recipient","verb","to"),("recipient","verb-short","to"),("composer","verb","composed by"),("composer","verb-short","comp. by")])
    func recipientAndComposerVerbsKeepTheirOwnForms(_ example: (String,String,String)) throws {
        let (role,form,expected) = example
        let rule = "<names variable=\"\(role)\"><label form=\"\(form)\" suffix=\" \"/><name/></names>"
        #expect(try helper.citation(rule,names:[role:helper.people(["Gray"])]).plainText() == "[\(expected) Gray]")
        #expect(try terms.output("<text term=\"\(role)\" form=\"\(form)\"/>") == expected)
    }
    @Test func localOverridesAndExplicitEmptyFormsRetainTheirPriority() throws {
        let rule = #"<names variable="reviewed-author"><label form="verb-short" suffix=" "/><name/></names>"#
        let people = ["reviewed-author":helper.people(["Gray"])]
        let locale = #"<locale><terms><term name="reviewed-author" form="verb">written by</term></terms></locale>"#
        #expect(try helper.citation(rule,names:people,extra:locale).plainText() == "[written by Gray]")
        let empty = #"<locale><terms><term name="reviewed-author" form="verb-short"/></terms></locale>"#
        #expect(try helper.citation(rule,names:people,extra:empty).plainText() == "[Gray]")
        let nouns = #"<locale><terms><term name="reviewed-author"><single>creator</single><multiple>creators</multiple></term></terms></locale>"#
        let nounRule = #"<names variable="reviewed-author"><name/><label form="short" prefix=" (" suffix=")"/></names>"#
        #expect(try helper.citation(nounRule,names:["reviewed-author":helper.people(["Gray","Chen"])],extra:nouns).plainText() == "[Gray, Chen (creators)]")
    }
    @Test func fallbackNamesUseTheirActualRoleAndKeepLabelFontsSeparate() throws {
        let rule = #"<names variable="author"><label form="verb-short" text-case="capitalize-first" font-style="italic" suffix=" "/><name/><substitute><names variable="reviewed-author"/></substitute></names>"#
        let rendered = try helper.citation(rule,names:["reviewed-author":helper.people(["Gray"])])
        #expect(HtmlInlineRenderer().render(rendered,context:.init()) == "[<em>By</em> Gray]")
        #expect(try helper.citation(rule,names:["author":helper.people(["Chen"]),"reviewed-author":helper.people(["Gray"])]).plainText() == "[Chen]")
        #expect(try helper.citation(rule,names:[:]).isEmpty)
    }
    @Test func reviewOutputPreservesSourceAndReachesAllBackends() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("article-journal"),"title":.string("A Work"),"reviewed-author":.array([.object(["given":.string("Beaver"),"family":.string("Burtle")])])])
        let original = source.fields
        let rule = #"<group delimiter=", "><text variable="title" prefix="Review of "/><names variable="reviewed-author"><label form="verb-short" suffix=" "/><name/></names></group>"#
        let style = try terms.style(rule)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations[0].plainText() == "Review of A Work, by Beaver Burtle")
        #expect(result.bibliography[0].body.plainText() == "Review of A Work, by Beaver Burtle")
        #expect(source.fields == original)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"by Beaver Burtle").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("by Beaver Burtle"))
    }
}
