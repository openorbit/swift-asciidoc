// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Gender fallback in CSL four-term ordinals")
struct CSLLegacyOrdinalGenderTests {
    let terms = #"<term name="ordinal-01" gender-form="feminine">F1</term><term name="ordinal-01" gender-form="masculine">M1</term><term name="ordinal-01">N1</term><term name="ordinal-02">N2</term><term name="ordinal-03">N3</term><term name="ordinal-04" gender-form="feminine">F4</term><term name="ordinal-04">N4</term>"#
    func locale(_ terms: String? = nil, extra: String = "") -> String {
        "<locale>\(extra)<terms><term name=\"edition\" gender=\"masculine\">edition</term><term name=\"volume\" gender=\"feminine\">volume</term>\(terms ?? self.terms)</terms></locale>"
    }
    func number(_ number: String, variable: String = "edition", form: String = "ordinal", extra: String? = nil) throws -> String {
        let rule = "<number variable=\"\(variable)\" form=\"\(form)\"/>"
        return try CSLEnglishLabelTests().output(rule,fields:[variable:.string(number)],extra:extra ?? locale())
    }

    @Test func suffixSelectionUsesTargetGenderBeforeNeuterIndependentOfTermOrder() throws {
        for (variable,one,teen) in [("edition","M1","N4"),("volume","F1","F4"),("number","N1","N4")] {
            for value in ["1","21","101"] { #expect(try number(value,variable:variable) == value+one) }
            for value in ["0","4","11","12","13","111"] { #expect(try number(value,variable:variable) == value+teen) }
            #expect(try number("2",variable:variable) == "2N2")
            #expect(try number("3",variable:variable) == "3N3")
        }
        let reversed = #"<term name="ordinal-01">N1</term><term name="ordinal-01" gender-form="masculine">M1</term><term name="ordinal-01" gender-form="feminine">F1</term><term name="ordinal-02">N2</term><term name="ordinal-03">N3</term><term name="ordinal-04">N4</term>"#
        #expect(try number("1",extra:locale(reversed)) == "1M1")
        #expect(try number("1",variable:"volume",extra:locale(reversed)) == "1F1")
    }

    @Test func missingOrEmptyVariantsDoNotSelectAnotherGendersSuffix() throws {
        let missing = #"<term name="ordinal-01">N1</term><term name="ordinal-02" gender-form="feminine">F2</term><term name="ordinal-03">N3</term><term name="ordinal-04">N4</term>"#
        #expect(try number("1",variable:"volume",extra:locale(missing)) == "1N1")
        #expect(try number("2",extra:locale(missing)) == "2")
        #expect(try number("2",variable:"number",extra:locale(missing)) == "2")
        #expect(try number("2",variable:"volume",extra:locale(missing)) == "2F2")
        let empty = #"<term name="ordinal-01">N1</term><term name="ordinal-01" gender-form="feminine"/><term name="ordinal-02">N2</term><term name="ordinal-03">N3</term><term name="ordinal-04">N4</term>"#
        #expect(try number("1",variable:"volume",extra:locale(empty)) == "1")
        #expect(try number("1",extra:locale(empty)) == "1N1")
    }

    @Test func ordinalDaysAndLongOrdinalFallbackUseTheSameGenderRules() throws {
        for (gender,suffix) in [("masculine","M1"),("feminine","F1")] {
            let extra = "<locale><terms>\(terms)<term name=\"month-06\" gender=\"\(gender)\">June</term></terms></locale>"
            #expect(try CSLOrdinalTests().output(1,locale:extra) == "[June 1\(suffix), 2024]")
        }
        #expect(try CSLOrdinalTests().output(1,locale:locale()) == "[June 1N1, 2024]")
        let limited = locale(extra:#"<style-options limit-day-ordinals-to-day-1="true"/>"#)
        #expect(try CSLOrdinalTests().output(21,locale:limited) == "[June 21, 2024]")
        #expect(try number("21",form:"long-ordinal",extra:limited) == "21M1")
        #expect(try number("11",form:"long-ordinal") == "11N4")
    }

    @Test func genderedSuffixesKeepRichFontsAndReachEveryPublicationBackend() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"edition":.string("<b>21</b>")]), original = source.fields
        let selected = try CSLEnglishLabelTests().style(#"<number variable="edition" form="ordinal"/>"#,extra:locale())
        let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<strong>21M1</strong>")
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("21M1"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("21M1"))
        #expect(source.fields == original)
    }
}
