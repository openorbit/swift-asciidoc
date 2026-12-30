// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import AsciiDocBibliography

@Suite("CSL conformance adapter")
struct CSLConformanceAdapterTests {
    func fixture(expected: String, mode: String = "citation", rule: String = "<text variable=\"title\"/>",
                 extra: [String:CSLValue] = [:], item: [String:CSLValue]? = nil, styleClass: String = "in-text") throws -> Data {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(styleClass)\"><citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>"
        let object: [String:CSLValue] = ["mode":.string(mode),"csl":.string(xml),"input":.array([.object(item ?? ["id":.string("one"),"type":.string("book"),"title":.string("A")])]),"result":.string(expected),"version":.string("1.0")]
        return try JSONEncoder().encode(object.merging(extra,uniquingKeysWith: { _,new in new }))
    }
    @Test func inlineFormattingAliasesCompareWithoutDiscardingStyles() throws {
        let good = try fixture(expected:"<i>A</i>",rule:"<text variable=\"title\" font-style=\"italic\"/>")
        #expect(CSLConformance.run(id:"format_alias",data:good).status == .passed)
        let bad = try fixture(expected:"A",rule:"<text variable=\"title\" font-style=\"italic\"/>")
        let result = CSLConformance.run(id:"format_missingStyle",data:bad)
        #expect(result.status == .mismatch)
        #expect(result.expected == "A" && result.actual == "<em>A</em>")
    }
    @Test func legacyPageNormalizationRunsInTheProcessorWithoutWeakeningComparison() throws {
        let fields: [String:CSLValue] = ["id":.string("one"),"type":.string("book"),"page":.string("1-3")]
        let rule = #"<text variable="page"/>"#
        #expect(CSLConformance.run(id:"page_legacy",data:try fixture(expected:"1–3",rule:rule,item:fields)).status == .passed)
        #expect(CSLConformance.run(id:"page_wrongPunctuation",data:try fixture(expected:"1-3",rule:rule,item:fields)).status == .mismatch)
        #expect(try CSLHTMLComparison.canonical("1-3") != CSLHTMLComparison.canonical("1–3"))
    }

    @Test func upstreamMissingIDsUseTheUndefinedRegistrationHandleOnlyInTheAdapter() throws {
        let fields: [String:CSLValue] = ["type":.string("book"),"title":.string("A")]
        #expect(throws:CSLError.self) { try CSLItem(fields:fields) }
        let input: [CSLValue] = [.object(fields)]
        let registered = try CSLConformance.registeredItems(input)
        #expect(registered.map(\.id) == ["undefined"])
        #expect(input == [.object(fields)])
        #expect(CSLConformance.run(id:"input_missingID",data:try fixture(expected:"A",item:fields)).status == .passed)
        let null = fields.merging(["id":.null],uniquingKeysWith:{ _,new in new })
        #expect(CSLConformance.run(id:"input_nullID",data:try fixture(expected:"A",item:null)).status == .unsupported)
    }

    @Test func upstreamCacheReplacementAndDuplicateRegistrationKeepTheLastOccurrenceOrder() throws {
        func record(_ id: CSLValue, _ title: String) -> CSLValue {
            .object(["id":id,"type":.string("book"),"title":.string(title)])
        }
        let input = [record(.number(1),"Old"),record(.string("two"),"Middle"),record(.string("1"),"Replacement")]
        let registered = try CSLConformance.registeredItems(input)
        #expect(registered.map(\.id) == ["two","1"])
        #expect(registered.map { $0["title"]?.string } == ["Middle","Replacement"])
        let expected = "<div class=\"csl-bib-body\"><div class=\"csl-entry\">Middle</div><div class=\"csl-entry\">Replacement</div></div>"
        let data = try fixture(expected:expected,mode:"bibliography",extra:["input":.array(input)])
        #expect(CSLConformance.run(id:"input_duplicateIDs",data:data).status == .passed)
        let collision: [CSLValue] = [.object(["type":.string("book"),"title":.string("Implicit")]),record(.string("undefined"),"Explicit")]
        #expect(try CSLConformance.registeredItems(collision).map { $0["title"]?.string } == ["Explicit"])
    }

    @Test func overwrittenCacheRecordsDoNotRelaxValidationOfRetainedItems() throws {
        let old: CSLValue = .object(["id":.string("a"),"type":.bool(false)])
        let valid: CSLValue = .object(["id":.string("a"),"type":.string("book"),"title":.string("A")])
        #expect(try CSLConformance.registeredItems([old,valid]).count == 1)
        #expect(throws:CSLError.self) { try CSLConformance.registeredItems([valid,old]) }
        #expect(throws:CSLError.self) { try CSLConformance.registeredItems([.object(["id":.string(""),"type":.string("book")])]) }
        #expect(throws:CSLError.self) { try CSLConformance.registeredItems([.object(["id":.string("bad\nID"),"type":.string("book")])]) }
    }

    @Test func historicalEnglishTermsAreLocaleDataAndDoNotChangeLibraryDefaults() throws {
        let fields: [String:CSLValue] = ["id":.string("one"),"type":.string("book"),"translator":.array([.object(["given":.string("John"),"family":.string("Doe")])])]
        let rule = #"<names variable="translator"><name/><label form="short" prefix=", "/></names>"#
        #expect(CSLConformance.run(id:"locale_legacyTranslator",data:try fixture(expected:"John Doe, tran.",rule:rule,item:fields)).status == .passed)
        #expect(try CSLEnglishLabelTests().output(#"<text term="translator" form="short"/>"#) == "trans.")
        let second: CSLValue = .object(["given":.string("Jane"),"family":.string("Roe")])
        var plural = fields; plural["translator"] = .array(fields["translator"]!.array!+[second])
        #expect(CSLConformance.run(id:"locale_legacyPlural",data:try fixture(expected:"John Doe, Jane Roe, trans.",rule:rule,item:plural)).status == .passed)
    }

    @Test func fixtureLocaleOverridesAndOtherLanguagesRetainTheirOwnTerms() throws {
        for (locale,term,expected) in [("en-US",Optional("custom"),"custom"),("fr-FR",nil,"trad.")] {
            let override = term.map { "<locale><terms><term name=\"translator\" form=\"short\">\($0)</term></terms></locale>" } ?? ""
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" default-locale=\"\(locale)\">\(override)<citation><layout><text term=\"translator\" form=\"short\"/></layout></citation></style>"
            #expect(CSLConformance.run(id:"locale_legacyScope",data:try fixture(expected:expected,extra:["csl":.string(xml)])).status == .passed)
        }
    }

    @Test func defaultFixtureClustersUseRegistryOrderButExplicitClustersKeepTheirOrder() throws {
        let xml = #"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout delimiter="; "><text variable="title"/></layout></citation><bibliography><sort><key variable="title"/></sort><layout><text variable="title"/></layout></bibliography></style>"#
        let input: CSLValue = .array([.object(["id":.string("z"),"type":.string("book"),"title":.string("Zulu")]),.object(["id":.string("a"),"type":.string("book"),"title":.string("Alpha")])])
        var extra: [String:CSLValue] = ["csl":.string(xml),"input":input]
        #expect(CSLConformance.run(id:"citation_defaultRegistry",data:try fixture(expected:"Alpha; Zulu",extra:extra)).status == .passed)
        extra["citation_items"] = .array([.array([.object(["id":.string("z")]),.object(["id":.string("a")])])])
        #expect(CSLConformance.run(id:"citation_explicitOrder",data:try fixture(expected:"Zulu; Alpha",extra:extra)).status == .passed)
    }

    @Test func registrationOrderingDoesNotRenderUnusedBibliographyBodies() throws {
        let xml = #"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout><text variable="title"/></layout></citation><bibliography><sort><key variable="title"/></sort><layout><date variable="issued"><date-part name="month"/></date></layout></bibliography></style>"#
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("A"),"issued":.object(["date-parts":.array([.array([.number(2000),.number(0)])])])])
        let style = try CSLStyle(xml:xml)
        #expect(try style.registrationOrder(items:[item]) == ["a"])
        #expect(throws:CSLError.self) { try style.format(items:[item],citations:[],includeUncited:true) }
        #expect(CSLConformance.run(id:"citation_unusedBibliography",data:try fixture(expected:"A",extra:["csl":.string(xml)],item:item.fields)).status == .passed)
    }

    @Test func bibliographyWrappersIgnoreIndentationButRetainEntriesAndLabels() throws {
        let expected = "<div class=\"csl-bib-body\">\n  <div class=\"csl-entry\">A</div>\n</div>"
        #expect(CSLConformance.run(id:"bibliography_wrapping",data:try fixture(expected:expected,mode:"bibliography")).status == .passed)
        #expect(try CSLHTMLComparison.canonical("<i>A</i>") == CSLHTMLComparison.canonical("<em>A</em>"))
        #expect(try CSLHTMLComparison.canonical("<div>A</div><div>B</div>") != CSLHTMLComparison.canonical("<div>AB</div>"))
    }
    @Test func significantSpacesEntitiesAndPunctuationRemainComparable() throws {
        #expect(try CSLHTMLComparison.canonical("A&nbsp;B") == CSLHTMLComparison.canonical("A\u{00a0}B"))
        #expect(try CSLHTMLComparison.canonical("A B") != CSLHTMLComparison.canonical("A  B"))
        #expect(try CSLHTMLComparison.canonical("A B") != CSLHTMLComparison.canonical("A&nbsp;B"))
        #expect(try CSLHTMLComparison.canonical("A.") != CSLHTMLComparison.canonical("A"))
        #expect(try CSLHTMLComparison.canonical("<span class=\"one\">A</span>") != CSLHTMLComparison.canonical("<span class=\"two\">A</span>"))
    }
    @Test func unsupportedStylesAreNotPassesAndLegacyMissingTypesAreNotInvented() throws {
        let unsupported = try fixture(expected:"A",rule:"<text variable=\"title\" font-variant=\"petite-caps\"/>")
        let result = CSLConformance.run(id:"format_unsupportedVariant",data:unsupported)
        #expect(result.status == .unsupported && result.stage == "style")
        #expect(result.actual == nil)
        let fields: [String:CSLValue] = ["id":.string("one"),"title":.string("A")]
        #expect(throws:CSLError.self) { try CSLItem(fields:fields) }
        let rule = #"<choose><if type="book"><text value="invented book"/></if><else><text variable="title"/></else></choose>"#
        let missing = try fixture(expected:"A",rule:rule,item:fields)
        #expect(CSLConformance.run(id:"input_noType",data:missing).status == .passed)
    }
    @Test func malformedTransactionsAndUnsupportedCitationItemProtocolsAreVisible() throws {
        let stateful = try fixture(expected:"A",extra:["citations":.array([.array([])])])
        let result = CSLConformance.run(id:"integration_update",data:stateful)
        #expect(result.status == .unadapted && result.stage == "fixture" && result.mode == "citation")
        let authorOnly = try fixture(expected:"A",extra:["citation_items":.array([.array([.object(["id":.string("one"),"author-only":.bool(true)])])])])
        #expect(CSLConformance.run(id:"citation_authorOnly",data:authorOnly).status == .unadapted)
    }
    func transaction(_ id: String, item: String = "one", note: Int = 0, before: [(String,Int)] = [], after: [(String,Int)] = []) -> CSLValue {
        func references(_ values: [(String,Int)]) -> CSLValue { .array(values.map { .array([.string($0.0),.number(Decimal($0.1))]) }) }
        return .array([.object(["citationID":.string(id),"citationItems":.array([.object(["id":.string(item)])]),"properties":.object(["noteIndex":.number(Decimal(note))])]),references(before),references(after)])
    }
    @Test func transactionsReplayInsertionsAndRenumberingWithChangeMarkers() throws {
        let values: CSLValue = .array([transaction("first",note:1),transaction("second",note:2,before:[("first",1)]),transaction("inserted",note:1,after:[("first",2),("second",3)])])
        let rule = "<choose><if variable=\"first-reference-note-number\"><number variable=\"first-reference-note-number\"/></if><else><text variable=\"title\"/></else></choose>"
        let data = try fixture(expected:">>[0] A\n>>[1] 1\n..[2] 1",rule:rule,extra:["citations":values],styleClass:"note")
        #expect(CSLConformance.run(id:"integration_renumber",data:data).status == .passed)
        let wrongMarkers = try fixture(expected:"..[0] A",extra:["citations":.array([transaction("first")])])
        #expect(CSLConformance.run(id:"integration_markers",data:wrongMarkers).status == .mismatch)
    }
    @Test func transactionBibliographiesExcludeRemovedItems() throws {
        let items: CSLValue = .array(["one","two"].map { .object(["id":.string($0),"type":.string("book"),"title":.string($0)]) })
        let transactions: CSLValue = .array([transaction("first"),transaction("second",item:"two",before:[("first",0)]),transaction("second",item:"two")])
        let data = try fixture(expected:"<div class=\"csl-bib-body\"><div class=\"csl-entry\">two</div></div>",mode:"bibliography",extra:["input":items,"citations":transactions])
        #expect(CSLConformance.run(id:"bibliography_transactionDelete",data:data).status == .passed)
    }
    @Test func unsupportedTransactionPropertiesAreNotDiscarded() throws {
        let malformed: [CSLValue] = [
            .array([.object(["citationID":.string("c"),"citationItems":.array([.object(["id":.string("one")])]),"properties":.object(["noteIndex":.string("1")])]),.array([]),.array([])]),
            .array([.object(["citationID":.string("c"),"citationItems":.array([.object(["id":.string("one")])]),"properties":.object(["mode":.string("author-only")])]),.array([]),.array([])])
        ]
        for value in malformed {
            #expect(CSLConformance.run(id:"integration_invalidProperties",data:try fixture(expected:"A",extra:["citations":.array([value])])).status == .unadapted)
        }
        let competing = try fixture(expected:">>[0] A",extra:["citations":.array([transaction("c")]),"citation_items":.array([.array([.object(["id":.string("one")])])])])
        #expect(CSLConformance.run(id:"integration_competingInputs",data:competing).status == .passed)
    }
    @Test func explicitClustersKeepLocatorsAndLineBoundaries() throws {
        let clusters: CSLValue = .array([.array([.object(["id":.string("one"),"locator":.number(7)])]),.array([.object(["id":.string("one"),"locator":.string("9–10")])])])
        let data = try fixture(expected:"7\n9–10",rule:"<text variable=\"locator\"/>",extra:["citation_items":clusters])
        #expect(CSLConformance.run(id:"citation_locators",data:data).status == .passed)
    }
    @Test func malformedFixturesCannotDisappearFromTheReport() throws {
        let result = CSLConformance.run(id:"fixture_broken",data:Data("not json".utf8))
        #expect(result.status == .error)
        let report = CSLConformance.report([result],revision:"test",fixtureTreeSHA256:"test")
        #expect(report.counts["error"] == 1 && report.observations.count == 1)
    }
    @Test func baselineTracksOutputChangesEvenForKnownMismatches() throws {
        let first = CSLConformance.run(id:"same",data:try fixture(expected:"wrong"))
        let second = CSLConformance.run(id:"same",data:try fixture(expected:"wrong",rule:"<text value=\"different\"/>"))
        #expect(first.status == .mismatch && second.status == .mismatch)
        #expect(first.baseline != second.baseline)
        #expect(CSLConformance.fingerprint("hello") == "a430d84680aabd0b")
    }
}

@Suite("Pinned upstream CSL fixtures")
struct CSLUpstreamConformanceTests {
    struct Manifest: Decodable {
        let revision: String
        let fixtureCount: Int
        let fixtureTreeSHA256: String
    }
    @Test(.enabled(if:ProcessInfo.processInfo.environment["CSL_CONFORMANCE_ROOT"] != nil))
    func pinnedProcessorFixtures() throws {
        let environment = ProcessInfo.processInfo.environment
        func url(_ key: String) throws -> URL { URL(fileURLWithPath:try #require(environment[key],"Run scripts/csl-conformance/run.py to verify the pinned fixture inventory.")) }
        let root = try url("CSL_CONFORMANCE_ROOT"), reportURL = try url("CSL_CONFORMANCE_REPORT"), baselineURL = try url("CSL_CONFORMANCE_BASELINE")
        let manifest = try JSONDecoder().decode(Manifest.self,from:Data(contentsOf:url("CSL_CONFORMANCE_MANIFEST")))
        let files = try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        #expect(files.count == manifest.fixtureCount)
        let observations = try files.map { file in CSLConformance.run(id:file.deletingPathExtension().lastPathComponent,data:try Data(contentsOf:file)) }
        let report = CSLConformance.report(observations,revision:manifest.revision,fixtureTreeSHA256:manifest.fixtureTreeSHA256)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        try FileManager.default.createDirectory(at:reportURL.deletingLastPathComponent(),withIntermediateDirectories:true)
        try encoder.encode(report).write(to:reportURL,options:.atomic)
        #expect(report.counts["error"] == 0,"Unexpected errors are harness/processor defects, not known unsupported features; see \(reportURL.path).")
        let current = CSLConformanceBaseline(revision:manifest.revision,comparisonVersion:CSLConformance.comparisonVersion,cases:observations.map(\.baseline))
        if environment["CSL_CONFORMANCE_RECORD"] == "1" {
            guard report.counts["error"] == 0, files.count == manifest.fixtureCount else { return }
            try encoder.encode(current).write(to:baselineURL,options:.atomic)
        } else {
            let baseline = try JSONDecoder().decode(CSLConformanceBaseline.self,from:Data(contentsOf:baselineURL))
            #expect(baseline.revision == current.revision && baseline.comparisonVersion == current.comparisonVersion)
            let expected = Dictionary(uniqueKeysWithValues:baseline.cases.map { ($0.id,$0) })
            #expect(baseline.cases.count == observations.count)
            for value in current.cases {
                #expect(expected[value.id] == value,"Conformance status/output changed for \(value.id); inspect \(reportURL.path) before recording a new baseline.")
            }
        }
    }
}
