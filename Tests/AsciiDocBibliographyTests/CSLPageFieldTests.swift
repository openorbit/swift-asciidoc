// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL page fields and contextual numeric labels")
struct CSLPageFieldTests {
    func item(_ fields: [String:CSLValue], id: String = "a") throws -> CSLItem {
        try .init(fields:fields.merging(["id":.string(id),"type":.string("book")]) { _,required in required })
    }
    func output(_ fields: [String:CSLValue], rule: String = "<text variable=\"page-first\"/>", extra: String = "", locator: String? = nil, label: String = "page") throws -> String {
        try CSLTests().style(rule,extra:extra).format(items:[item(fields)],citations:[.init(items:[.init(id:"a",locator:locator,label:label)])]).citations[0].plainText()
    }
    @Test(arguments:[("112-128","112"),("112 – 128","112"),("S18-S32","S18"),("xiv–xx","xiv"),("8, 12 & 16","8"),("8 and 12","8"),(" 0012 ","0012"),("3-B","3-B"),("Front-cover","Front-cover"),("327\\-30","327\\-30"),("<i>112–128</i>","112")])
    func firstPageComesFromTheVisiblePageRange(_ example: (String,String)) throws {
        #expect(try output(["page":.string(example.0)]) == "[\(example.1)]")
    }
    @Test func derivedPageTakesPrecedenceWithoutChangingSourceMetadata() throws {
        let fields: [String:CSLValue] = ["page":.string("21–34"),"page-first":.string("999"),"page-first-short":.string("wrong")]
        #expect(try output(fields,rule:"<text variable=\"page-first\" form=\"short\"/>") == "[21]")
        #expect(try output(fields,rule:"<number variable=\"page-first\" form=\"ordinal\"/>") == "[21st]")
        #expect(try output(fields,rule:"<number variable=\"page-first\" form=\"roman\"/>") == "[xxi]")
        let source = try item(fields)
        _ = try CSLTests().style("<text variable=\"page-first\"/>").format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(source["page-first"] == .string("999"))
        #expect(try output(["page-first":.string("73")]) == "[73]")
    }
    @Test func derivedLiteralTextIsNotParsedOrDecodedAgain() throws {
        let fields: [String:CSLValue] = ["page":.string("&lt;i&gt;12&lt;/i&gt; &amp;amp; appendix")]
        #expect(try output(fields) == "[<i>12</i> &amp; appendix]")
        let result = try CSLTests().style("<text variable=\"page-first\"/>").format(items:[item(fields)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(!result.citations[0].contains { if case .styled = $0 { return true }; return false })
    }
    @Test func computedValuesAreConsistentInConditionsAndDoNotInventTotals() throws {
        let rule = "<choose><if variable=\"page-first\" is-numeric=\"page-first\"><text value=\"numeric\"/></if><else-if variable=\"page-first\"><text value=\"literal\"/></else-if><else><text value=\"missing\"/></else></choose>"
        #expect(try output(["page":.string("23–41")],rule:rule) == "[numeric]")
        #expect(try output(["page":.string("xiv–xx")],rule:rule) == "[literal]")
        #expect(try output(["page-first":.object(["spoof":.string("value")])],rule:rule) == "[missing]")
        #expect(try output(["page":.string("23–41")],rule:"<choose><if variable=\"number-of-pages number-of-volumes\" match=\"any\"><text value=\"invented\"/></if><else><text value=\"missing\"/></else></choose>") == "[missing]")
    }
    @Test(arguments:[("2","page"),("2-4","pages"),("2,4","pages"),("2 & 4","pages"),("2 and 4","pages"),("2, and 4","pages"),("ii–iv","pages"),("S2-S4","pages"),("3-B","page"),("Named-page","page"),("2,,4","page"),("327\\-30","page")])
    func identifiersAndMultiplePagesSelectTheRightLabel(_ example: (String,String)) throws {
        #expect(try output(["page":.string(example.0)],rule:"<label variable=\"page\"/>") == "[\(example.1)]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:example.0) == "[\(example.1)]")
    }
    @Test(arguments:[("0","volume"),("1","volume"),("01","volume"),("1.0","volume"),("1.1","volumes"),("2","volumes"),("0002","volumes"),("9999999999999999999999999999999999999999999999999999999999","volumes"),("several","volume")])
    func quantitiesDifferFromOrdinalVolumeIdentifiers(_ example: (String,String)) throws {
        #expect(try output(["number-of-volumes":.string(example.0)],rule:"<label variable=\"number-of-volumes\"/>") == "[\(example.1)]")
        #expect(try output(["volume":.string("2")],rule:"<label variable=\"volume\"/>") == "[volume]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:"2",label:"volume") == "[volume]")
    }
    @Test func localizedConjunctionsTermFormsAndExplicitOverrides() throws {
        let locale = "<locale><terms><term name=\"and\">et</term><term name=\"number-of-pages\"><single>folio</single><multiple>folios</multiple></term></terms></locale>"
        #expect(try output(["page":.string("12 et 18")],extra:locale) == "[12]")
        #expect(try output(["page":.string("12 et 18")],rule:"<label variable=\"page\"/>",extra:locale) == "[pages]")
        #expect(try output(["page":.string("12, et 18")],rule:"<label variable=\"page\"/>",extra:locale) == "[pages]")
        #expect(try output(["number-of-pages":.number(3)],rule:"<label variable=\"number-of-pages\"/>",extra:locale) == "[folios]")
        #expect(try output(["number-of-pages":.number(3)],rule:"<label variable=\"number-of-pages\" form=\"short\"/>") == "[pp.]")
        #expect(try output(["number-of-volumes":.number(3)],rule:"<label variable=\"number-of-volumes\" form=\"short\"/>") == "[vols.]")
        for flag in ["always","true"] { #expect(try output(["page":.string("2")],rule:"<label variable=\"page\" plural=\"\(flag)\"/>") == "[pages]") }
        for flag in ["never","false"] { #expect(try output(["page":.string("2–4")],rule:"<label variable=\"page\" plural=\"\(flag)\"/>") == "[page]") }
        #expect(try output(["page":.string("  ")],rule:"<label variable=\"page\" plural=\"always\"/>").isEmpty)
        #expect(try output(["page":.string("<i>2 &amp; 4</i>")],rule:"<label variable=\"page\"/>") == "[pages]")
    }
    @Test func emptyLocalizedLabelsSuppressTheirOwnAffixesAndDelimiters() throws {
        let locale = "<locale><terms><term name=\"page\"></term></terms></locale>"
        let rule = #"<group delimiter=" : "><label variable="page" prefix="before " suffix=" after"/><text variable="page-first"/></group>"#
        #expect(try output(["page":.string("22–45")],rule:rule,extra:locale) == "[22]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:"367–368, fig. 3") == "[pages]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:"367, 368, fig. 3") == "[pages]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:"367, fig. 3") == "[page]")
        #expect(try output([:],rule:"<label variable=\"locator\"/>",locator:"ii – iv , fig. 3") == "[pages]")
    }
    @Test func computedFirstPageIsSharedByDirectAndMacroSorting() throws {
        for key in ["variable=\"page-first\"","macro=\"first\""] {
            let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"first\"><text variable=\"page-first\"/></macro><citation><sort><key \(key)/></sort><layout delimiter=\", \"><text variable=\"page-first\"/></layout></citation></style>")
            let items = try [item(["page":.string("10–12")],id:"a"),item(["page":.string("2–4")],id:"b")]
            #expect(try style.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])]).citations[0].plainText() == "2, 10")
        }
    }
    @Test func fieldsAndLabelsReachCitationsBibliographiesAndEveryBackend() throws {
        let rule = "<group delimiter=\"; \"><group delimiter=\" \"><label variable=\"page-first\"/><text variable=\"page-first\"/></group><group delimiter=\" \"><text variable=\"number-of-volumes\"/><label variable=\"number-of-volumes\"/></group></group>"
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item(["page":.string("112–128"),"number-of-volumes":.number(3)])])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"page 112; 3 volumes").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("page 112; 3 volumes"))
    }
}
