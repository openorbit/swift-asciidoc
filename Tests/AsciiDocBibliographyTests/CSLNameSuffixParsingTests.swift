// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL legacy personal-name suffix input")
struct CSLNameSuffixParsingTests {
    let helper = CSLNameParsingTests()
    func person(_ given: String, extra: [String:CSLValue] = [:]) -> [String:CSLValue] {
        ["family":.string("Doe"),"given":.string(given)].merging(extra) { _, value in value }
    }
    @Test(arguments:[("John, III","John Doe III"),("John,! Jr.","John Doe, Jr.")])
    func legacySuffixesRenderAfterTheSurnameWithoutChangingInput(_ example: (String,String)) throws {
        let source = person(example.0), original = source
        let result = try helper.output(source,options:"")
        #expect(result.citations[0].plainText() == "["+example.1+"]")
        #expect(result.bibliography[0].body.plainText() == example.1)
        #expect(source == original)
    }
    @Test func initializationShortFormsAndFamilyAffixesUseDerivedSuffixes() throws {
        let source = person("John Edward,! Jr.")
        #expect(try helper.output(source,options:#"initialize-with=". ""#).citations[0].plainText() == "[J. E. Doe, Jr.]")
        #expect(try helper.output(source,options:#"form="short""#).citations[0].plainText() == "[Doe]")
        #expect(try helper.output(source,options:"",parts:#"<name-part name="family" prefix="(" suffix=")" font-style="italic"/>"#).citations[0].plainText() == "[John Edward (Doe, Jr.)]")
    }
    @Test func explicitSuffixAndCommaPolicyRemainAuthoritative() throws {
        let source = person("John, III",extra:["suffix":.string("IV")])
        #expect(CSLNameParts.parsed(source) == source)
        let empty = person("John, III",extra:["suffix":.string("")])
        #expect(CSLNameParts.parsed(empty) == empty)
        #expect(try helper.output(person("John,! Jr.",extra:["comma-suffix":.bool(false)]),options:"").citations[0].plainText() == "[John Doe Jr.]")
        #expect(try helper.output(person("John, III",extra:["comma-suffix":.bool(true)]),options:"").citations[0].plainText() == "[John Doe, III]")
    }
    @Test(arguments:[CSLValue.bool(false),.number(0),.string("false"),.string("0")])
    func parsingOptOutLeavesEncodedGivenTextAlone(_ flag: CSLValue) throws {
        let source = person("John,! Jr.",extra:["parse-names":flag])
        #expect(CSLNameParts.parsed(source) == source)
        #expect(try helper.output(source,options:"").citations[0].plainText() == "[John,! Jr. Doe]")
    }
    @Test func ambiguousQuotedMarkedUpAndGivenOnlyInputsStayLiteral() {
        for given in ["John,",", III","John,!","John, III, PhD","\"John, Joseph\"","“John, Joseph”","<i>John</i>, III"] {
            let source = person(given)
            #expect(CSLNameParts.parsed(source) == source)
        }
        let institution: [String:CSLValue] = ["literal":.string("Doe, John, III"),"parse-names":.bool(true)]
        #expect(CSLNameParts.parsed(institution) == institution)
        let givenOnly: [String:CSLValue] = ["given":.string("John, III")]
        #expect(CSLNameParts.parsed(givenOnly) == givenOnly)
    }
    @Test func suffixRescueComposesWithOptInParticleInference() throws {
        let source: [String:CSLValue] = ["family":.string("van Vale"),"given":.string("Ada de, III"),"parse-names":.bool(true)]
        let parsed = CSLNameParts.parsed(source)
        #expect(parsed["family"] == .string("Vale"))
        #expect(parsed["given"] == .string("Ada"))
        #expect(parsed["non-dropping-particle"] == .string("van"))
        #expect(parsed["dropping-particle"] == .string("de"))
        #expect(parsed["suffix"] == .string("III"))
        #expect(try helper.output(source).citations[0].plainText() == "[Vale, Ada de van, III]")
    }
    @Test func sortingAndRepeatIdentityMatchStructuredSuffixes() throws {
        let encoded = person("John, III"), structured = person("John",extra:["suffix":.string("III")])
        #expect(CSLNameParts.sortKey(encoded,demotion:"never") == CSLNameParts.sortKey(structured,demotion:"never"))
        let a = try CSLNamePartTests().item([encoded],id:"a"), b = try CSLNamePartTests().item([structured],id:"b")
        let style = try CSLBlockLayoutTests().style(#"<names variable="author"><name/></names>"#,options:#"subsequent-author-substitute="—""#)
        let result = try style.format(items:[a,b],citations:[.init(items:[.init(id:"a"),.init(id:"b")])],linkCitations:false)
        #expect(result.bibliography.map { $0.body.plainText() } == ["John Doe III","—"])
        let inverted = try helper.output(encoded)
        #expect(inverted.citations[0].plainText() == "[Doe, John, III]")
    }
    @Test func suffixesReachEveryBackendAndLeaveCatalogDataUnchanged() throws {
        let raw = person("John,! Jr."), source = try CSLNamePartTests().item([raw]), original = source.fields
        let rule = #"<names variable="author"><name/></names>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("John Doe, Jr."))
            #expect(!output.contains("John,!"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries.count == 1)
        #expect(source.fields == original)
    }
}
