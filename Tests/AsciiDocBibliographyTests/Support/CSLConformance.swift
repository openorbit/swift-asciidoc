// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography

struct CSLConformanceObservation: Codable, Equatable {
    enum Status: String, Codable, CaseIterable { case passed, mismatch, unsupported, unadapted, error }
    let id: String
    let family: String
    let mode: String
    let status: Status
    let stage: String
    let reason: String?
    let expected: String?
    let actual: String?
    var baseline: CSLConformanceBaseline.Case {
        .init(id:id,status:status,stage:stage,actualFingerprint:actual.map(CSLConformance.fingerprint))
    }
}
struct CSLConformanceBaseline: Codable {
    struct Case: Codable, Equatable {
        let id: String
        let status: CSLConformanceObservation.Status
        let stage: String
        let actualFingerprint: String?
    }
    let revision: String
    let comparisonVersion: Int
    let cases: [Case]
}
struct CSLConformanceReport: Codable {
    let revision: String
    let comparisonVersion: Int
    let fixtureTreeSHA256: String
    let counts: [String:Int]
    let families: [String:[String:Int]]
    let observations: [CSLConformanceObservation]
}

/// Adapter for the upstream machine-fixture protocol. Never edits the style,
/// adds missing input fields, or turns a processor rejection into a pass.
enum CSLConformance {
    static let comparisonVersion = 1
    struct NotAdapted: Error { let message: String }
    struct Transaction {
        let id: String
        let citation: CSLCitation
        let before: [CSLCitationReference]
        let after: [CSLCitationReference]
        init(_ value: CSLValue) throws {
            guard let tuple = value.array, tuple.count == 3, let object = tuple[0].object,
                  Set(object.keys).isSubset(of:["citationID","citationItems","properties"]),
                  let id = object["citationID"]?.string, !id.isEmpty,
                  let items = object["citationItems"]?.array, !items.isEmpty else {
                throw NotAdapted(message:"Malformed or unsupported citation transaction.")
            }
            var noteIndex = 0
            if let value = object["properties"] {
                guard let properties = value.object, Set(properties.keys).isSubset(of:["noteIndex"]) else {
                    throw NotAdapted(message:"Unsupported citation transaction properties.")
                }
                if let value = properties["noteIndex"] { noteIndex = try Self.noteIndex(value) }
            }
            self.id = id
            citation = .init(items:try items.map(Fixture.item),noteIndex:noteIndex)
            before = try Self.references(tuple[1]); after = try Self.references(tuple[2])
        }
        static func noteIndex(_ value: CSLValue) throws -> Int {
            guard case .number = value, let raw = value.scalar, let number = Int(raw), number >= 0 else {
                throw NotAdapted(message:"A transaction noteIndex must be a nonnegative integer.")
            }
            return number
        }
        static func references(_ value: CSLValue) throws -> [CSLCitationReference] {
            guard let array = value.array else { throw NotAdapted(message:"Citation transaction order must be an array.") }
            return try array.map { value in
                guard let pair = value.array, pair.count == 2, let id = pair[0].string, !id.isEmpty else {
                    throw NotAdapted(message:"Citation transaction order needs ID/noteIndex pairs.")
                }
                return .init(id:id,noteIndex:try noteIndex(pair[1]))
            }
        }
    }
    struct Fixture {
        let mode: String
        let style: String
        let input: [CSLValue]
        let expected: String
        let clusters: [CSLCitation]?
        let transactions: [Transaction]?
        init(_ object: [String:CSLValue]) throws {
            let known: Set<String> = ["abbreviations","bibentries","bibsection","citation_items","citations","csl","input","mode","result","tags","version"]
            guard Set(object.keys).isSubset(of:known), let mode = object["mode"]?.string,
                  ["citation","bibliography"].contains(mode), let style = object["csl"]?.string,
                  let input = object["input"]?.array, let expected = object["result"]?.string else {
                throw NotAdapted(message:"Unknown or malformed upstream fixture fields/mode.")
            }
            for field in ["abbreviations","bibentries","bibsection","tags"] {
                if let value = object[field], value != .bool(false), value != .null {
                    throw NotAdapted(message:"Upstream \(field) protocol is not adapted; incremental state/registration/filtering must not be discarded.")
                }
            }
            if let version = object["version"]?.string, !["1.0","1.0.1","1.0.2"].contains(version) {
                throw NotAdapted(message:"Unsupported upstream fixture version \(version).")
            }
            self.mode = mode; self.style = style; self.input = input; self.expected = expected
            if let value = object["citation_items"], value != .bool(false), value != .null {
                guard let clusters = value.array else { throw NotAdapted(message:"citation_items must be an array of citation clusters.") }
                self.clusters = try clusters.map { cluster in
                    guard let items = cluster.array, !items.isEmpty else { throw NotAdapted(message:"Empty or malformed citation cluster.") }
                    return .init(items:try items.map(Self.item))
                }
            } else { clusters = nil }
            if let value = object["citations"], value != .bool(false), value != .null {
                guard let transactions = value.array, !transactions.isEmpty else {
                    throw NotAdapted(message:"Citation transactions require a nonempty array.")
                }
                self.transactions = try transactions.map(Transaction.init)
            } else { transactions = nil }
        }
        static func item(_ value: CSLValue) throws -> CSLCitationItem {
            let keys: Set<String> = ["id","locator","label","prefix","suffix","position","near-note","first-reference-note-number"]
            guard let object = value.object, Set(object.keys).isSubset(of:keys), let id = object["id"]?.scalar else {
                throw NotAdapted(message:"Unsupported citation item fields or missing ID.")
            }
            for field in ["label","prefix","suffix"] {
                if let value = object[field], value.string == nil { throw NotAdapted(message:"Citation \(field) must be a string.") }
            }
            if let locator = object["locator"], locator.scalar == nil { throw NotAdapted(message:"Citation locator must be string/numeric.") }
            let position: CSLCitationPosition?
            if let value = object["position"] {
                let positions: [CSLCitationPosition] = [.first,.subsequent,.ibid,.ibidWithLocator]
                let number = try Transaction.noteIndex(value)
                guard positions.indices.contains(number) else { throw NotAdapted(message:"Unsupported citation position code.") }
                position = positions[number]
            } else { position = nil }
            var nearNote: Bool?
            if let value = object["near-note"] {
                guard case .bool(let flag) = value else { throw NotAdapted(message:"Citation near-note must be a boolean.") }
                nearNote = flag
            }
            let firstNote = try object["first-reference-note-number"].map(Transaction.noteIndex)
            return .init(id:id,locator:object["locator"]?.scalar,label:object["label"]?.string ?? "page",
                         prefix:object["prefix"]?.string ?? "",suffix:object["suffix"]?.string ?? "",
                         position:position,nearNote:nearNote,firstReferenceNoteNumber:firstNote)
        }
    }
    static func run(id: String, data: Data) -> CSLConformanceObservation {
        let family = String(id.split(separator:"_",maxSplits:1).first ?? Substring(id))
        var mode = "unknown", stage = "fixture"
        func observation(_ status: CSLConformanceObservation.Status, reason: String? = nil, expected: String? = nil, actual: String? = nil) -> CSLConformanceObservation {
            .init(id:id,family:family,mode:mode,status:status,stage:stage,reason:reason,expected:expected,actual:actual)
        }
        do {
            let object = try JSONDecoder().decode([String:CSLValue].self,from:data)
            mode = object["mode"]?.string ?? "unknown"
            let fixture = try Fixture(object)
            stage = "style"
            let initialStyle = try CSLStyle(xml:fixture.style,nameParsing:.automatic,pageRangeNormalization:.always,inputOptions:legacyInputOptions,additionalTitleStopWords:["about"])
            let style: CSLStyle
            if ["en","en-US"].contains(initialStyle.locale) {
                style = try CSLStyle(xml:fixture.style,localeXML:legacyEnglishLocale,nameParsing:.automatic,pageRangeNormalization:.always,inputOptions:legacyInputOptions,additionalTitleStopWords:["about"])
            } else { style = initialStyle }
            stage = "input"
            let items = try registeredItems(fixture.input)
            stage = "format"
            let actual: String
            if let transactions = fixture.transactions {
                var session = try CSLCitationSession(style:style,items:items,includeBibliography:mode == "bibliography",linkCitations:false)
                var last: CSLCitationUpdate?
                for transaction in transactions {
                    last = try session.update(id:transaction.id,citation:transaction.citation,before:transaction.before,after:transaction.after)
                }
                let update = last!
                if mode == "citation" {
                    let changed = Set(update.changes.map(\.id))
                    let visible = update.result.visibleCitations
                    actual = update.order.enumerated().map { index, reference in
                        (changed.contains(reference.id) ? ">>" : "..") + "[\(index)] " + html(visible[index])
                    }.joined(separator:"\n")
                } else { actual = bibliography(update.result) }
            } else {
                let clusters: [CSLCitation]
                if let supplied = fixture.clusters { clusters = supplied }
                else { clusters = [.init(items:try style.registrationOrder(items:items).map { .init(id:$0) })] }
                let result = try style.format(items:items,citations:clusters,includeUncited:true,
                                              includeBibliography:mode == "bibliography",linkCitations:false)
                if mode == "citation" { actual = result.visibleCitations.map(html).joined(separator:"\n") }
                else { actual = bibliography(result) }
            }
            stage = "comparison"
            let expected = try CSLHTMLComparison.canonical(fixture.expected)
            let canonical = try CSLHTMLComparison.canonical(actual)
            return observation(expected == canonical ? .passed : .mismatch,expected:expected,actual:canonical)
        } catch let error as NotAdapted {
            return observation(.unadapted,reason:error.message)
        } catch let error as CSLError {
            return observation(.unsupported,reason:error.message)
        } catch {
            return observation(.error,reason:String(describing:error))
        }
    }
    static let legacyInputOptions: CSLStyle.InputOptions = [.richStyleLiterals,.curveUnmatchedApostrophes,.literalNumberMarkup,.nodecorProtectsCase,.historicalTextCase,.privateLocaleFallback,.noteFieldDirectives,.historicalFormatting]

    /// Project-authored locale overlay for historical English contributor
    /// abbreviations used by the pinned suite. In-style terms still override it.
    static let legacyEnglishLocale = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="en-US"><terms><term name="translator" form="short"><single>tran.</single><multiple>trans.</multiple></term><term name="editortranslator" form="short"><single>ed. &amp; tran.</single><multiple>eds. &amp; trans.</multiple></term></terms></locale>"#

    /// Port the upstream runner's item cache and registry, not library import
    /// defaults. Missing JS IDs use the "undefined" key; the cache and registry
    /// retain the last value and last position for duplicate registration IDs.
    static func registeredItems(_ input: [CSLValue]) throws -> [CSLItem] {
        var records: [[String:CSLValue]] = []
        var lastPosition: [String:Int] = [:]
        for (index,value) in input.enumerated() {
            guard var fields = value.object else { throw NotAdapted(message:"A fixture item is not an object.") }
            if fields["id"] == nil { fields["id"] = .string("undefined") }
            guard let id = fields["id"]?.scalar else {
                throw CSLError("CSL items need a nonempty string/numeric id and a string type.")
            }
            records.append(fields)
            lastPosition[id] = index
        }
        return try records.enumerated().compactMap { index,fields in
            guard lastPosition[fields["id"]!.scalar!] == index else { return nil }
            return try CSLItem(fields:fields,validation:.allowMissingOrEmptyType)
        }
    }

    private static func html(_ nodes: [AdocInline]) -> String {
        // Fixture output does not request the optional citation hyperlinks.
        HtmlInlineRenderer(historicalCSLAlignment:true).render(nodes,context:.init())
    }
    private static func bibliography(_ result: CSLResult) -> String {
        let entries = result.visibleBibliography.map { entry in
            let body: String
            if !entry.parts.isEmpty {
                body = entry.parts.map { part in
                    if part.display == .flow { return html(part.body) }
                    return part.fullWidth ? "<div class=\""+(part.indented ? "csl-indent" : "csl-block")+"\">"+html(part.body)+"</div>" :
                        "<div class=\"csl-left-margin\">"+html(part.label)+"</div><div class=\"csl-right-inline\">"+html(part.body)+"</div>"
                }.joined()
            } else if !entry.label.isEmpty {
                body = "<div class=\"csl-left-margin\">"+html(entry.label)+"</div><div class=\"csl-right-inline\">"+html(entry.body)+"</div>"
            } else { body = html(entry.body) }
            return "<div class=\"csl-entry\">"+body+"</div>"
        }.joined()
        return "<div class=\"csl-bib-body\">"+entries+"</div>"
    }
    /// A deterministic regression fingerprint, not a cryptographic source check.
    /// The driver verifies upstream bytes using SHA-256 before running Swift.
    static func fingerprint(_ string: String) -> String {
        let value = string.utf8.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return String(format:"%016llx",value)
    }
    static func report(_ observations: [CSLConformanceObservation], revision: String, fixtureTreeSHA256: String) -> CSLConformanceReport {
        var counts = Dictionary(uniqueKeysWithValues:CSLConformanceObservation.Status.allCases.map { ($0.rawValue,0) })
        var families: [String:[String:Int]] = [:]
        for value in observations {
            counts[value.status.rawValue,default:0] += 1
            families[value.family,default:[:]][value.status.rawValue,default:0] += 1
        }
        return .init(revision:revision,comparisonVersion:comparisonVersion,fixtureTreeSHA256:fixtureTreeSHA256,
                     counts:counts,families:families,observations:observations)
    }
}

/// Compare formatting as well as text. Normalize tag aliases and pretty-print
/// whitespace between block wrappers, never punctuation or significant spacing.
final class CSLHTMLComparison: NSObject, XMLParserDelegate {
    indirect enum Part { case text(String), element(Node) }
    struct Node { let tag: String; let attributes: [String:String]; var parts: [Part] = [] }
    var stack: [Node] = []
    var root: Node?
    var failure: String?
    static func canonical(_ fragment: String) throws -> String {
        guard !fragment.contains("<!"), fragment.utf8.count < 2_000_000 else {
            throw CSLConformance.NotAdapted(message:"HTML comparison does not accept declarations or oversized output.")
        }
        let xml = fragment.replacingOccurrences(of:"&nbsp;",with:"&#160;").replacingOccurrences(of:"<br>",with:"<br/>")
        let delegate = CSLHTMLComparison(), parser = XMLParser(data:Data(("<fixture-root>"+xml+"</fixture-root>").utf8))
        parser.delegate = delegate; parser.shouldResolveExternalEntities = false
        guard parser.parse(), delegate.failure == nil, let root = delegate.root else {
            throw CSLConformance.NotAdapted(message:"Output HTML cannot be represented by the XML-based comparator: \(delegate.failure ?? parser.parserError?.localizedDescription ?? "unknown error")")
        }
        return serialize(root)
    }
    static func serialize(_ node: Node) -> String {
        func escape(_ value: String) -> String {
            value.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
        }
        let block = ["fixture-root","div"].contains(node.tag)
        let hasBlocks = node.parts.contains { if case .element(let child) = $0 { return child.tag == "div" }; return false }
        let content = node.parts.map { part -> String in
            switch part {
            case .text(let text):
                if block && hasBlocks && text.allSatisfy(\.isWhitespace) { return "" }
                return escape(text)
            case .element(let child): return serialize(child)
            }
        }.joined()
        if node.tag == "fixture-root" { return content }
        let tag = ["i":"em","b":"strong"][node.tag] ?? node.tag
        let attributes = node.attributes.keys.sorted().map { " \($0)=\"\(escape(node.attributes[$0]!))\"" }.joined()
        return "<"+tag+attributes+">"+content+"</"+tag+">"
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        if stack.count > 128 { failure = "HTML nesting limit exceeded."; parser.abortParsing(); return }
        stack.append(.init(tag:name,attributes:attributes))
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        if case .text(let previous) = stack[stack.count-1].parts.last {
            stack[stack.count-1].parts.removeLast(); stack[stack.count-1].parts.append(.text(previous+string))
        } else { stack[stack.count-1].parts.append(.text(string)) }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard let node = stack.popLast() else { return }
        if stack.isEmpty { root = node } else { stack[stack.count-1].parts.append(.element(node)) }
    }
}
