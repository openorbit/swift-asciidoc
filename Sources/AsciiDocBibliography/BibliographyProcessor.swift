// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

public struct CSLBibliographyContext: Sendable {
    public var category: String?
    public var style: CSLStyle
    public var includeUncited: Bool
    public init(category: String? = nil, style: CSLStyle, includeUncited: Bool = false) {
        self.category = category; self.style = style; self.includeUncited = includeUncited
    }
}

/// Shared semantic processing; no PDF, HTML, or DocBook dependencies, executable
/// invocation, JavaScript runtime, or network access.
public struct BibliographyProcessor: Sendable {
    public let catalog: CSLCatalog
    public let contexts: [CSLBibliographyContext]
    public init(catalog: CSLCatalog, contexts: [CSLBibliographyContext]) {
        self.catalog = catalog; self.contexts = contexts
    }
    private static func key(_ category: String?) -> String { category ?? "" }
    private static func anchor(_ category: String?, _ id: String) -> String {
        func hex(_ s: String) -> String { s.utf8.map { String(format:"%02x",$0) }.joined() }
        return "csl-"+hex(key(category))+"-"+hex(id)
    }
    public func process(_ document: AdocDocument) throws -> AdocDocument {
        guard Set(contexts.map { Self.key($0.category) }).count == contexts.count else { throw CSLError("Duplicate CSL bibliography categories.") }
        var cited: [(context:Int, citation:CSLCitation, name:String, note:CSLNoteLocation?)] = []
        let notes = CSLNoteTracker()
        var requests: [AdocBlockMacro] = []
        var groups: [String:Int] = [:]
        for (index,context) in contexts.enumerated() { groups[Self.key(context.category)] = index }
        let lookup = Dictionary(uniqueKeysWithValues:catalog.items.map { ($0.id,$0) })
        var collector = CSLDocumentWalk(inline: { name,target,body,_ in
            guard ["cite","citenp","bibitem"].contains(name) else { return nil }
            guard name != "citenp" else { throw CSLError("Narrative citenp citations are not implemented by the initial CSL subset.") }
            var citation = try Self.parseCitation(body)
            citation.recordsHistory = name != "bibitem"
            if name == "bibitem", citation.items.count != 1 { throw CSLError("bibitem takes exactly one reference.") }
            var matches: [Int] = []
            for (index,context) in contexts.enumerated() {
                if let target, Self.key(context.category) != target { continue }
                if citation.items.allSatisfy({ item in
                    guard let record = lookup[item.id] else { return false }
                    return context.category.map { record.categories.contains($0) } ?? true
                }) { matches.append(index) }
            }
            guard matches.count == 1, let index = matches.first else {
                throw CSLError("Unknown or ambiguous CSL citation \(body). Use cite:category[...] when multiple bibliography contexts match.")
            }
            let note = name == "cite" ? (notes.current ?? (contexts[index].style.citationClass == .note ? notes.generated() : nil)) : nil
            cited.append((index,citation,name,note)); return nil
        },macro: { macro in
            if macro.name == "bibliography" { requests.append(macro) }
            return nil
        })
        collector.note = { ref, entering in
            if entering { notes.enter() } else { notes.leave(ref:ref) }
        }
        _ = try collector.document(document)
        var citesPerNote: [Int:Int] = [:]
        for cite in cited where cite.citation.recordsHistory {
            if let note = cite.note, note.index > 0 { citesPerNote[note.index,default:0] += cite.citation.items.count }
        }
        for index in cited.indices {
            let noteIndex = cited[index].note?.index ?? 0
            cited[index].citation.noteIndex = noteIndex
            cited[index].citation.noteHasMultipleCites = (citesPerNote[noteIndex] ?? 0) > 1
        }
        var requested = Set<Int>()
        for request in requests {
            guard Set(request.attributes.keys).isSubset(of:["category","style","parent-style","include"]), request.target?.isEmpty ?? true,
                  let group = groups[Self.key(request.attributes["category"])], requested.insert(group).inserted else {
                throw CSLError("Each CSL category needs one bibliography::[] location, with category/style/parent-style/include attributes only.")
            }
            guard contexts[group].style.hasBibliography else { throw CSLError("This CSL style has no bibliography layout; omit bibliography::[].") }
            if let include = request.attributes["include"], !["all","cited"].contains(include) { throw CSLError("CSL bibliography include must be all or cited.") }
        }
        for cite in cited where cite.name == "bibitem" && !requested.contains(cite.context) { throw CSLError("bibitem needs a bibliography::[] location and a style with a bibliography layout.") }
        var formatted: [Int:CSLResult] = [:]
        var byOccurrence: [Int:[AdocInline]] = [:]
        for (index,context) in contexts.enumerated() where requested.contains(index) || cited.contains(where: { $0.context == index }) {
            let occurrences = cited.indices.filter { cited[$0].context == index }
            let request = requests.first { Self.key($0.attributes["category"]) == Self.key(context.category) }
            let items = catalog.items.filter { item in context.category.map { item.categories.contains($0) } ?? true }
            let result = try context.style.format(items:items,citations:occurrences.map { cited[$0].citation },
                includeUncited:context.includeUncited || request?.attributes["include"] == "all",
                includeBibliography:requested.contains(index),
                destination: { Self.anchor(context.category,$0) })
            formatted[index] = result
            let publicationCitations = result.visibleCitations
            for (local,occurrence) in occurrences.enumerated() {
                if cited[occurrence].name == "bibitem" {
                    let id = cited[occurrence].citation.items[0].id
                    let raw = result.bibliography.first { $0.id == id }!
                    let entry = raw.publicationForm ?? raw
                    byOccurrence[occurrence] = entry.label + (entry.label.isEmpty ? [] : [.text(" ",span:nil)]) + entry.body
                } else { byOccurrence[occurrence] = publicationCitations[local] }
            }
        }
        var occurrence = 0
        return try CSLDocumentWalk(inline: { name,_,_,inNote in
            guard ["cite","bibitem","citenp"].contains(name) else { return nil }
            defer { occurrence += 1 }
            let content = byOccurrence[occurrence]!
            if name == "cite", contexts[cited[occurrence].context].style.citationClass == .note, !inNote {
                return [.footnote(content:content,ref:nil,id:nil,span:nil)]
            }
            return content
        },macro: { request in
            guard request.name == "bibliography" else { return nil }
            let group = groups[Self.key(request.attributes["category"])]!
            let context = contexts[group], result = formatted[group]!
            var meta = request.meta
            meta.attributes["style"] = "bibliography"
            if meta.attributes["slot"] == nil { meta.attributes["slot"] = "main" }
            guard !result.bibliography.isEmpty else { throw CSLError("CSL bibliography has no selected entries. Use include=all to include uncited records.") }
            let items = result.visibleBibliography.map { entry in
                var item = AdocListItem(marker:"*",principal:.init(inlines:entry.body),id:Self.anchor(context.category,entry.id))
                item.bibliography = .init(label:entry.label,citation:entry.citation,hangingIndent:context.style.hangingIndent,
                    lineSpacing:context.style.lineSpacing,entrySpacing:context.style.entrySpacing,parts:entry.parts,alignment:context.style.alignment)
                return item
            }
            return .list(.init(kind:.unordered(marker:"*"),items:items,id:request.id,title:request.title,reftext:request.reftext,meta:meta,span:request.span))
        }).document(document)
    }
    public static func parseCitation(_ body: String) throws -> CSLCitation {
        var items: [CSLCitationItem] = []
        var pieces: [String] = [], buffer = "", depth = 0
        for character in body {
            if character == "(" { depth += 1 }
            if character == ")" { depth -= 1 }
            guard (0...1).contains(depth) else { throw CSLError("Malformed CSL citation locator: \(body).") }
            if character == "," && depth == 0 { pieces.append(buffer); buffer = "" } else { buffer.append(character) }
        }
        guard depth == 0 else { throw CSLError("Unclosed CSL citation locator: \(body).") }
        pieces.append(buffer)
        for raw in pieces {
            let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            var id = text, locator: String?
            if let start = text.firstIndex(of:"(") {
                guard text.last == ")" else { throw CSLError("A citation locator must follow its reference key.") }
                id = String(text[..<start]).trimmingCharacters(in:.whitespaces)
                locator = String(text[text.index(after:start)..<text.index(before:text.endIndex)]).trimmingCharacters(in:.whitespaces)
                guard locator?.isEmpty == false else { throw CSLError("Empty CSL citation locator.") }
            }
            guard !id.isEmpty else { throw CSLError("Empty CSL reference key.") }
            items.append(.init(id:id,locator:locator))
        }
        return .init(items:items)
    }

    /// Document configuration is deliberately separate from JSON decoding. All
    /// files are local and paths resolve against the document, not a subprocess.
    public static func prepare(_ document: AdocDocument, sourceURL: URL? = nil) throws -> AdocDocument {
        guard document.typedAttributes["csl-files"] != nil || (document.attributes["csl-files"] ?? nil) != nil else { return document }
        var requests: [AdocBlockMacro] = [], hasCitations = false
        _ = try CSLDocumentWalk(inline: { name,_,_,_ in if ["cite","citenp","bibitem"].contains(name) { hasCitations = true }; return nil },macro: { macro in if macro.name == "bibliography" { requests.append(macro) }; return nil }).document(document)
        if requests.isEmpty && !hasCitations { return document }
        let inferred = document.span?.start.fileStack?.frames.last ?? document.header?.location?.start.file?.last
        let source = sourceURL ?? inferred.map { URL(fileURLWithPath:$0) }
        let base = source?.deletingLastPathComponent() ?? URL(fileURLWithPath:FileManager.default.currentDirectoryPath,isDirectory:true)
        func local(_ path: String) throws -> URL {
            guard !path.isEmpty, !path.contains("://") else { throw CSLError("CSL inputs must be local file paths.") }
            return URL(fileURLWithPath:path,relativeTo:base).standardizedFileURL
        }
        let paths = try sourcePaths(document)!
        let catalog = try CSLCatalog(sources:paths.map { path in try CSLSource(name:path,data:Data(contentsOf:local(path))) })
        let configurations: [AdocBlockMacro?] = requests.isEmpty ? [nil] : requests.map { $0 }
        let contexts = try configurations.map { request -> CSLBibliographyContext in
            guard let path = request?.attributes["style"] ?? document.attributes["csl-style"] ?? nil else { throw CSLError("Set csl-style or a bibliography style attribute to a local .csl file.") }
            let locale = document.attributes["csl-locale"] ?? nil
            let localeXML = try (document.attributes["csl-locale-file"] ?? nil).map { try String(contentsOf:local($0),encoding:.utf8) }
            let parentPath = request?.attributes["parent-style"] ?? document.attributes["csl-parent-style"] ?? nil
            let resolver: ((String) throws -> String)? = parentPath.map { path in
                { _ in try String(contentsOf:local(path),encoding:.utf8) }
            }
            let style = try CSLStyle(xml:String(contentsOf:local(path),encoding:.utf8),locale:locale,localeXML:localeXML,parentStyleResolver:resolver)
            return .init(category:request?.attributes["category"],style:style)
        }
        return try Self(catalog:catalog,contexts:contexts).process(document)
    }

    /// XAD owns structured attribute parsing. Consume its typed JSON5 tree;
    /// ordinary AsciiDoc can supply one literal path without a list grammar.
    static func sourcePaths(_ document: AdocDocument) throws -> [String]? {
        let paths: [String]
        if let value = document.typedAttributes["csl-files"] {
            guard case .array(let values) = value else {
                throw CSLError("csl-files must be an XAD JSON5 array of file path strings.")
            }
            paths = try values.map { value in
                guard case .string(let path) = value else {
                    throw CSLError("Every csl-files array element must be a file path string.")
                }
                return path
            }
        } else if let raw = document.attributes["csl-files"] ?? nil {
            let first = raw.trimmingCharacters(in:.whitespacesAndNewlines).first
            if first == "[" || first == "{" {
                guard document.xadOptions.enabled else {
                    throw CSLError("Structured csl-files attributes require XAD parsing; enable --xad or XADOptions(enabled: true).")
                }
                throw CSLError("csl-files must be a valid XAD JSON5 array of file path strings.")
            }
            paths = [raw]
        } else { return nil }
        guard !paths.isEmpty, paths.allSatisfy({ !$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }) else {
            throw CSLError("csl-files needs at least one nonempty CSL-JSON file path.")
        }
        return paths
    }
}

/// Assign after visiting content, matching document footnote resolution (including
/// nested definitions and forward/repeated named references). Locations are shared
/// so citations collected inside a note receive its eventual number.
private final class CSLNoteLocation {
    var index = 0
}
private final class CSLNoteTracker {
    var next = 1
    var references: [String:Int] = [:]
    var stack: [CSLNoteLocation] = []
    var current: CSLNoteLocation? { stack.last }
    func assign(_ location: CSLNoteLocation, ref: String? = nil) {
        if let ref, let index = references[ref] { location.index = index; return }
        location.index = next; next += 1
        if let ref { references[ref] = location.index }
    }
    func generated() -> CSLNoteLocation {
        let location = CSLNoteLocation(); assign(location); return location
    }
    func enter() { stack.append(CSLNoteLocation()) }
    func leave(ref: String?) { assign(stack.removeLast(),ref:ref) }
}
