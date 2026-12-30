// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL underline decoration")
struct CSLUnderlineTests {
    func html(_ nodes: [AdocInline]) -> String { HtmlInlineRenderer().render(nodes,context:.init()) }
    func output(_ rule: String, extra: String = "") throws -> CSLResult {
        try CSLTests().style(rule,bibliography:rule,extra:extra).format(
            items:[CSLInputMarkupTests().item("normal")],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    let rule = #"<group text-decoration="underline"><text value="before"/><text variable="title" text-decoration="none"/><text value="after"/></group>"#
    @Test func resetsEndTheAncestorLineAndThenRestoreIt() throws {
        let result = try output(rule)
        #expect(html(result.citations[0]) == #"[<span style="text-decoration:underline;">before</span>normal<span style="text-decoration:underline;">after</span>]"#)
        #expect(DocBookInlineRenderer().render(result.bibliography[0].body,context:.init()) == #"<emphasis role="underline">before</emphasis>normal<emphasis role="underline">after</emphasis>"#)
        #expect(LatexInlineRenderer().render(result.bibliography[0].body,context:.init()) == #"\uline{before}normal\uline{after}"#)
        let runs = try SemanticFlow.runs(result.bibliography[0].body,style:.regular)
        #expect(runs.map(\.underline) == [true,nil,true])
        #expect(runs.map(\.text) == ["before","normal","after"])
    }
    @Test func nestedResetsCanReenableUnderlineAcrossFontAndScriptScopes() throws {
        let nested = #"<group text-decoration="underline" font-style="italic"><text value="A"/><group text-decoration="none" font-weight="bold"><text value="B"/><text value="C" text-decoration="underline" vertical-align="sub"/></group><text value="D"/></group>"#
        let nodes = try output(nested).bibliography[0].body
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        #expect(runs.map(\.underline) == [true,nil,true,true])
        #expect(runs.map(\.style) == [.italic,.boldItalic,.boldItalic,.italic])
        #expect(runs[2].script == .subscript)
        #expect(html(nodes).contains(#"<sub><span style="text-decoration:underline;">C</span></sub>"#))
    }
    @Test func affixesKeepTheirExistingScopeAndLayoutAffixesAreDecorated() throws {
        let nodes = try output(#"<text value="body" text-decoration="underline" prefix="(" suffix=")"/>"#).bibliography[0].body
        #expect(html(nodes) == #"(<span style="text-decoration:underline;">body</span>)"#)
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout text-decoration="underline" prefix="[" suffix="]"><text value="A"/><text value="B" text-decoration="none"/></layout></citation></style>"#)
        let result = try style.format(items:[CSLInputMarkupTests().item("normal")],citations:[.init(items:[.init(id:"a")])])
        let runs = try SemanticFlow.runs(result.citations[0],style:.regular)
        #expect(runs.filter { $0.underline == true }.map(\.text).joined() == "[A]")
        #expect(runs.filter { $0.underline != true }.map(\.text).joined() == "B")
    }
    @Test func plainResetIsANoOpAndInvalidDecorationIsRejected() throws {
        #expect(try output(#"<text variable="title" text-decoration="none"/>"#).bibliography[0].body == [.text("normal",span:nil)])
        #expect(throws:CSLError.self) { try CSLTests().style(#"<text variable="title" text-decoration="line-through"/>"#) }
    }
    @Test(arguments:[
        #"<names variable="author" text-decoration="underline"><name text-decoration="none"><name-part name="family" text-decoration="underline"/></name><et-al text-decoration="underline"/><label text-decoration="underline"/></names>"#,
        #"<date variable="issued" text-decoration="underline"><date-part name="year" text-decoration="none"/></date>"#,
        #"<number variable="volume" text-decoration="underline"/>"#])
    func formattingIsAcceptedOnOtherCSLRenderingElements(_ rule: String) throws {
        let original = try CSLTests().items()[0]
        let source = try CSLItem(fields:original.fields.merging(["volume":.number(7)],uniquingKeysWith:{ _,new in new }))
        let result = try CSLTests().style(rule,bibliography:rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let runs = try SemanticFlow.runs(result.bibliography[0].body,style:.regular)
        if rule.hasPrefix("<names") {
            #expect(runs.contains { $0.text == "Smith" && $0.underline == true })
            #expect(runs.contains { $0.text.contains("Ada") && $0.underline == nil })
        } else if rule.hasPrefix("<date") {
            #expect(result.bibliography[0].body.plainText() == "2024")
            #expect(runs.allSatisfy { $0.underline == nil })
        } else {
            #expect(runs.first?.text == "7" && runs.first?.underline == true)
        }
    }
    @Test func semanticProjectionPreservesLinksCodeTogglesAndIndependentNoteBodies() throws {
        let source: [AdocInline] = [.styled([
            .link(target:"https://example.com",text:[.text("A",span:nil),.styled([.text("B",span:nil)],style:.init(underline:.toggle),span:nil)],span:nil),
            .mono([.text("code",span:nil)],span:nil),
            .footnote(content:[.text("note",span:nil)],ref:nil,id:1,span:nil)
        ],style:.init(underline:.on),span:nil)]
        let projected = AdocInlineDecoration.resolved(source)
        #expect(AdocInlineDecoration.resolved(projected) == projected)
        #expect(html(source).contains(#"<a href="https://example.com"><span style="text-decoration:underline;">A</span>B</a>"#))
        #expect(LatexInlineRenderer().render(source,context:.init()).contains(#"\texttt{\uline{code}}"#))
        let runs = try SemanticFlow.runs(Array(projected.dropLast()),style:.regular)
        #expect(runs.last?.style == .code && runs.last?.underline == true)
        guard case .styled(let children,_,_) = projected.last,
              case .footnote(let content,_,_,_) = children.first else { Issue.record("Expected decorated note marker"); return }
        #expect(content == [.text("note",span:nil)])
    }
    @Test func underlineMetadataRoundTripsAndOldJSONKeepsItsMeaning() throws {
        let style = AdocInlineStyle(bold:.on,underline:.toggle,verticalAlignment:.baseline)
        let nodes: [AdocInline] = [.styled([.text("text",span:nil)],style:style,span:nil)]
        let decoded = try JSONDecoder().decode(ASGInlines.self,from:JSONEncoder().encode(nodes.toASGInlines()))
        guard case .span(let span) = decoded[0] else { Issue.record("Expected styled ASG span"); return }
        #expect(span.style == style)
        #expect(try JSONDecoder().decode(AdocInlineStyle.self,from:Data(#"{"bold":"on"}"#.utf8)).underline == nil)
        #expect(try JSONDecoder().decode(StyledRun.self,from:Data(#"{"text":"old","style":"regular"}"#.utf8)).underline == nil)
        #expect(AdocInlineAlignment.resolved(nodes).contains { if case .styled(_,let value,_) = $0 { value.underline == .toggle } else { false } })
    }
    @Test func hyphenationWrappingAndRunMergingPreserveDecorationWithoutChangingWidths() throws {
        let fonts = try FontCatalog()
        let hyphenator = try NativePDFHyphenator(language:"test",patterns:"",exceptions:["re-pre-sen-ta-tion"],leftMinimum:1,rightMinimum:1)
        let run = StyledRun(text:"a representation end",style:.regular,underline:true)
        let width = fonts[.regular].pdf.width(of:"a re-",size:12)+0.01
        let lines = try LineBreaker(fonts:fonts).detailed([run],size:12,width:width,hyphenator:hyphenator)
        #expect(lines.contains { $0.hyphenated })
        #expect(lines.flatMap(\.runs).allSatisfy { $0.underline == true })
        #expect(lines.allSatisfy { fonts.width($0.runs,size:12) <= width+0.001 })
        var plain = run; plain.underline = nil
        #expect(fonts.width(run,size:12) == fonts.width(plain,size:12))
        #expect(LineBreaker.merged([.init(text:"A",style:.regular,underline:true)],[.init(text:"B",style:.regular)]).count == 2)
    }
    @Test(arguments:["flush","margin"])
    func labelsAndStructuredBodiesReachEveryPublicationBackend(_ alignment: String) throws {
        let style = try CSLTests().style(rule,bibliography:#"<text value="1" text-decoration="underline"/>"# + rule + #"<text value="Annotation" display="block" text-decoration="underline"/>"#,bibOptions:"second-field-align=\"\(alignment)\"")
        let source = try CSLInputMarkupTests().item("normal"), original = source.fields
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let expected = backend == .html5 ? #"<span style="text-decoration:underline;">1</span>"# : backend == .docbook5 ? #"<emphasis role="underline">1</emphasis>"# : #"\uline{1}"#
            #expect(output.contains(expected))
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:pdf.layoutJSON)
        let line = try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
        #expect(line.marker?.runs?.first?.underline == true)
        #expect(line.runs.first { $0.text.contains("normal") }?.underline == nil)
        #expect(layout.lines.contains { $0.runs.contains { $0.text == "Annotation" && $0.underline == true } })
        #expect(source.fields == original)
    }
    @Test func scriptAndEquationUnderlineBoundsAreIncludedInRowHeight() throws {
        let fonts = try FontCatalog()
        let nodes: [AdocInline] = [.styled([
            .subscript([.text("abc",span:nil)],span:nil),
            .math(kind:.latex,body:#"\frac{a}{b}"#,display:false,span:nil)
        ],style:.init(underline:.on),span:nil)]
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        let row = TextRowMetrics(runs,size:12,leading:12,fonts:fonts)
        for run in runs {
            let rule = try #require(fonts.underline(run,size:12))
            #expect(row.baseline+run.baseline(0,size:12)+rule.offset+rule.thickness/2 <= row.height+0.001)
            if let equation = run.equation { #expect(rule.offset > fonts.equation(equation,size:12).descent) }
        }
    }
}
