// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Built-in English CSL locator and number labels")
struct CSLEnglishLabelTests {
    func style(_ rule: String, extra: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>")
    }
    func output(_ rule: String, value: String = "3", label: String = "page", fields: [String:CSLValue] = [:], extra: String = "") throws -> String {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book")].merging(fields,uniquingKeysWith:{ _,new in new }))
        return try style(rule,extra:extra).format(items:[item],citations:[.init(items:[.init(id:"a",locator:value,label:label)])],linkCitations:false).citations[0].plainText()
    }
    @Test(arguments:[
        ("book","bk.","bks."),("chapter","chap.","chaps."),("column","col.","cols."),
        ("figure","fig.","figs."),("folio","fol.","fols."),("issue","no.","nos."),
        ("line","l.","ll."),("note","n.","nn."),("opus","op.","opp."),
        ("paragraph","para.","paras."),("part","pt.","pts."),("section","sec.","secs."),
        ("sub-verbo","s.v.","s.vv."),("verse","v.","vv.")
    ])
    func locatorIdentifiersAndRangesSelectSingularAndPlural(_ example: (String,String,String)) throws {
        let rule = #"<label variable="locator" form="short" suffix=" "/><text variable="locator"/>"#
        #expect(try output(rule,label:example.0) == example.1+" 3")
        #expect(try output(rule,value:"3–5",label:example.0) == example.2+" 3–5")
    }
    @Test(arguments:[("chapter","c.","cc."),("paragraph","¶","¶¶"),("section","§","§§"),("folio","fol.","fols.")])
    func symbolLabelsRespectPluralityAndFallBackToShort(_ example: (String,String,String)) throws {
        let rule = #"<label variable="locator" form="symbol"/>"#
        #expect(try output(rule,label:example.0) == example.1)
        #expect(try output(rule,value:"3, 5",label:example.0) == example.2)
        #expect(try output(#"<label variable="locator" form="symbol" plural="always"/>"#,label:example.0) == example.2)
    }
    @Test(arguments:[("chapter-number","chapter","chapters","chap.","chaps."),("collection-number","number","numbers","no.","nos."),("edition","edition","editions","ed.","eds."),("number","number","numbers","no.","nos."),("version","version","versions","v.","v.")])
    func numericMetadataLabelsUseTheSameContextualRules(_ example: (String,String,String,String,String)) throws {
        for (form,singular,plural) in [("long",example.1,example.2),("short",example.3,example.4)] {
            let rule = "<label variable=\"\(example.0)\" form=\"\(form)\"/>"
            #expect(try output(rule,fields:[example.0:.string("3")]) == singular)
            #expect(try output(rule,fields:[example.0:.string("3, 5")]) == plural)
            #expect(try output(rule,fields:[:]).isEmpty)
        }
        #expect(try output(#"<text term="opus" plural="true"/>"#) == "opera")
        #expect(try output(#"<text term="sub-verbo" plural="true"/>"#) == "sub verbis")
    }
    @Test func localeOverridesAndExplicitEmptyTermsStillWin() throws {
        let locale = #"<locale><terms><term name="figure" form="short"><single>Fig</single><multiple>Figs</multiple></term><term name="section" form="symbol"></term><term name="accessed">consulted</term></terms></locale>"#
        #expect(try output(#"<label variable="locator" form="short"/>"#,value:"1–2",label:"figure",extra:locale) == "Figs")
        #expect(try output(#"<label variable="locator" form="symbol" prefix="[" suffix="]"/>"#,label:"section",extra:locale).isEmpty)
        #expect(try output(#"<text term="accessed" text-case="capitalize-first"/>"#,extra:locale) == "Consulted")
        #expect(throws:CSLError.self) { try output(#"<text term="unrecognized-term"/>"#) }
    }
    @Test func accessedDatesAndLocatorSymbolsReachAllThreeBackends() throws {
        let rule = #"<group delimiter=" | "><group delimiter=" "><text term="accessed" text-case="capitalize-first" suffix=":"/><date variable="accessed" form="text"/></group><label variable="section" form="symbol"/></group>"#
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"section":.string("3–5"),"accessed":.object(["date-parts":.array([.array([.number(2026),.number(12),.number(17)])])])])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style(rule))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Accessed: December 17, 2026 | §§"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("Accessed: December 17, 2026 | §§"))
    }
}
