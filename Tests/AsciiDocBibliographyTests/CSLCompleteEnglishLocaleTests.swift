// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Complete English CSL vocabulary fallback")
struct CSLCompleteEnglishLocaleTests {
    let helper = CSLLanguageLocaleTests()

    @Test(arguments:[
        ("chair","chair","chairs","chair","chaired by","chaired by"),
        ("compiler","compiler","compilers","comp.","compiled by","comp. by"),
        ("curator","curator","curators","cur.","curated by","cur. by"),
        ("host","host","hosts","host","hosted by","hosted by"),
        ("organizer","organizer","organizers","org.","organized by","org. by"),
        ("script-writer","writer","writers","wrtr.","written by","writ. by")
    ])
    func standardRolesProvideNounsPluralsAndVerbForms(_ example: (String,String,String,String,String,String)) throws {
        let rule = "<group delimiter=\" | \"><text term=\"\(example.0)\"/><text term=\"\(example.0)\" plural=\"true\"/><text term=\"\(example.0)\" form=\"short\"/><text term=\"\(example.0)\" form=\"verb\"/><text term=\"\(example.0)\" form=\"verb-short\"/></group>"
        let expected = [example.1,example.2,example.3,example.4,example.5].joined(separator:" | ")
        for locale in ["en","en-US"] {
            let result = try helper.output(helper.style(rule,language:locale))
            #expect(result.citations[0].plainText() == expected)
            #expect(result.bibliography[0].body.plainText() == expected)
        }
    }

    @Test func contextualNameLabelsAndVerbFallbacksUseTheNewVocabulary() throws {
        let people: [CSLValue] = [.object(["given":.string("John"),"family":.string("Doe")]),.object(["given":.string("Jane"),"family":.string("Roe")])]
        for count in [1,2] {
            let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"compiler":.array(Array(people.prefix(count)))])
            let rule = #"<names variable="compiler"><name and="text"/><label prefix=" (" suffix=")"/></names>"#
            let result = try helper.style(rule,language:"en").format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == (count == 1 ? "John Doe (compiler)" : "John Doe and Jane Roe (compilers)"))
            #expect(source["compiler"] == .array(Array(people.prefix(count))))
        }
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"chair":.array([people[0]])])
        let rule = #"<names variable="chair"><label form="verb-short" suffix=" "/><name initialize-with=". "/></names>"#
        #expect(try helper.style(rule,language:"en").format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "chaired by J. Doe")
    }

    @Test func typeAndReferenceVocabularyIsAvailableWithoutMaskingUnknownTerms() throws {
        let rule = #"<group delimiter=" | "><text term="article-journal"/><text term="article-journal" form="short"/><text term="review-of" form="short"/><text term="reference" plural="true"/><text term="forthcoming"/></group>"#
        #expect(try helper.output(helper.style(rule,language:"en")).citations[0].plainText() == "journal article | jour. art. | rev. of | references | forthcoming")
        #expect(throws:CSLError.self) { try helper.output(helper.style(#"<text term="not-a-csl-term"/>"#,language:"en")) }
    }

    @Test func partialLocaleFilesAndInStyleUnitsOverrideTheCompleteFallback() throws {
        let rule = #"<group delimiter=" / "><text term="review-of" form="short"/><text term="chair" form="verb"/></group>"#
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="gx-ZZ"><terms><term name="review-of" form="short">custom review</term></terms></locale>"#
        #expect(try helper.output(helper.style(rule,language:"gx-ZZ",external:external)).citations[0].plainText() == "custom review / chaired by")
        let overrides = #"<locale xml:lang="gx-ZZ"><terms><term name="review-of" form="short"/></terms></locale><locale xml:lang="gx"><terms><term name="chair" form="verb">custom chair</term></terms></locale>"#
        #expect(try helper.output(helper.style(rule,language:"gx-ZZ",extra:overrides,external:external)).citations[0].plainText() == "custom chair")
        let french = external.replacingOccurrences(of:"gx-ZZ",with:"fr-FR")
        #expect(try helper.output(helper.style(rule,language:"fr",external:french)).citations[0].plainText() == "custom review / chaired by")
    }

    @Test func coreSpellingsStayCompatibleAndExplicitUnitsStillTakePrecedence() throws {
        let source = try CSLSeasonTests().item("a",CSLSeasonTests().date([[325,6]]))
        let rule = #"<date variable="issued" delimiter=" "><date-part name="month" form="short"/><date-part name="year"/></date>"#
        let selected = try helper.style(rule,language:"en")
        #expect(try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "Jun. 325AD")
        #expect(try helper.output(helper.style(#"<text term="ad" plural="true"/>"#,language:"en")).citations[0].plainText() == "AD")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="en-US"><terms><term name="month-06" form="short">June</term><term name="ad"> AD</term></terms></locale>"#
        let overridden = try helper.style(rule,language:"en",external:external)
        #expect(try overridden.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "June 325 AD")
        #expect(try helper.output(helper.style(#"<text term="compiler" form="verb"/>"#,language:"en",external:external)).citations[0].plainText() == "compiled by")
    }

    @Test func completeTermsReachSessionsAndEveryBackendWithoutLeakingOverrides() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"compiler":.array([.object(["given":.string("John"),"family":.string("Doe")])])]), original = source.fields
        let rule = #"<names variable="compiler"><label form="verb" suffix=" "/><name initialize-with=". "/></names>"#
        let selected = try helper.style(rule,language:"en")
        let custom = try helper.style(rule,language:"en",extra:#"<locale><terms><term name="compiler" form="verb">CUSTOM</term></terms></locale>"#)
        #expect(try custom.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "CUSTOM J. Doe")
        var session = try CSLCitationSession(style:selected,items:[source],linkCitations:false)
        #expect(try session.update(id:"first",citation:.init(items:[.init(id:"a")])).result.citations[0].plainText() == "compiled by J. Doe")
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("compiled by J. Doe"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("compiled by J. Doe"))
        #expect(source.fields == original)
    }
}
