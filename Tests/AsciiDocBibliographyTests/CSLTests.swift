import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("In-process CSL")
struct CSLTests {
    func style(_ citation: String = "<text variable=\"citation-number\"/>", bibliography: String = "<text variable=\"title\" font-style=\"italic\"/>", extra: String = "", bibOptions: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text">
        <info><title>Regression style</title><id>urn:asciidoc:test</id><updated>2026-12-14T00:00:00Z</updated></info>
        \(extra)
        <citation><layout prefix="[" suffix="]" delimiter=", ">\(citation)</layout></citation>
        <bibliography \(bibOptions)><layout>\(bibliography)</layout></bibliography>
        </style>
        """)
    }
    func items() throws -> [CSLItem] {
        try CSLSource(name:"first.json",data:Data("""
        [{"id":"a","type":"book","title":"A *literal* & honest title","author":[{"given":"Ada","family":"Smith"}],"issued":{"date-parts":[[2024,6,2]]},"categories":["applicable"],"custom":{"flag":true}},
         {"id":"b","type":"article-journal","title":"Second work","author":[{"given":"Bob","family":"Jones"}],"issued":{"date-parts":[[2023]]},"categories":["reference"]}]
        """.utf8)).items
    }
    @Test func structuredJSONRoundTripsWithoutBooleanNumberConfusion() throws {
        let source = try items()
        let data = try JSONEncoder().encode(source)
        #expect(try JSONDecoder().decode([CSLItem].self,from:data) == source)
        #expect(source[0]["custom"]?.object?["flag"] == .bool(true))
        #expect(source[0]["issued"]?.object?["date-parts"]?.array?.first?.array?.first == .number(2024))
        #expect(source[0].categories == ["applicable"])
    }
    @Test func multipleSourcesKeepOrderAndRejectDuplicateIDsWithProvenance() throws {
        let values = try items()
        let catalog = try CSLCatalog(sources:[.init(name:"first",items:[values[0]]),.init(name:"second",items:[values[1]])])
        #expect(catalog.items.map(\.id) == ["a","b"])
        #expect(catalog.provenance["b"] == "second")
        #expect(throws:CSLError.self) { try CSLCatalog(sources:[.init(name:"one",items:values),.init(name:"two",items:values)]) }
    }
    @Test(arguments:["{}","[{\"id\":true,\"type\":\"book\"}]","[{\"id\":\"a\"}]","[{\"id\":\"a\",\"type\":\"book\",\"author\":\"Smith\"}]"])
    func invalidJSONFails(_ json: String) { #expect(throws:CSLError.self) { try CSLSource(name:"bad.json",data:Data(json.utf8)) } }

    @Test func clusterAffixesApplyOnceAndRepeatedCitesKeepNumbers() throws {
        let result = try style().format(items:items(),citations:[.init(items:[.init(id:"b"),.init(id:"a")]),.init(items:[.init(id:"b")])])
        #expect(result.citations.map { $0.plainText() } == ["[1, 2]","[1]"])
        #expect(result.bibliography.map(\.id) == ["b","a"])
        #expect(result.bibliography[1].body.plainText() == "A *literal* & honest title")
        guard case .emphasis = result.bibliography[1].body.first else { Issue.record("Missing semantic italics"); return }
    }
    @Test func sortControlsBibliographyNumbersAndCitationSort() throws {
        let xml = """
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><sort><key variable="citation-number"/></sort><layout delimiter=", "><text variable="citation-number"/></layout></citation><bibliography><sort><key variable="title"/></sort><layout><text variable="title"/></layout></bibliography></style>
        """
        let result = try CSLStyle(xml:xml).format(items:items(),citations:[.init(items:[.init(id:"b"),.init(id:"a")])])
        #expect(result.bibliography.map(\.id) == ["a","b"])
        #expect(result.citations[0].plainText() == "1, 2")
    }
    @Test func namesDatesLocatorsMacrosAndConditionalGroupsAreSemantic() throws {
        let s = try style("<text macro=\"author\"/><date variable=\"issued\" prefix=\" \" ><date-part name=\"year\"/></date><group prefix=\", \" delimiter=\" \"><label variable=\"locator\" form=\"short\"/><text variable=\"locator\"/></group>",
            bibliography:"<choose><if type=\"book\"><text variable=\"title\" font-style=\"italic\"/></if><else><text variable=\"title\" quotes=\"true\"/></else></choose>",
            extra:"<macro name=\"author\"><names variable=\"author\"><name form=\"short\"/></names></macro>")
        let r = try s.format(items:items(),citations:[.init(items:[.init(id:"a",locator:"12–14")]),.init(items:[.init(id:"b")])])
        #expect(r.citations.map { $0.plainText() } == ["[Smith 2024, pp. 12–14]","[Jones 2023]"])
        #expect(r.bibliography[1].body.plainText() == "“Second work”")
    }
    @Test func marginLabelsRemainSeparateFromCitationText() throws {
        let s = try style("<text variable=\"citation-number\" prefix=\"AD.\"/>",bibliography:"<text variable=\"citation-number\" prefix=\"AD.\" display=\"left-margin\"/><text variable=\"title\" display=\"right-inline\"/>")
        let r = try s.format(items:items(),citations:[.init(items:[.init(id:"a")])])
        #expect(r.citations[0].plainText() == "[AD.1]")
        #expect(r.bibliography[0].label.plainText() == "AD.1")
        #expect(r.bibliography[0].body.plainText() == "A *literal* & honest title")
    }
    @Test func categoryListsHaveIndependentRulesAndNumbering() throws {
        let ad = try style("<text variable=\"citation-number\" prefix=\"AD.\"/>",bibliography:"<text variable=\"citation-number\" prefix=\"AD.\" display=\"left-margin\"/><text variable=\"title\"/>")
        let rd = try style("<text variable=\"citation-number\" prefix=\"RD.\"/>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"one",items:items())]),contexts:[.init(category:"applicable",style:ad),.init(category:"reference",style:rd)])
        let source = """
        See cite:[a], cite:[b], and cite:applicable[a(12)].

        bibliography::[category=applicable]

        bibliography::[category=reference]
        """
        let result = try processor.process(AdocParser().parse(text:source))
        guard case .paragraph(let p) = result.blocks[0],case .list(let first) = result.blocks[1],case .list(let second) = result.blocks[2] else { Issue.record("Expected processed lists"); return }
        #expect(p.text.plain == "See [AD.1], [RD.1], and [AD.1].")
        #expect(first.items[0].bibliography?.label.plainText() == "AD.1")
        #expect(second.items[0].bibliography?.citation.plainText() == "[RD.1]")
        #expect(first.items[0].id != second.items[0].id)
        let pdf = try NativePDFRenderer().render(result)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        #expect((layout["bibliographyEntries"] as? [[String:Any]])?.count == 2)
    }
    @Test func citationsInNotesTablesAndCaptionsUseOneDocumentOrder() throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"one",items:items())]),contexts:[.init(style:style())])
        let result = try processor.process(AdocParser().parse(text:"""
        First.footnote:[See cite:[b].]

        .Caption cite:[a]
        [cols="1,1"]
        |===
        | cite:[a] | cite:[b]
        |===

        bibliography::[]
        """))
        guard case .table(let table) = result.blocks[1], case .list(let list) = result.blocks[2] else { Issue.record("Expected table and bibliography"); return }
        #expect(list.items.map { $0.bibliography?.citation.plainText() } == ["[1]","[2]"])
        #expect(table.title?.plain == "Caption [2]")
        #expect(table.rows[0].cells[0].inlines?.plainText() == "[2]")
        _ = try NativePDFRenderer().render(result)
    }
    @Test(arguments:["collapse=\"citation-number\"","disambiguate-add-year-suffix=\"true\""])
    func unsupportedCSLBehaviorFailsAtLoad(_ attribute: String) {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation \(attribute)><layout><text variable=\"title\"/></layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>"
        #expect(throws:CSLError.self) { try CSLStyle(xml:xml) }
    }
    @Test func recursiveMacrosAndExternalEntitiesFailBeforeEvaluation() {
        #expect(throws:CSLError.self) { try style("<text macro=\"loop\"/>",extra:"<macro name=\"loop\"><text macro=\"loop\"/></macro>") }
        #expect(throws:CSLError.self) { try CSLStyle(xml:"<!DOCTYPE style [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><style/>") }
    }
}

@Suite("CSL publication backends")
struct CSLBackendTests {
    private var root: URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func render(_ document: AdocDocument, backend: Backend) throws -> String {
        let templates = root.appendingPathComponent("Templates")
        return try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:templates.path),config:.init(backend:backend)).render(document:document)
    }
    @Test func htmlAndDocBookKeepTheSameFormattedCitationsEntriesAndDestinations() throws {
        let helper = CSLTests()
        let style = try helper.style(bibliography:"<text variable=\"citation-number\" suffix=\".\" display=\"left-margin\"/><text variable=\"title\" font-style=\"italic\"/>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"one",items:helper.items())]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let html = try render(document,backend:.html5)
        let docbook = try render(document,backend:.docbook5)
        #expect(html.contains("csl-bibliography") && html.contains("[<a"))
        #expect(html.contains("<em>A *literal* &amp; honest title</em>"))
        #expect(docbook.contains("<bibliolist") && docbook.contains("<bibliomixed><anchor xml:id=\"csl--61\""))
        #expect(docbook.contains("<emphasis>A *literal* &amp; honest title</emphasis>"))
        #expect(html.contains("href=\"#csl--61\"") && docbook.contains("linkend=\"csl--61\""))
        #expect(!html.contains("cite:[") && !docbook.contains("cite:["))
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        #expect(entries.compactMap { $0["label"] as? String } == ["1.","2."])
    }
    @Test func authorDateStylesHaveNoInventedMarginLabels() throws {
        let h = CSLTests()
        let style = try h.style("<names variable=\"author\"><name form=\"short\"/></names><date variable=\"issued\" prefix=\" \"><date-part name=\"year\"/></date>",bibOptions:"hanging-indent=\"true\" line-spacing=\"2\" entry-spacing=\"0\"")
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"one",items:h.items())]),contexts:[.init(style:style)])
        let document = try p.process(AdocParser().parse(text:"cite:[a]\n\nbibliography::[]"))
        let result = try NativePDFRenderer(options:.init(pageGeometry:.init(width:160,height:350,left:20,right:20,top:25,bottom:25))).render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:result.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        #expect(entries[0]["label"] == nil)
        let lines = try #require(layout["lines"] as? [[String:Any]])
        let bibliography = lines.filter { $0["kind"] as? String == "bibliography" }
        #expect(bibliography.count > 1)
        #expect(bibliography.first?["x"] as? Double == 20)
        #expect(bibliography.dropFirst().allSatisfy { $0["x"] as? Double == 38 })
        #expect(bibliography.allSatisfy { $0["leading"] as? Double == 32 })
        let html = try render(document,backend:.html5)
        #expect(html.contains("text-indent:-1.5em"))
    }
    @Test(arguments: ["[\"one.json\", \"two.json\"]", "['one.json', /* same XAD JSON5 parser */ 'two.json',]"])
    func configuredFilesResolveRelativeToDocumentAndProcessingIsIdempotent(_ files: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let h = CSLTests(), records = try h.items()
        try JSONEncoder().encode([records[0]]).write(to:directory.appendingPathComponent("one.json"))
        try JSONEncoder().encode([records[1]]).write(to:directory.appendingPathComponent("two.json"))
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><text variable=\"citation-number\"/></layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>"
        try xml.write(to:directory.appendingPathComponent("style.csl"),atomically:true,encoding:.utf8)
        let source = """
        = Shared CSL
        :csl-files: \(files)
        :csl-style: style.csl

        cite:[a,b]

        bibliography::[]
        """
        let url = directory.appendingPathComponent("source.adoc")
        let document = AdocParser().parse(text:source,preprocessorOptions:.init(sourceURL:url),xadOptions:.init(enabled:true))
        #expect(document.typedAttributes["csl-files"] == .array([.string("one.json"), .string("two.json")]))
        let processed = try BibliographyProcessor.prepare(document,sourceURL:url)
        #expect(try BibliographyProcessor.prepare(processed,sourceURL:url) == processed)
        #expect(try render(document,backend:.html5).contains("csl-bibliography"))
        #expect(try render(document,backend:.docbook5).contains("<bibliolist"))
        _ = try NativePDFRenderer().render(document,sourceURL:url)
    }
    @Test func ambiguousMissingAndDuplicatedCategoryDestinationsFail() throws {
        let h = CSLTests(), catalog = try CSLCatalog(sources:[.init(name:"one",items:h.items())]), s = try h.style()
        let p = BibliographyProcessor(catalog:catalog,contexts:[.init(style:s),.init(category:"applicable",style:s)])
        for source in ["cite:[a]\n\nbibliography::[]\n\nbibliography::[category=applicable]", "cite:[missing]\n\nbibliography::[]", "cite:[b]\n\nbibliography::[category=missing]", "bibliography::[]\n\nbibliography::[]"] {
            #expect(throws:CSLError.self) { try p.process(AdocParser().parse(text:source)) }
        }
    }
}

@Suite("CSL reference comparisons")
struct CSLReferenceTests {
    func resource(_ name: String, _ ext: String) throws -> URL {
        try #require(Bundle.module.url(forResource:name,withExtension:ext,subdirectory:"Resources"))
    }
    @Test(arguments:["applicable","reference","author-date"])
    func authoredStyleFixturesMatchCiteprocJS(_ name: String) throws {
        let expected = try #require(JSONSerialization.jsonObject(with:Data(contentsOf:resource("expected","json"))) as? [String:Any])
        let cases = try #require(expected["cases"] as? [String:[String:Any]])
        let all = try CSLCatalog(sources:["applicable","references"].map { try CSLSource(name:$0,data:Data(contentsOf:resource($0,"json"))) }).items
        let items = name == "author-date" ? all : all.filter { $0.categories.contains(name) }
        let style = try CSLStyle(xml:String(contentsOf:resource(name,"csl"),encoding:.utf8))
        let result = try style.format(items:items,citations:items.map { .init(items:[.init(id:$0.id)]) })
        #expect(result.citations.map { $0.plainText() } == cases[name]?["citations"] as? [String])
        #expect(result.bibliography.map(\.id) == cases[name]?["entryIDs"] as? [String])
        #expect(result.bibliography.map { ($0.label + ($0.label.isEmpty ? [] : [.text(" ",span:nil)]) + $0.body).plainText() } == cases[name]?["entries"] as? [String])
    }
}

@Suite("CSL publication specimens")
struct CSLSpecimenExportTests {
    @Test(.enabled(if:ProcessInfo.processInfo.environment["NATIVE_PDF_ARTIFACTS"] != nil))
    func exportCSLSpecimens() throws {
        let output = URL(fileURLWithPath:try #require(ProcessInfo.processInfo.environment["NATIVE_PDF_ARTIFACTS"]))
        try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var metrics: [String:Any] = [:]
        for (resource,name) in [("csl-specimen","native-csl"),("csl-author-date","native-csl-author-date"),("csl-notes","native-csl-notes"),("csl-contributors","native-csl-contributors")] {
            let url = try CSLReferenceTests().resource(resource,"adoc")
            let document = AdocParser().parse(text:try String(contentsOf:url,encoding:.utf8),preprocessorOptions:.init(sourceURL:url),xadOptions:.init(enabled:true))
            let result = try NativePDFRenderer(options:.init(decoration:.init(header:"ASCIIDOC / PORTABLE CSL",footer:"SWIFT / SHARED PUBLICATION SEMANTICS",pageNumbers:true))).render(document,sourceURL:url)
            try result.data.write(to:output.appendingPathComponent(name+".pdf"))
            metrics[name] = try JSONSerialization.jsonObject(with:result.layoutJSON)
            for (backend,ext) in [(Backend.html5,"html"),(.docbook5,"xml")] {
                let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend,xadOptions:.init(enabled:true))).render(document:document)
                try rendered.write(to:output.appendingPathComponent(name+"."+ext),atomically:true,encoding:.utf8)
            }
        }
        try JSONSerialization.data(withJSONObject:metrics,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("csl-metrics.json"))
    }
}

@Suite("CSL data and rule edges")
struct CSLEdgeTests {
    @Test func prefixedNamespaceLocaleTermsAndDateRangesWorkInProcess() throws {
        let xml = """
        <c:style xmlns:c="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><c:locale><c:terms><c:term name="page" form="short"><c:single>p</c:single><c:multiple>pages</c:multiple></c:term></c:terms></c:locale><c:citation><c:layout><c:label variable="locator" form="short" suffix=" "/><c:text variable="locator"/></c:layout></c:citation><c:bibliography><c:layout><c:date variable="issued" delimiter=" "><c:date-part name="month"/><c:date-part name="day" suffix=", "/><c:date-part name="year"/></c:date></c:layout></c:bibliography></c:style>
        """
        let item = try CSLItem(fields:["id":.number(7),"type":.string("book"),"issued":.object(["date-parts":.array([.array([.number(2024),.number(6),.number(2)]),.array([.number(2024),.number(7),.number(3)])])])])
        let result = try CSLStyle(xml:xml).format(items:[item],citations:[.init(items:[.init(id:"7",locator:"2–3")])])
        #expect(result.citations[0].plainText() == "pages 2–3")
        #expect(result.bibliography[0].body.plainText().contains("June"))
        #expect(result.bibliography[0].body.plainText().contains("July"))
    }
    @Test func nameSubstitutesEtAlAndCaseConversionRespectSemanticStyles() throws {
        let h = CSLTests()
        let s = try h.style("<names variable=\"author\" et-al-min=\"3\" et-al-use-first=\"1\"><name form=\"short\"/><substitute><text variable=\"title\"/></substitute></names>",bibliography:"<group text-case=\"uppercase\"><text variable=\"title\" font-style=\"italic\"/></group>")
        let one = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string("Some work"),"author":.array(["A","B","C"].map { .object(["family":.string($0)]) })])
        let two = try CSLItem(fields:["id":.string("two"),"type":.string("book"),"title":.string("Fallback")])
        let result = try s.format(items:[one,two],citations:[.init(items:[.init(id:"one"),.init(id:"two")])])
        #expect(result.citations[0].plainText() == "[A et al., Fallback]")
        #expect(result.bibliography[0].body.plainText() == "SOME WORK")
    }
    @Test func explicitlyQualifiedCategoriesAllowTheSameRecordInBothLists() throws {
        let item = try CSLItem(fields:["id":.string("https://example.org/item"),"type":.string("book"),"title":.string("Shared work"),"categories":.array([.string("applicable"),.string("reference")])])
        let h = CSLTests(), catalog = try CSLCatalog(sources:[.init(name:"one",items:[item])])
        let ad = try h.style("<text variable=\"citation-number\" prefix=\"AD.\"/>"), rd = try h.style("<text variable=\"citation-number\" prefix=\"RD.\"/>")
        let processor = BibliographyProcessor(catalog:catalog,contexts:[.init(category:"applicable",style:ad),.init(category:"reference",style:rd)])
        let result = try processor.process(AdocParser().parse(text:"cite:applicable[https://example.org/item] cite:reference[https://example.org/item]\n\nbibliography::[category=applicable]\n\nbibliography::[category=reference]"))
        guard case .paragraph(let p) = result.blocks[0],case .list(let first) = result.blocks[1],case .list(let second) = result.blocks[2] else { Issue.record("Missing processed bibliography"); return }
        #expect(p.text.plain == "[AD.1] [RD.1]")
        #expect(first.items[0].id != second.items[0].id)
        _ = try NativePDFRenderer().render(result)
    }
}

extension CSLEdgeTests {
    @Test func emptyFieldsDoNotSatisfyVariableConditions() throws {
        let style = try CSLTests().style("<choose><if variable=\"publisher\"><text value=\"wrong\"/></if><else><text value=\"missing\"/></else></choose>")
        let item = try CSLItem(fields:["id":.string("one"),"type":.string("book"),"title":.string("Work"),"publisher":.string("")])
        #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "[missing]")
    }
}

@Suite("CSL XAD attributes")
struct CSLAttributeTests {
    @Test func typedAttributesAreAuthoritativeWithoutReparsingTheirText() throws {
        let document = AdocDocument(attributes:["csl-files":"stale.json"],
            typedAttributes:["csl-files":.array([.string("one.json"),.string("two.json")])])
        #expect(try BibliographyProcessor.sourcePaths(document) == ["one.json","two.json"])
        let typedOnly = AdocDocument(typedAttributes:["csl-files":.array([.string("typed.json")])])
        #expect(try BibliographyProcessor.sourcePaths(typedOnly) == ["typed.json"])
    }
    @Test(arguments:[false,true])
    func singlePathsAreLiteralAndHaveNoSemicolonSeparator(_ xad: Bool) throws {
        let document = AdocParser().parse(text:"= Document\n:csl-files: one;two.json\n\nBody.",xadOptions:.init(enabled:xad))
        #expect(try BibliographyProcessor.sourcePaths(document) == ["one;two.json"])
    }
    @Test(arguments:["[]", "['one.json',false]", "['one.json',1]", "['one.json',null]", "['']", "['   ']", "{files:['one.json']}", "['unclosed'"])
    func invalidStructuredAttributesFailExplicitly(_ raw: String) {
        let document = AdocParser().parse(text:"= Document\n:csl-files: \(raw)\n\nBody.",xadOptions:.init(enabled:true))
        #expect(throws:CSLError.self) { try BibliographyProcessor.sourcePaths(document) }
    }
    @Test func arraysRequireXADModeAndReportHowToEnableIt() throws {
        let document = AdocParser().parse(text:"= Document\n:csl-files: [\"one.json\"]\n\nBody.")
        do {
            _ = try BibliographyProcessor.sourcePaths(document)
            Issue.record("Expected an XAD mode diagnostic")
        } catch let error as CSLError { #expect(error.message.contains("--xad")) }
    }
}
