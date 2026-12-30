// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL number formatting")
struct CSLNumberTests {
    func item(_ value: String) throws -> CSLItem {
        try .init(fields:["id":.string("a"),"type":.string("book"),"edition":.string(value)])
    }
    func output(_ value: String, form: String = "numeric", extra: String = "", variable: String = "edition") throws -> String {
        let style = try CSLTests().style("<number variable=\"\(variable)\" form=\"\(form)\"/>",extra:extra)
        return try style.format(items:[item(value)],citations:[.init(items:[.init(id:"a",locator:value)])]).citations[0].plainText()
    }
    @Test(arguments:[("numeric","2, 3 & 4–5"),("ordinal","2nd, 3rd & 4th–5th"),("long-ordinal","second, third & fourth–fifth"),("roman","ii, iii & iv–v")])
    func listsAndRanges(_ example: (String,String)) throws {
        #expect(try output("2 ,3&4 - 5",form:example.0) == "[\(example.1)]")
    }
    @Test(arguments:[("1","first"),("9","ninth"),("10","tenth"),("11","11th"),("42","42nd"),("101","101st")])
    func longOrdinalsAndFallback(_ example: (String,String)) throws {
        #expect(try output(example.0,form:"long-ordinal") == "[\(example.1)]")
    }
    @Test(arguments:[("4","iv"),("9","ix"),("49","xlix"),("1999","mcmxcix"),("3999","mmmcmxcix"),("4000","4000"),("0","0"),("99999999999999999999999","99999999999999999999999")])
    func romanBoundaries(_ example: (String,String)) throws {
        #expect(try output(example.0,form:"roman") == "[\(example.1)]")
    }
    @Test func affixedNumbersAndNonnumericValuesStayLiteral() throws {
        #expect(try output("D2,2b & L2d-3",form:"ordinal") == "[D2, 2b & L2d–3rd]")
        #expect(try output("2E",form:"roman") == "[2E]")
        for value in ["Special edition","2nd edition","2 E","1.5","1e3","2,,3"] {
            #expect(try output(value,form:"long-ordinal") == "[\(value)]")
        }
        #expect(try output("01790") == "[01790]")
        #expect(try output("2 - 4",variable:"locator") == "[2–4]")
    }
    @Test(arguments:[("2nd",true),("D2, 2b & L2d",true),("2 - 4",true),("01790",true),("2nd edition",false),("2 E",false),("1e3",false),("NaN",false),("",false)])
    func numericConditionSharesGrammar(_ example: (String,Bool)) throws {
        let style = try CSLTests().style("<choose><if is-numeric=\"edition\"><text value=\"yes\"/></if><else><text value=\"no\"/></else></choose>")
        let result = try style.format(items:[item(example.0)],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == (example.1 ? "[yes]" : "[no]"))
    }
    @Test func genderAndLocaleInheritanceAndDayOption() throws {
        let locale = "<locale><style-options limit-day-ordinals-to-day-1=\"true\"/><terms><term name=\"edition\" gender=\"feminine\">edition</term><term name=\"ordinal\">e</term><term name=\"ordinal-01\" gender-form=\"feminine\" match=\"whole-number\">re</term><term name=\"long-ordinal-01\" gender-form=\"feminine\">première</term><term name=\"long-ordinal-02\">deuxième</term></terms></locale>"
        #expect(try output("1",form:"ordinal",extra:locale) == "[1re]")
        #expect(try output("2",form:"ordinal",extra:locale) == "[2e]")
        #expect(try output("21",form:"ordinal",extra:locale) == "[21e]")
        #expect(try output("1",form:"long-ordinal",extra:locale) == "[première]")
        #expect(try output("2",form:"long-ordinal",extra:locale) == "[deuxième]")
        #expect(try output("11",form:"long-ordinal",extra:locale) == "[11e]")
    }
    @Test func formattingReachesAllBackendsAndBibliography() throws {
        let rule = "<number variable=\"edition\" form=\"roman\" text-case=\"uppercase\" font-style=\"italic\"/>"
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item("42")])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"XLII").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("XLII"))
    }
    @Test func numberMacrosSortNumerically() throws {
        let style = try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text">
        <macro name="edition"><number variable="edition" form="long-ordinal"/></macro>
        <citation><sort><key macro="edition"/></sort><layout delimiter=", "><text macro="edition"/></layout></citation>
        </style>
        """)
        let items = try [CSLItem(fields:["id":.string("a"),"type":.string("book"),"edition":.number(9)]),CSLItem(fields:["id":.string("b"),"type":.string("book"),"edition":.number(2)])]
        let result = try style.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])])
        #expect(result.citations[0].plainText() == "second, ninth")
    }
    @Test func unknownFormsAndInvalidLongOrdinalTermsFail() {
        #expect(throws:CSLError.self) { try CSLTests().style("<number variable=\"edition\" form=\"words\"/>") }
        #expect(throws:CSLError.self) { try CSLTests().style(extra:"<locale><terms><term name=\"long-ordinal-11\">eleventh</term></terms></locale>") }
    }
}
