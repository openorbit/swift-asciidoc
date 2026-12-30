// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Built-in English CSL date and interviewer term forms")
struct CSLEnglishTermFormTests {
    let helper = CSLEnglishLabelTests()
    @Test(arguments:[("long","no date"),("short","n.d."),("symbol","n.d."),("verb","no date"),("verb-short","no date")])
    func noDateFormsFollowTheirOwnFallbackPaths(_ example: (String,String)) throws {
        #expect(try helper.output("<text term=\"no date\" form=\"\(example.0)\"/>") == example.1)
    }
    @Test func noDateFormsSupportIndependentOverridesCasingAndPeriodStripping() throws {
        let locale = #"<locale><terms><term name="no date">undated</term></terms></locale>"#
        let rule = #"<group delimiter=" | "><text term="no date" text-case="capitalize-first"/><text term="no date" form="short" text-case="uppercase" strip-periods="true"/></group>"#
        #expect(try helper.output(rule) == "No date | ND")
        #expect(try helper.output(rule,extra:locale) == "Undated | ND")
        let empty = #"<locale><terms><term name="no date" form="short"></term></terms></locale>"#
        #expect(try helper.output(#"<text term="no date" form="short" prefix="[" suffix="]"/>"#,extra:empty).isEmpty)
        #expect(try helper.output(#"<text term="no date" prefix="[" suffix="]"/>"#,extra:empty) == "[no date]")
    }
    @Test(arguments:["verb","verb-short"])
    func interviewerVerbsAppearAsTermsAndRoleLabels(_ form: String) throws {
        #expect(try helper.output("<text term=\"interviewer\" form=\"\(form)\"/>") == "interview by")
        let people = CSLNameLabelTests().people(["Gray","Chen"])
        let rule = "<names variable=\"interviewer\"><label form=\"\(form)\" text-case=\"capitalize-first\" suffix=\" \"/><name and=\"text\"/></names>"
        #expect(try helper.output(rule,fields:["interviewer":people]) == "Interview by Gray and Chen")
    }
    @Test func emptyInterviewerNounSuppressesAffixesAndStopsExplicitTermFallback() throws {
        #expect(try helper.output(#"<text term="interviewer" prefix="[" suffix="]"/>"#).isEmpty)
        let rule = #"<names variable="interviewer"><name/><label prefix=" (" suffix=")"/></names>"#
        #expect(try helper.output(rule,fields:["interviewer":CSLNameLabelTests().people(["Gray"])]) == "Gray")
        let substitute = #"<names variable="author"><substitute><text term="interviewer"/><text value="BAD"/></substitute></names>"#
        #expect(try helper.output(substitute).isEmpty)
        let macro = #"<macro name="blank"><text term="interviewer"/></macro>"#
        let wrapped = #"<names variable="author"><substitute><text macro="blank"/><text value="fallback"/></substitute></names>"#
        #expect(try helper.output(wrapped,extra:macro) == "fallback")
        #expect(throws:CSLError.self) { try helper.output(#"<text term="unrecognized-role" form="verb"/>"#) }
    }
    @Test func interviewerOverridesRemainFormSpecificAndCanBeEmpty() throws {
        let locale = #"<locale><terms><term name="interviewer"><single>questioner</single><multiple>questioners</multiple></term><term name="interviewer" form="verb"></term></terms></locale>"#
        #expect(try helper.output(#"<text term="interviewer" plural="true"/>"#,extra:locale) == "questioners")
        #expect(try helper.output(#"<text term="interviewer" form="verb-short" prefix="BAD"/>"#,extra:locale).isEmpty)
        let nounOnly = #"<locale><terms><term name="interviewer">questioner</term></terms></locale>"#
        #expect(try helper.output(#"<text term="interviewer" form="verb"/>"#,extra:nounOnly) == "interview by")
    }
    @Test func correctedEnglishTermsReachEveryPublicationBackend() throws {
        let rule = #"<group delimiter=" | "><text term="no date"/><text term="no date" form="short"/><names variable="interviewer"><label form="verb" suffix=" "/><name/></names></group>"#
        let style = try helper.style(rule)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"interviewer":CSLNameLabelTests().people(["Gray"])])
        let original = item
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("no date | n.d. | interview by Gray"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("no date | n.d. | interview by Gray"))
        #expect(item == original)
    }
}
