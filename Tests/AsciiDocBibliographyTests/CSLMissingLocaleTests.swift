// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL missing locale file fallback")
struct CSLMissingLocaleTests {
    let helper = CSLLanguageLocaleTests()

    @Test(arguments:["gx","gx-ZZ","zz","zz-ZZ"])
    func missingFilesUseEnglishUnitsAndRetainTheChosenLocale(_ locale: String) throws {
        let rule = #"<text term="editor"/><date variable="issued" form="text" prefix=" / "/><date variable="issued" form="numeric" prefix=" / "/>"#
        for selected in try [helper.style(rule,language:locale),helper.style(rule,language:"fr",selected:locale)] {
            #expect(selected.locale == locale)
            let result = try helper.output(selected)
            #expect(result.citations[0].plainText() == "editor / June 2, 2024 / 06/02/2024")
            #expect(result.bibliography[0].body.plainText() == result.citations[0].plainText())
        }
    }

    @Test func inlineSpecificityAndEmptyTermsStillOverrideEnglishFallback() throws {
        let extra = #"<locale xml:lang="gx-ZZ"><terms><term name="editor">exact</term><term name="page"/></terms></locale><locale xml:lang="gx"><terms><term name="editor">language</term><term name="translator">language translator</term></terms></locale><locale><terms><term name="editor">generic</term><term name="translator">generic translator</term><term name="and">generic and</term></terms></locale><locale xml:lang="en-US"><terms><term name="editor">unrelated English override</term></terms></locale>"#
        let rule = #"<group delimiter=" / "><text term="editor"/><text term="translator"/><text term="and"/><text term="page"/><text term="volume"/></group>"#
        #expect(try helper.output(helper.style(rule,language:"gx-ZZ",extra:extra)).citations[0].plainText() == "exact / language translator / generic and / volume")
        #expect(try helper.output(helper.style(rule,language:"gx",extra:extra)).citations[0].plainText() == "language / language translator / generic and / page / volume")
    }

    @Test func explicitMissingLocaleXMLReplacesFallbackBeforeStyleOverrides() throws {
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="gx-ZZ"><terms><term name="editor">external</term><term name="page"/></terms></locale>"#
        let rule = #"<group delimiter=" / "><text term="editor"/><text term="translator"/><text term="page" prefix="hidden"/></group>"#
        #expect(try helper.output(helper.style(rule,language:"gx-ZZ",external:external)).citations[0].plainText() == "external / translator")
        let extra = #"<locale xml:lang="gx"><terms><term name="editor">style language</term></terms></locale>"#
        #expect(try helper.output(helper.style(rule,language:"gx-ZZ",extra:extra,external:external)).citations[0].plainText() == "style language / translator")
        #expect(throws:CSLError.self) { try helper.style(rule,language:"gx",external:external) }
    }

    @Test func dateTemplatesAndOptionsRemainIndependentLocalizableUnits() throws {
        let extra = #"<locale xml:lang="gx"><date form="numeric"><date-part name="year"/></date><terms><term name="open-quote">[</term><term name="close-quote">]</term></terms><style-options punctuation-in-quote="false"/></locale>"#
        let rule = #"<date variable="issued" form="numeric"/><date variable="issued" form="text" prefix=" / "/><text variable="title" quotes="true" prefix=" / " suffix="."/>"#
        #expect(try helper.output(helper.style(rule,language:"gx",extra:extra)).citations[0].plainText() == "2024 / June 2, 2024 / [A title].")
    }

    @Test func complexAndMalformedTagsStillRequireAnExplicitLocaleSource() throws {
        for locale in ["","gx_ZZ","gx-zz","gx-ZZZ","fr-Latn-CA","en-US-x-sort-ja-alalc97"," gx","gx\n"] {
            #expect(throws:CSLError.self) { try helper.style(#"<text term="editor"/>"#,language:locale) }
        }
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="gx-x-custom"><terms><term name="editor">explicit</term></terms></locale>"#
        #expect(try helper.output(helper.style(#"<text term="editor"/>"#,language:"gx-x-custom",external:external)).citations[0].plainText() == "explicit")
    }

    @Test func fallbackNamesAndTermsReachSessionsAndEveryPublicationBackend() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"editor":.array([.object(["given":.string("John"),"family":.string("Doe")])]),"translator":.array([.object(["given":.string("Jane"),"family":.string("roe")])])])
        let original = item.fields
        let extra = #"<locale xml:lang="gx"><terms><term name="editor">edxitor</term></terms></locale>"#
        let rule = #"<group delimiter=" + "><names variable="editor"><name/><label prefix=" (" suffix=")"/></names><names variable="translator"><name/><label prefix=" (" suffix=")"/></names></group>"#
        let selected = try helper.style(rule,language:"gx",extra:extra)
        var session = try CSLCitationSession(style:selected,items:[item],linkCitations:false)
        let update = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(update.result.citations[0].plainText() == "John Doe (edxitor) + Jane roe (translator)")
        let document = try CSLBlockLayoutTests().document([item],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("John Doe (edxitor)") && output.contains("Jane roe (translator)"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("John Doe (edxitor)") && layout.contains("Jane roe (translator)"))
        #expect(item.fields == original)
    }
}
