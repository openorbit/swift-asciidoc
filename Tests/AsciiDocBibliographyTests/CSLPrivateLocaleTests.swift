// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import AsciiDocBibliography

@Suite("Explicit private-use locale fallback")
struct CSLPrivateLocaleTests {
    func style(_ locale: String, extra: String = "", external: String? = nil, enabled: Bool = true) throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" default-locale=\"\(locale)\">\(extra)<citation><layout><text term=\"editor\"/></layout></citation></style>",localeXML:external,inputOptions:enabled ? .privateLocaleFallback : [])
    }
    func text(_ style: CSLStyle) throws -> String {
        try CSLLanguageLocaleTests().output(style).citations[0].plainText()
    }
    @Test func knownBasesAreResolvedWhileTheEntireTagIsRetained() throws {
        for (locale,term) in [("en-US-x-sort-ja-alalc97","editor"),("EN-us-X-a-X-b","editor"),("de-CH-x-local","Herausgeber"),("fr-CA-x-local","directeur scientifique")] {
            let value = try style(locale)
            #expect(value.locale == locale)
            #expect(try text(value) == term)
            #expect(throws:CSLError.self) { try style(locale,enabled:false) }
        }
    }
    @Test func inlineSpecificityAndExplicitSourcesRetainPrecedence() throws {
        let extra = #"<locale><terms><term name="editor">generic</term></terms></locale><locale xml:lang="en"><terms><term name="editor">language</term></terms></locale><locale xml:lang="en-US"><terms><term name="editor">base</term></terms></locale>"#
        #expect(try text(style("en-US-x-local",extra:extra)) == "base")
        #expect(try text(style("en-US-x-local",extra:extra + #"<locale xml:lang="EN-us-X-local"><terms><term name="editor">exact</term></terms></locale>"#)) == "exact")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="en-US-x-local"><terms><term name="editor">external</term></terms></locale>"#
        #expect(try text(style("en-US-x-local",external:external)) == "external")
        #expect(throws:CSLError.self) { try style("de-CH-x-local",external:external) }
    }
    @Test func malformedAndUnknownPrivateBasesAreRejected() throws {
        for tag in ["en-US-x","en-US-x-","en-US-x-toooolong","en-US-x-é","en-US-x_a","en-Latn-US-x-a","zz-ZZ-x-a","x-a"] {
            #expect(throws:CSLError.self) { try style(tag) }
        }
    }
}
