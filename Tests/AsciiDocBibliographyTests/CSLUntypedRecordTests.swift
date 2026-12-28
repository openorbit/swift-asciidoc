// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Explicit compatibility for untyped CSL records")
struct CSLUntypedRecordTests {
    func fields(raw: Bool = false) -> [String:CSLValue] {
        ["id":.string("a"),"title":.string("Known"),"issued":.object(raw ? ["raw":.string("1998-04-10")] : ["date-parts":.array([.array([.number(1998),.number(4),.number(10)])])])]
    }
    @Test func strictImportsRemainStrictAndCompatibilityRoundTripsWithoutAType() throws {
        let fields = fields()
        let strictItem = CSLItem.init(fields:)
        let strictSource = CSLSource.init(name:data:)
        #expect(throws:CSLError.self) { try strictItem(fields) }
        let item = try CSLItem(fields:fields,validation:.allowMissingType)
        #expect(item.type.isEmpty && item["type"] == nil && item.fields == fields)
        let data = try JSONEncoder().encode([item])
        #expect(throws:CSLError.self) { try strictSource("strict",data) }
        #expect(try CSLSource(name:"legacy",data:data,validation:.allowMissingType).items == [item])
        let decoder = JSONDecoder()
        decoder.userInfo[CSLItem.validationUserInfoKey] = CSLItem.Validation.allowMissingType
        #expect(try decoder.decode([CSLItem].self,from:data) == [item])
        #expect(try JSONDecoder().decode([[String:CSLValue]].self,from:data)[0]["type"] == nil)
    }
    @Test func malformedPresentTypesIDsAndNameShapesStayRejected() throws {
        for value in [CSLValue.null,.bool(false),.number(1),.string(""),.array([])] {
            var invalid = fields(); invalid["type"] = value
            #expect(throws:CSLError.self) { try CSLItem(fields:invalid,validation:.allowMissingType) }
        }
        for field in ["id","author","categories"] {
            var invalid = fields(); invalid[field] = field == "id" ? .string("") : .string("invalid")
            #expect(throws:CSLError.self) { try CSLItem(fields:invalid,validation:.allowMissingType) }
        }
    }
    @Test(arguments:[false,true])
    func untypedStructuredAndRawDatesRenderAllSixLocalizedForms(_ raw: Bool) throws {
        let source = try CSLItem(fields:fields(raw:raw),validation:.allowMissingType), original = source.fields
        let formats = ["text","numeric"].flatMap { form in ["year-month-day","year-month","year"].map { "<date variable=\"issued\" form=\"\(form)\" date-parts=\"\($0)\"/>" } }.joined()
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><group delimiter=\"&#xA;\">\(formats)</group></layout></citation></style>")
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "April 10, 1998\nApril 1998\n1998\n04/10/1998\n04/1998\n1998")
        #expect(source.fields == original)
    }
    @Test func missingTypeDoesNotMatchARealTypeOrBecomeAPopulatedVariable() throws {
        let rule = #"<choose><if type="book"><text value="invented"/></if><else><text value="untyped"/></else></choose><choose><if variable="type"><text value=" bad"/></if><else><text value=" absent"/></else></choose>"#
        let source = try CSLItem(fields:fields(),validation:.allowMissingType)
        #expect(try CSLEnglishLabelTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "untyped absent")
    }
    @Test func untypedDatesReachEveryPublicationBackend() throws {
        let source = try CSLItem(fields:fields(raw:true),validation:.allowMissingType)
        let selected = try CSLEnglishLabelTests().style(#"<date variable="issued" form="text"/>"#)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("April 10, 1998"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("April 10, 1998"))
        #expect(source["type"] == nil && source["issued"]?.object?["date-parts"] == nil)
    }
}
