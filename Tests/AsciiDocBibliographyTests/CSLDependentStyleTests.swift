// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL dependent styles")
struct CSLDependentStyleTests {
    func dependent(_ attributes: String = "", href: String = "https://example.com/styles/parent", metadata: String = "") -> String {
        "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" \(attributes)><info><title>Journal</title><link rel=\"independent-parent\" href=\"\(href)\"/>\(metadata)</info></style>"
    }
    func parent(_ attributes: String = "", citationClass: String = "in-text") -> String {
        """
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="\(citationClass)" \(attributes)>
        <macro name="entry"><text variable="title" text-case="title"/></macro>
        <citation><layout><group delimiter=" "><text macro="entry"/><text term="and"/></group></layout></citation>
        <bibliography hanging-indent="true" line-spacing="2"><layout><text macro="entry"/></layout></bibliography>
        </style>
        """
    }
    func output(_ style: CSLStyle) throws -> CSLResult {
        try style.format(items:[CSLTitleCaseTests().item("the history")],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test func resolvesExactlyOnceAndRetainsParentFormattingAndOptions() throws {
        var requests: [String] = []
        let style = try CSLStyle(xml:dependent("class=\"note\" et-al-min=\"999\" initialize-with-hyphen=\"false\"",href:"../parent.csl"),parentStyleResolver: { uri in
            requests.append(uri)
            return parent()
        })
        #expect(requests == ["../parent.csl"])
        #expect(style.citationClass == .inText && style.hasBibliography && style.hangingIndent)
        #expect(style.lineSpacing == 2)
        let result = try output(style)
        #expect(result.citations[0].plainText() == "The History and")
        #expect(result.bibliography[0].body.plainText() == "The History")
        #expect(try output(style).citations[0] == result.citations[0])
        #expect(requests.count == 1)
    }
    @Test func dependentLocaleOverridesParentAndExplicitLocaleOverridesTermsOnly() throws {
        let child = dependent("default-locale=\"fr-FR\"")
        let inherited = try CSLStyle(xml:child,parentStyleResolver: { _ in parent("default-locale=\"en-US\"") })
        #expect(inherited.locale == "fr-FR")
        #expect(try output(inherited).citations[0].plainText() == "the history et")
        let selected = try CSLStyle(xml:child,locale:"en-US",parentStyleResolver: { _ in parent() })
        #expect(selected.locale == "en-US")
        #expect(try output(selected).citations[0].plainText() == "the history and")
        let fallback = try CSLStyle(xml:dependent(),parentStyleResolver: { _ in parent("default-locale=\"fr-FR\"") })
        #expect(try output(fallback).citations[0].plainText() == "the history et")
        let localized = try CSLStyle(xml:child,localeXML:"<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"fr-FR\"><terms><term name=\"and\">PLUS</term></terms></locale>",parentStyleResolver: { _ in parent() })
        #expect(try output(localized).citations[0].plainText() == "the history PLUS")
    }
    @Test func independentStylesNeverInvokeTheResolver() throws {
        let style = try CSLStyle(xml:parent(),parentStyleResolver: { _ in
            Issue.record("An independent style must not request a parent")
            throw CSLError("Unexpected resolver call")
        })
        #expect(try output(style).citations[0].plainText() == "The History and")
    }
    @Test func missingParentsAndResolverErrorsAreExplicit() throws {
        #expect(throws:CSLError.self) { try CSLStyle(xml:dependent()) }
        enum LookupError: Error { case missing }
        #expect(throws:LookupError.self) { try CSLStyle(xml:dependent(),parentStyleResolver: { _ in throw LookupError.missing }) }
        for invalid in ["<locale/>","<style version=\"1.0\" class=\"in-text\"/>",dependent(),parent().replacingOccurrences(of:"version=\"1.0\"",with:"version=\"2.0\""),parent().replacingOccurrences(of:"text-case=\"title\"",with:"font-weight=\"heavy\""),"<!DOCTYPE style [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><style/>"] {
            var requests = 0
            #expect(throws:CSLError.self) { try CSLStyle(xml:dependent(),parentStyleResolver: { _ in requests += 1; return invalid }) }
            #expect(requests == 1)
        }
    }
    @Test func malformedDependentStylesFailBeforeResolvingAnything() throws {
        for invalid in [
            dependent(href:""),dependent(href:"  "),dependent().replacingOccurrences(of:"href=\"https://example.com/styles/parent\"",with:""),
            dependent(metadata:"<link rel=\"independent-parent\" href=\"other\"/>"),
            dependent(metadata:"<link rel=\"template\" href=\"other\"/>"),
            dependent().replacingOccurrences(of:"</style>",with:"<citation><layout/></citation></style>"),
            dependent().replacingOccurrences(of:"</style>",with:"<locale/></style>"),
            dependent().replacingOccurrences(of:"</style>",with:"<info/></style>"),
            dependent().replacingOccurrences(of:"version=\"1.0\"",with:"version=\"2.0\"")
        ] {
            var requests = 0
            #expect(throws:CSLError.self) { try CSLStyle(xml:invalid,parentStyleResolver: { _ in requests += 1; return parent() }) }
            #expect(requests == 0)
        }
    }
    func withFiles(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        try dependent().write(to:directory.appendingPathComponent("journal.csl"),atomically:true,encoding:.utf8)
        try parent().write(to:directory.appendingPathComponent("parent.csl"),atomically:true,encoding:.utf8)
        try #"[{"id":"a","type":"book","title":"the history"}]"#.write(to:directory.appendingPathComponent("data.json"),atomically:true,encoding:.utf8)
        try body(directory)
    }
    @Test(arguments:[false,true])
    func localDocumentConfigurationReachesEveryPublicationBackend(_ note: Bool) throws {
        try withFiles { directory in
            if note { try parent(citationClass:"note").write(to:directory.appendingPathComponent("parent.csl"),atomically:true,encoding:.utf8) }
            let source = """
            = Journal
            :csl-files: data.json
            :csl-style: journal.csl
            :csl-parent-style: parent.csl

            See cite:[a].

            bibliography::[]
            """
            let parsed = try AdocParser().parse(text:source)
            let document = try BibliographyProcessor.prepare(parsed,sourceURL:directory.appendingPathComponent("sample.adoc"))
            let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            for backend in [Backend.html5,.docbook5,.latex] {
                let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
                #expect(rendered.contains("The History"))
                if note && backend == .html5 { #expect(rendered.contains("footnote")) }
            }
            let result = try NativePDFRenderer().render(document)
            #expect(String(decoding:result.layoutJSON,as:UTF8.self).contains("The History"))
            #expect(parsed.attributes["csl-parent-style"] == "parent.csl")
        }
    }
    @Test func perBibliographyParentOverridesDocumentDefaultAndRejectsRemotePaths() throws {
        try withFiles { directory in
            let source = """
            :csl-files: data.json
            :csl-style: journal.csl
            :csl-parent-style: missing.csl

            See cite:[a].

            bibliography::[parent-style=parent.csl]
            """
            _ = try BibliographyProcessor.prepare(AdocParser().parse(text:source),sourceURL:directory.appendingPathComponent("sample.adoc"))
            let remote = source.replacingOccurrences(of:"parent-style=parent.csl",with:"parent-style=https://example.com/parent.csl")
            #expect(throws:CSLError.self) { try BibliographyProcessor.prepare(AdocParser().parse(text:remote),sourceURL:directory.appendingPathComponent("sample.adoc")) }
            let missing = source.replacingOccurrences(of:"parent-style=parent.csl",with:"parent-style=absent.csl")
            #expect(throws:(any Error).self) { try BibliographyProcessor.prepare(AdocParser().parse(text:missing),sourceURL:directory.appendingPathComponent("sample.adoc")) }
            let independent = source.replacingOccurrences(of:":csl-style: journal.csl",with:":csl-style: parent.csl").replacingOccurrences(of:"parent-style=parent.csl",with:"parent-style=absent.csl")
            _ = try BibliographyProcessor.prepare(AdocParser().parse(text:independent),sourceURL:directory.appendingPathComponent("sample.adoc"))
        }
    }
}
