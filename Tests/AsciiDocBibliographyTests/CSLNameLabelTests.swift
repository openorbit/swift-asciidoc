// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL name labels")
struct CSLNameLabelTests {
    func item(_ names: [String:CSLValue]) throws -> CSLItem {
        try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string("A work")].merging(names,uniquingKeysWith: { _,new in new }))
    }
    func people(_ families: [String]) -> CSLValue { .array(families.map { .object(["family":.string($0)]) }) }
    func citation(_ rule: String, names: [String:CSLValue], extra: String = "") throws -> [AdocInline] {
        let style = try CSLTests().style(rule,extra:extra)
        return try style.format(items:[item(names)],citations:[.init(items:[.init(id:"one")])],includeBibliography:false).citations[0]
    }

    @Test(arguments:[("",2,"editors"),("contextual",1,"editor"),("always",1,"editors"),("never",2,"editor")])
    func labelsUseTheParentVariableAndRequestedPlurality(_ options: (String,Int,String)) throws {
        let (plural,count,expected) = options
        let rendered = try citation("<names variable=\"editor\"><name form=\"short\"/><label prefix=\" (\" suffix=\")\" \(plural.isEmpty ? "" : "plural=\"\(plural)\"")/></names>",names:["editor":people(Array(["Gray","Chen"].prefix(count)))])
        #expect(rendered.plainText().hasSuffix("(\(expected))]"))
    }
    @Test func labelsUseOriginalCountAfterEtAlAndTreatCorporateAuthorsAsOneName() throws {
        let rule = "<names variable=\"editor\"><name form=\"short\" et-al-min=\"2\" et-al-use-first=\"1\"/><label prefix=\" (\" suffix=\")\"/></names>"
        #expect(try citation(rule,names:["editor":people(["Gray","Chen","Park"])]).plainText() == "[Gray et al. (editors)]")
        #expect(try citation(rule,names:["editor":.array([.object(["literal":.string("Standards & Research Group")])])]).plainText() == "[Standards & Research Group (editor)]")
    }
    @Test func labelPositionAndFormattingStaySeparateFromTheNames() throws {
        let rendered = try citation("<names variable=\"editor\"><label form=\"verb\" text-case=\"capitalize-first\" suffix=\" \" font-style=\"italic\"/><name form=\"short\"/></names>",names:["editor":people(["Gray"])])
        #expect(rendered.plainText() == "[Edited by Gray]")
        let html = HtmlInlineRenderer().render(rendered,context:.init())
        #expect(html == "[<em>Edited by</em> Gray]")
        #expect(try citation("<names variable=\"editor\"><name suffix=\" \"/><label form=\"short\" strip-periods=\"true\"/></names>",names:["editor":people(["Gray","Chen"])]).plainText() == "[Gray, Chen eds]")
    }
    @Test func shorthandSubstituteInheritsLabelRulesAndUsesItsOwnRole() throws {
        let rule = "<names variable=\"author\"><name form=\"short\"/><label form=\"short\" prefix=\" (\" suffix=\")\"/><substitute><names variable=\"editor\"/></substitute></names>"
        #expect(try citation(rule,names:["editor":people(["Gray","Chen"])]).plainText() == "[Gray, Chen (eds.)]")
        #expect(try citation(rule,names:["author":people(["Park"]),"editor":people(["Gray"])]).plainText() == "[Park]")
        #expect(try citation(rule,names:[:]).isEmpty)
    }
    @Test func explicitSubstituteRulesOverrideTheParentLabel() throws {
        let rule = "<names variable=\"author\"><name form=\"short\"/><label form=\"long\" prefix=\" (\" suffix=\")\"/><substitute><names variable=\"translator\"><name/><label form=\"verb-short\" prefix=\", \"/></names></substitute></names>"
        #expect(try citation(rule,names:["translator":people(["Gray"])]).plainText() == "[Gray, trans. by]")
    }
    @Test func labelTermsFollowFormFallbackAndMissingTermsHaveNoAffixes() throws {
        let locale = "<locale><terms><term name=\"editor\" form=\"verb\">compiled by</term><term name=\"editor\" form=\"verb-short\"></term><term name=\"custom-role\">curator</term></terms></locale>"
        let rule = "<names variable=\"custom-role\"><label form=\"verb-short\" suffix=\" \"/><name/></names>"
        #expect(try citation(rule,names:["custom-role":people(["Gray"])],extra:locale).plainText() == "[curator Gray]")
        #expect(try citation("<names variable=\"composer\"><name/><label prefix=\" (\" suffix=\")\"/></names>",names:["composer":people(["Gray"])]).plainText() == "[Gray]")
        #expect(try citation("<names variable=\"editor\"><name/><label form=\"verb-short\" prefix=\" (\" suffix=\")\"/></names>",names:["editor":people(["Gray"])],extra:locale).plainText() == "[Gray]") // An explicit empty term stops fallback.
    }
    @Test(arguments:["<label/>","<label variable=\"page\" form=\"verb\"/>","<names variable=\"editor\"><label variable=\"translator\"/></names>","<names variable=\"editor\"><label/><label/></names>","<names variable=\"editor\"><substitute><text variable=\"title\"/></substitute><label/></names>"])
    func invalidLabelContextsStillFail(_ rule: String) {
        #expect(throws:CSLError.self) { try CSLTests().style(rule) }
    }

    @Test func contributorLabelsReachAllPublicationBackends() throws {
        let url = try CSLReferenceTests().resource("csl-contributors","adoc")
        let document = AdocParser().parse(text:try String(contentsOf:url,encoding:.utf8),preprocessorOptions:.init(sourceURL:url),xadOptions:.init(enabled:true))
        let processed = try BibliographyProcessor.prepare(document,sourceURL:url)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:processed)
            #expect(output.contains("Gray et al. (eds.)"))
            #expect(output.contains("Lind (trans.)"))
            #expect(output.contains("Standards &amp; Research Group (ed.)"))
            #expect(output.contains("Edited by A. Gray, B. Chen, and C. Park"))
            #expect(output.contains("Translated by D. Lind"))
        }
        let pdf = try NativePDFRenderer().render(processed)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        let bodies = entries.map { entry in
            ((entry["paragraphs"] as? [[String:Any]]) ?? []).map { paragraph in
                ((paragraph["runs"] as? [[String:Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }.joined(separator:" ")
        }
        #expect(bodies == ["Translated by D. Lind. A portable publication guide (2024).",
                           "Edited by A. Gray, B. Chen, and C. Park. Collected studies in document systems (2025).",
                           "Edited by Standards & Research Group. Publication interface requirements (2026)."])
    }
}
