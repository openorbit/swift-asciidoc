// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Native bibliography label URI links")
struct CSLLabelLinkTests {
    func layout(_ label: [AdocInline]) throws -> (PageLayout,Data) {
        let document = try CSLRichLabelTests().rawDocument(label)
        let result = try NativePDFRenderer().render(document)
        return (try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON),result.data)
    }
    @Test(arguments:["https://example.com/reference","http://example.com","mailto:editor@example.com"])
    func labelLinksHaveAnnotationsInTheMeasuredGutter(_ target: String) throws {
        let label: [AdocInline] = [.link(target:target,text:[.strong([.text("REF",span:nil)],span:nil),.superscript([.text("1",span:nil)],span:nil)],span:nil)]
        let (layout,pdf) = try layout(label)
        let line = try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
        let marker = try #require(line.marker)
        let links = layout.links.filter { $0.target.kind == .uri }
        #expect(marker.text == "REF1")
        #expect(links.count == 2)
        #expect(abs(links[0].x-marker.x) < 0.001)
        #expect(abs(links.reduce(0) { $0+$1.width }-marker.width) < 0.001)
        #expect(links.allSatisfy { $0.page == line.page && $0.x+$0.width <= line.x && $0.height > 0 })
        let script = try #require(marker.runs?.last)
        let fonts = try FontCatalog()
        let expectedTop = script.baseline(line.baseline,size:line.size)-fonts[script.style].pdf.ascent(forSize:script.fontSize(line.size))
        #expect(abs(links[1].top-expectedTop) < 0.001)
        #expect(links[1].height < links[0].height)
        #expect(String(decoding:pdf,as:UTF8.self).contains("/URI"))
    }
    @Test func unlinkedPrefixesStayOutsideTheAnnotationAndEmptyLabelsUseTheURI() throws {
        let target = "https://example.com"
        let label: [AdocInline] = [.text("[",span:nil),.link(target:target,text:[.text("REF",span:nil)],span:nil),.text("]",span:nil)]
        let (layout,_) = try layout(label)
        let line = try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
        let marker = try #require(line.marker), link = try #require(layout.links.first { $0.target.kind == .uri })
        #expect(link.text == "REF")
        #expect(link.x > marker.x && link.x+link.width < marker.x+marker.width)
        let (fallback,_) = try self.layout([.link(target:target,text:[],span:nil)])
        #expect(fallback.lines.first { $0.marker != nil }?.marker?.text == target)
    }
    @Test(arguments:["flush","margin"])
    func presentationLabelsKeepOneAnnotationAcrossPagination(_ alignment: String) throws {
        let target = "https://example.com"
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"URL":.string(target),
            "title":.string(Array(repeating:"A long bibliography body",count:100).joined(separator:" "))])
        let original = source.fields
        let style = try CSLRichLabelTests().style(#"<text variable="URL"/>"#,alignment:alignment)
        var document = try CSLBlockLayoutTests().document([source],style:style)
        // Presentation clients can add semantic links to the formatter's label.
        for index in document.blocks.indices {
            guard case .list(var list) = document.blocks[index] else { continue }
            for item in list.items.indices {
                guard var presentation = list.items[item].bibliography else { continue }
                presentation.label = [.link(target:target,text:presentation.label,span:nil)]
                for part in presentation.parts.indices where !presentation.parts[part].label.isEmpty {
                    presentation.parts[part].label = [.link(target:target,text:presentation.parts[part].label,span:nil)]
                }
                list.items[item].bibliography = presentation
            }
            document.blocks[index] = .list(list)
        }
        let geometry = NativePDFPageGeometry(width:440,height:260,left:150,right:30,top:30,bottom:30)
        let result = try NativePDFRenderer(options:.init(pageGeometry:geometry)).render(document)
        let page = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        let lines = page.lines.filter { $0.kind == .bibliography }
        let marker = try #require(lines.first?.marker)
        let links = page.links.filter { $0.target.kind == .uri }
        #expect(Set(lines.map(\.page)).count > 1)
        #expect(lines.filter { $0.marker != nil }.count == 1)
        #expect(links.count == 1)
        let link = try #require(links.first)
        #expect(abs(link.x-marker.x) < 0.001 && abs(link.width-marker.width) < 0.001)
        #expect(source.fields == original)
    }
    @Test func unsupportedTargetsAndNestedLinksStillFail() throws {
        for target in ["#missing","relative.pdf","javascript:alert(1)","https://example.com\n"] {
            #expect(throws:NativePDFError.self) { try layout([.link(target:target,text:[.text("REF",span:nil)],span:nil)]) }
        }
        let nested: [AdocInline] = [.link(target:"https://example.com",text:[.link(target:"https://example.org",text:[.text("REF",span:nil)],span:nil)],span:nil)]
        #expect(throws:NativePDFError.self) { try layout(nested) }
    }
}
