// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct RegisteredObject: Codable, Equatable {
    let id: String
    var blockID: Int
    let kind: String
    let title: String
    let level: Int
    let startsSection: Bool
    let collection: String?
    let order: Double
    let canShowLabel: Bool
    var referenceIDs: [String] = []
    var counter: String? = nil
    var number: Int? = nil
    var label: String? = nil
    var listed: Bool { kind == "heading" || !title.isEmpty || collection != nil }
    var displayTitle: String {
        guard let label, !label.isEmpty else { return title }
        return title.isEmpty ? label : label + (kind == "heading" ? " " : ": ") + title
    }
}

struct PositionedRegisteredObject: Codable, Equatable {
    let object: RegisteredObject
    var page: Int
    let column: Int
    var x: Double
    let top: Double
}

struct GeneratedListRequest {
    let source: String
    let title: String
    let levels: Int
    init(_ macro: AdocBlockMacro) throws {
        let attributes = macro.meta.attributes.merging(macro.attributes, uniquingKeysWith: { _, value in value })
        let source = macro.name == "toc" ? "heading" : (macro.target ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty, Set(attributes.keys).isSubset(of: ["title", "levels"]), macro.meta.options.isEmpty,
              macro.name != "toc" || (macro.target ?? "").isEmpty,
              let levels = Int(attributes["levels"] ?? "6"), (1...32).contains(levels),
              source == "heading" || attributes["levels"] == nil else {
            throw NativePDFError.unsupported("Generated lists use toc::[title=...,levels=...] or listof::source[title=...].")
        }
        self.source = source; self.levels = levels
        let names = ["heading": "Contents", "figure": "List of figures", "listing": "List of listings", "table": "List of tables", "equation": "List of equations"]
        title = macro.title?.inlines.plainText() ?? attributes["title"] ?? names[source] ?? "List of \(source)"
        guard !title.isEmpty else { throw NativePDFError.unsupported("A generated list needs a title.") }
    }
}

struct GeneratedEntry {
    let listID: Int
    let objectID: String
    let depth: Int
    let targetPage: Int
    let numberColumnWidth: Double
    var targetLabel: String? = nil
}

struct PositionedGeneratedEntry: Codable, Equatable {
    let listID: Int
    let objectID: String
    let labelLineIndices: [Int]
    let numberLineIndex: Int
    let displayedPage: Int
    var displayedLabel: String? = nil
    let numberColumnWidth: Double
}

struct GenerationReport: Codable {
    let passes: Int
    let stabilized: Bool
    let warnings: [String]
}

struct CounterConfiguration {
    struct Policy { let withinSection: Bool; let start: Int; let format: String }
    var policies: [String: Policy] = [:]
    var mapping: [String: String] = [:]
    var placement: [String: String] = [:]
    var hiddenLabels: Set<String> = []
    var warnings: [String] = []

    static func resolve(_ document: AdocDocument) throws -> Self {
        var result = Self()
        _ = try CaptionPolicies.resolve(document, base: [:])
        func object(_ value: XADAttributeValue, path: String) throws -> [String: XADAttributeValue] {
            guard case .dictionary(let values) = value else { throw NativePDFError.unsupported("\(path) must be an XAD dictionary.") }
            return values
        }
        func attribute(_ name: String) throws -> [String: XADAttributeValue]? {
            if let value = document.typedAttributes[name] { return try object(value, path: name) }
            if (document.attributes[name] ?? nil) != nil { throw NativePDFError.unsupported("\(name) requires valid typed XAD attributes; parse with XAD enabled.") }
            return nil
        }
        func string(_ value: XADAttributeValue, path: String) throws -> String {
            guard case .string(let text) = value else { throw NativePDFError.unsupported("\(path) must be a string.") }
            return text
        }
        for (name, value) in (try attribute("counters") ?? [:]).sorted(by: { $0.key < $1.key }) {
            let values = try object(value, path: "counters.\(name)")
            guard !name.isEmpty, Set(values.keys).isSubset(of: ["within", "start", "format"]) else {
                throw NativePDFError.unsupported("Counter definitions accept within/start/format.")
            }
            let scope = try values["within"].map { try string($0, path: "counter scope") } ?? "doc"
            if scope != "doc" && scope != "section" { result.warnings.append("Unknown counter scope \(scope) for \(name); using doc.") }
            let start: Int
            if let value = values["start"] {
                guard case .number(let number) = value, let integer = Int(exactly: number) else {
                    throw NativePDFError.unsupported("Counter start must be a finite, representable integer.")
                }
                start = integer
            } else { start = 1 }
            let format = try values["format"].map { try string($0, path: "counter format") } ?? "{n}"
            let literal = format.replacingOccurrences(of: "{n}", with: "")
            guard !format.isEmpty, !literal.contains("{"), !literal.contains("}") else {
                throw NativePDFError.unsupported("Counter formats support {n} and literal text only.")
            }
            result.policies[name] = .init(withinSection: scope == "section", start: start, format: format)
        }
        for (kind, value) in try attribute("counter-map") ?? [:] {
            let name = try string(value, path: "counter-map.\(kind)")
            guard name != "page" else { throw NativePDFError.unsupported("The page counter is reserved for physical page labels.") }
            guard !kind.isEmpty, result.policies[name] != nil else { throw NativePDFError.unsupported("Counter mapping \(kind) refers to an undefined counter: \(name)") }
            result.mapping[kind] = name
        }
        for (kind, value) in try attribute("counter-placement") ?? [:] {
            let placement = try string(value, path: "counter-placement.\(kind)")
            guard ["prefix", "none"].contains(placement) else { throw NativePDFError.unsupported("Native counter placement supports prefix or none.") }
            result.placement[kind] = placement
        }
        for (kind, value) in try attribute("objects") ?? [:] {
            let values = try object(value, path: "objects.\(kind)")
            guard Set(values.keys).isSubset(of: ["label", "caption"]) else {
                throw NativePDFError.unsupported("Object presentation supports label and caption policies; margin labels remain unsupported.")
            }
            if let label = values["label"] {
                let values = try object(label, path: "objects.\(kind).label")
                guard Set(values.keys).isSubset(of: ["show", "style"]) else { throw NativePDFError.unsupported("Object labels support show/style only.") }
                if let show = values["show"] {
                    guard case .bool(let visible) = show else { throw NativePDFError.unsupported("Label show must be a boolean.") }
                    if !visible { result.hiddenLabels.insert(kind) }
                }
                if let style = values["style"] {
                    let style = try string(style, path: "label style")
                    guard ["prefix", "none"].contains(style) else { throw NativePDFError.unsupported("Object label style supports prefix or none.") }
                    if style == "none" { result.hiddenLabels.insert(kind) }
                }
            }
        }
        return result
    }

    @discardableResult
    func apply(to blocks: inout [FlowBlock]) throws -> [NoteNumberAssignment] {
        var values: [String: Int] = [:]
        var scope = "preamble"
        var numbered: [String: NoteNumberAssignment] = [:]
        var assignments: [NoteNumberAssignment] = []
        if placement["footnote"] == "none" || hiddenLabels.contains("footnote") {
            throw NativePDFError.unsupported("Note labels must remain visible for references and back-links.")
        }
        func next(_ name: String, policy: Policy) throws -> Int {
            let number: Int
            if let previous = values[name] {
                let (value, overflow) = previous.addingReportingOverflow(1)
                guard !overflow else { throw NativePDFError.unsupported("Counter overflow: \(name)") }
                number = value
            } else { number = policy.start }
            values[name] = number
            return number
        }
        func numberNotes(_ runs: inout [StyledRun]) throws {
            guard let name = mapping["footnote"], let policy = policies[name] else { return }
            for index in runs.indices {
                guard var reference = runs[index].footnote else { continue }
                let original = reference.noteID
                let key = policy.withinSection ? "\(original)/\(scope)" : original
                let assignment: NoteNumberAssignment
                if let existing = numbered[key] { assignment = existing }
                else {
                    let number = try next(name, policy: policy)
                    let label = policy.format.replacingOccurrences(of: "{n}", with: String(number))
                    guard !label.isEmpty, label == label.trimmingCharacters(in: .whitespacesAndNewlines),
                          !label.contains(where: \.isNewline),
                          !label.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                        throw NativePDFError.unsupported("Note counter labels must be nonempty single-line text without outer whitespace or control characters.")
                    }
                    assignment = .init(definitionID: original,
                        id: policy.withinSection ? "note-\(original)-\(scope)" : original,
                        number: number, label: label, counter: name, ordinal: assignments.count + 1)
                    numbered[key] = assignment; assignments.append(assignment)
                }
                reference.noteID = assignment.id; reference.number = assignment.number
                reference.numberLabel = assignment.label; reference.counter = name
                runs[index].text = assignment.label; runs[index].footnote = reference
            }
        }
        for blockIndex in blocks.indices {
            if blocks[blockIndex].objects.contains(where: \.startsSection) {
                scope = "section-\(blocks[blockIndex].id)"
                for (name, policy) in policies where policy.withinSection { values[name] = nil }
            }
            for index in blocks[blockIndex].objects.indices {
                var item = blocks[blockIndex].objects[index]
                let key = item.collection.flatMap { mapping[$0] == nil ? nil : $0 } ?? item.kind
                if let name = mapping[key], let policy = policies[name] {
                    let number = try next(name, policy: policy)
                    item.counter = name; item.number = number
                    item.label = policy.format.replacingOccurrences(of: "{n}", with: String(number))
                    let placementKey = ["figure", "listing", "literal", "table", "equation"].contains(item.kind) ? item.kind + "-caption" : key
                    let visible = placement[placementKey] != "none" && !hiddenLabels.contains(item.kind) && !hiddenLabels.contains(key)
                    if item.canShowLabel, visible, let first = blocks[blockIndex].runs.first, let label = item.label {
                        blocks[blockIndex].runs.insert(.init(text: label + (item.kind == "heading" ? " " : ": "), style: first.style), at: 0)
                    }
                    for reference in blocks[blockIndex].references.indices where item.referenceIDs.contains(blocks[blockIndex].references[reference].id) && !blocks[blockIndex].references[reference].explicitLabel {
                        blocks[blockIndex].references[reference].label = item.displayTitle
                    }
                }
                blocks[blockIndex].objects[index] = item
            }
            try numberNotes(&blocks[blockIndex].runs)
            if var table = blocks[blockIndex].table, var rows = table.cellRuns {
                for row in rows.indices {
                    for cell in rows[row].indices { try numberNotes(&rows[row][cell]) }
                }
                table.cellRuns = rows; blocks[blockIndex].table = table
            }
        }
        return assignments
    }
}

enum GeneratedContent {
    static func selected(_ request: GeneratedListRequest, from objects: [RegisteredObject], counters: CounterConfiguration) throws -> [RegisteredObject] {
        let known = ["heading", "figure", "listing", "literal", "table", "equation", "paragraph", "list"]
        guard known.contains(request.source) || counters.policies[request.source] != nil ||
                objects.contains(where: { $0.collection == request.source }) else {
            throw NativePDFError.unsupported("Unknown generated-list source: \(request.source)")
        }
        var result = objects.filter { item in
            item.listed && (item.kind == request.source || item.collection == request.source || item.counter == request.source) &&
                (item.kind != "heading" || item.level <= request.levels)
        }
        if request.source != "heading" { result.sort { $0.order == $1.order ? $0.blockID < $1.blockID : $0.order < $1.order } }
        return result
    }

    static func layout(_ base: [FlowBlock], fonts: FontCatalog, images: ImageCatalog?, style: NativePDFStyle,
                       geometry: PageGeometry, counters: CounterConfiguration, maximumPasses: Int, notePlacement: NativePDFNotePlacement = .footnotes, pageFootnotes: Bool = false, maximumPageNotePasses: Int = 128, numbering: NativePDFPageNumbering = .init(), book: BookLayoutPlan? = nil, hyphenator: NativePDFHyphenator? = nil) throws -> PageLayout {
        guard (1...32).contains(maximumPasses) else { throw NativePDFError.unsupported("Maximum layout passes must be 1...32.") }
        let objects = base.flatMap(\.objects)
        let hasLists = base.contains { $0.generatedList != nil }
        var previous: [String: PositionedRegisteredObject] = [:]
        var previousSignature: Data?
        var seen: Set<Data> = []
        var previousLabels = [try (book?.options.frontMatterNumbering ?? numbering).label(page: 0)]
        var warnings = counters.warnings
        for block in base { warnings += block.registryWarnings }
        for pass in 1...(hasLists ? maximumPasses : 1) {
            var nextID = (base.map(\.id).max() ?? -1) + 1
            var expanded: [FlowBlock] = []
            let candidates = previousLabels + [try numbering.label(page: 0)]
            let numberWidth = candidates.map { fonts[.regular].pdf.width(of: $0, size: style[.contentsEntry].size) }.max() ?? 0
            for block in base {
                guard let request = block.generatedList else { expanded.append(block); continue }
                var heading = FlowBlock(id: block.id, kind: .heading, runs: [.init(text: request.title, style: .bold)])
                heading.references = block.references
                heading.footnotes = block.footnotes
                expanded.append(heading)
                let selected = try selected(request, from: objects, counters: counters)
                if selected.isEmpty {
                    expanded.append(.init(id: nextID, kind: .paragraph, runs: [.init(text: "No entries.", style: .regular)])); nextID += 1
                }
                for object in selected {
                    guard !object.displayTitle.isEmpty else { throw NativePDFError.unsupported("A collected object needs a title or counter label: \(object.id)") }
                    let target = LinkTarget(kind: .registryID, value: object.id)
                    expanded.append(.init(id: nextID, kind: .generatedEntry,
                        runs: [.init(text: object.displayTitle, style: .regular, link: target)],
                        generatedEntry: .init(listID: block.id, objectID: object.id,
                            depth: request.source == "heading" ? max(0, object.level - 1) : 0,
                            targetPage: (previous[object.id]?.page ?? 0) + 1, numberColumnWidth: numberWidth,
                            targetLabel: previousLabels[previous[object.id]?.page ?? 0])))
                    nextID += 1
                }
            }
            var result: PageLayout
            if pageFootnotes {
                result = try PageFootnoteLayout(fonts: fonts, images: images, style: style, maximumPasses: maximumPageNotePasses, hyphenator: hyphenator).layout(expanded, geometry: geometry)
            } else {
                result = try Paginator(fonts: fonts, imageCatalog: images, style: style, notePlacement: notePlacement, hyphenator: hyphenator).layout(expanded, geometry: geometry)
            }
            try book?.align(&result, fonts: fonts)
            try PageSequences.resolve(&result, numbering: numbering, book: book, fonts: fonts)
            for object in objects {
                guard let start = NavigationResolver.start(object.blockID, layout: result, fonts: fonts) else {
                    throw NativePDFError.unsupported("Registered object has no rendered destination: \(object.id)")
                }
                result.registeredObjects.append(.init(object: object, page: start.page, column: start.column, x: start.x, top: start.top))
            }
            let positions = Dictionary(uniqueKeysWithValues: result.registeredObjects.map { ($0.object.id, $0) })
            let labelsMatch = result.generatedEntries.allSatisfy {
                guard let target = positions[$0.objectID] else { return false }
                let label = result.pageLabels[target.page]
                return $0.displayedPage == target.page + 1 && $0.displayedLabel == label
            }
            struct Signature: Encodable {
                let objects: [PositionedRegisteredObject]
                let pageCount: Int
                let pageLabels: [String]
                let blankPages: [Int]
                let lines: [PositionedLine]
            }
            // Page text is checked against actual destinations separately. Its
            // glyph positions remain in the signature, including digit growth.
            let lines = result.lines.filter { $0.kind != .generatedPageNumber }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let signature = try encoder.encode(Signature(objects: result.registeredObjects, pageCount: result.pageCount, pageLabels: result.pageLabels, blankPages: result.blankPages, lines: lines))
            if !hasLists || (signature == previousSignature && labelsMatch) {
                result.generation = .init(passes: pass, stabilized: true, warnings: warnings)
                return result
            }
            guard seen.insert(signature).inserted else { throw NativePDFError.layoutDidNotConverge(pass) }
            previousSignature = signature; previous = positions; previousLabels = result.pageLabels
        }
        throw NativePDFError.layoutDidNotConverge(maximumPasses)
    }
}
