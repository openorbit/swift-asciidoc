// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Explicit historical CSL text casing")
struct CSLHistoricalTextCaseTests {
    func style(form: String = "title", historical: Bool = true, stops: Set<String> = []) throws -> CSLStyle {
        let rule = "<text variable=\"title\" text-case=\"\(form)\"/>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>",inputOptions:historical ? .historicalTextCase : [],additionalTitleStopWords:stops)
    }
    func result(_ title: String, form: String = "title", historical: Bool = true, stops: Set<String> = [], language: String? = nil) throws -> CSLResult {
        var fields: [String:CSLValue] = ["id":.string("a"),"type":.string("book"),"title":.string(title)]
        fields["language"] = language.map(CSLValue.string)
        let source = try CSLItem(fields:fields), original = source.fields
        let result = try style(form:form,historical:historical,stops:stops).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source.fields == original)
        return result
    }

    @Test func uppercaseTitlesAndExistingWordCapitalizationRemainIntactOnlyWhenRequested() throws {
        for (source,modern) in [("UK","Uk"),("FOO BAR","Foo Bar"),("OC 1","Oc 1"),("TITLE OF BOOK","Title of Book")] {
            #expect(try result(source).citations[0].plainText() == source)
            #expect(try result(source,historical:false).citations[0].plainText() == modern)
        }
        #expect(try result("Writings on UK people and places").citations[0].plainText() == "Writings on UK People and Places")
        #expect(try result("one. for all").citations[0].plainText() == "One. for All")
    }

    @Test func singleLetterSuffixesAndLoneGreekSymbolsFollowReferenceWordBoundaries() throws {
        #expect(try result("07-x test").citations[0].plainText() == "07-x Test")
        #expect(try result("07-x test",historical:false).citations[0].plainText() == "07-X Test")
        #expect(try result("saline solution of β-carotine").citations[0].plainText() == "Saline Solution of β-Carotine")
        #expect(try result("saline solution of β-carotine",historical:false).citations[0].plainText() == "Saline Solution of Β-Carotine")
        #expect(try result("βcarotine").citations[0].plainText() == "Βcarotine")
        #expect(try result("école").citations[0].plainText() == "École")
        #expect(try result("a-new").citations[0].plainText() == "A-New")
    }

    @Test func historicalSentenceCasePreservesTheFirstWordAndProtectedText() throws {
        let source = "This is a Pen that is a <span class='nocase'>Smith</span> Pencil"
        #expect(try result(source,form:"sentence").citations[0].plainText() == "This is a pen that is a Smith pencil")
        #expect(try result(source,form:"sentence",historical:false).citations[0].plainText() == "This is a Pen that is a Smith Pencil")
        #expect(try result("iPhone OWNER",form:"sentence").citations[0].plainText() == "IPhone owner")
        #expect(try result("THIS IS A PEN",form:"sentence").citations[0].plainText() == "THIS is a pen")
        #expect(try result("THIS IS A PEN",form:"sentence",historical:false).citations[0].plainText() == "This is a pen")
    }

    @Test func additionalStopWordsAreCallerDataWithRichAndLanguageScopes() throws {
        #expect(try result("an about up life").citations[0].plainText() == "An About up Life")
        #expect(try result("an about up life",stops:["ABOUT"]).citations[0].plainText() == "An about up Life")
        #expect(try result("an adventure in deep space exploration",historical:false,stops:["deep space"]).citations[0].plainText() == "An Adventure in deep space Exploration")
        let output = try result("the sto<i>ry</i> about <b>time</b>",stops:["about"])
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "The Sto<em>ry</em> about <strong>Time</strong>")
        #expect(try result("an about life",stops:["about"],language:"fr").citations[0].plainText() == "an about life")
        #expect(try style(stops:["ABOUT"]).additionalTitleStopWords == ["about"])
        #expect(try style().additionalTitleStopWords.isEmpty)
    }

    @Test func sessionsAndAllPublicationBackendsHonorExplicitCasingConfiguration() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("UK about life")]), original = source.fields
        let style = try style(stops:["about"])
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "UK about Life")
        #expect(added.result.bibliography[0].body.plainText() == "UK about Life")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("UK about Life"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("UK about Life"))
        #expect(source.fields == original)
    }
}
