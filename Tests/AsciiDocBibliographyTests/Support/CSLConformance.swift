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
    struct Fixture {
        let mode: String
        let style: String
        let input: [CSLValue]
        let expected: String
        let clusters: [CSLCitation]?
        init(_ object: [String:CSLValue]) throws {
            let known: Set<String> = ["abbreviations","bibentries","bibsection","citation_items","citations","csl","input","mode","result","tags","version"]
            guard Set(object.keys).isSubset(of:known), let mode = object["mode"]?.string,
                  ["citation","bibliography"].contains(mode), let style = object["csl"]?.string,
                  let input = object["input"]?.array, let expected = object["result"]?.string else {
                throw NotAdapted(message:"Unknown or malformed upstream fixture fields/mode.")
            }
            for field in ["abbreviations","bibentries","bibsection","citations","tags"] {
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
        }
        static func item(_ value: CSLValue) throws -> CSLCitationItem {
            let keys: Set<String> = ["id","locator","label","prefix","suffix"]
            guard let object = value.object, Set(object.keys).isSubset(of:keys), let id = object["id"]?.scalar else {
                throw NotAdapted(message:"Citation item fields exceed the current id/locator/label/prefix/suffix API.")
            }
            for field in ["label","prefix","suffix"] {
                if let value = object[field], value.string == nil { throw NotAdapted(message:"Citation \(field) must be a string.") }
            }
            if let locator = object["locator"], locator.scalar == nil { throw NotAdapted(message:"Citation locator must be string/numeric.") }
            return .init(id:id,locator:object["locator"]?.scalar,label:object["label"]?.string ?? "page",
                         prefix:object["prefix"]?.string ?? "",suffix:object["suffix"]?.string ?? "")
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
            let style = try CSLStyle(xml:fixture.style)
            stage = "input"
            let items = try fixture.input.map { value -> CSLItem in
                guard let fields = value.object else { throw NotAdapted(message:"A fixture item is not an object.") }
                return try .init(fields:fields)
            }
            stage = "format"
            let clusters = fixture.clusters ?? [.init(items:items.map { .init(id:$0.id) })]
            let result = try style.format(items:items,citations:clusters,includeUncited:true)
            let actual: String
            if mode == "citation" {
                actual = result.citations.map(html).joined(separator:"\n")
            } else {
                actual = bibliography(result)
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
    private static func html(_ nodes: [AdocInline]) -> String {
        // Upstream fixtures disable optional citation hyperlinks. Remove only
        // generated semantic xref wrappers, retaining their formatting/content.
        func unlinked(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.flatMap { node in
                switch node {
                case .xref(_,let children,_): return unlinked(children)
                case .strong(let xs,let span): return [.strong(unlinked(xs),span:span)]
                case .emphasis(let xs,let span): return [.emphasis(unlinked(xs),span:span)]
                case .superscript(let xs,let span): return [.superscript(unlinked(xs),span:span)]
                case .subscript(let xs,let span): return [.subscript(unlinked(xs),span:span)]
                default: return [node]
                }
            }
        }
        return HtmlInlineRenderer().render(unlinked(nodes),context:.init())
    }
    private static func bibliography(_ result: CSLResult) -> String {
        let entries = result.bibliography.map { entry in
            let body: String
            if !entry.label.isEmpty {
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
