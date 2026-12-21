// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Authored keys/labels stay semantic. Future import/citation processing can
/// supply the same list items without coupling bibliography databases to PDF IO.
struct BibliographyItem {
    let id: Int
    let groupID: Int
    let key: String?
    var label: String?
    let presentation: AdocBibliographyPresentation?
    var fullWidth = false
    var indented = false
    var labelRuns: [StyledRun]? = nil
}

enum BibliographyFlow {
    static func isBibliography(_ list: AdocList) -> Bool {
        (list.meta.attributes["style"] ?? list.meta.attributes["1"])?.lowercased() == "bibliography" ||
            list.meta.roles.contains { $0.lowercased() == "bibliography" }
    }

    static func blocks(_ list: AdocList, startID: Int, footnotes: FootnoteCollector, style: NativePDFStyle) throws -> [FlowBlock] {
        guard case .unordered = list.kind, !list.items.isEmpty, list.meta.options.isEmpty,
              Set(list.meta.attributes.keys).isSubset(of: ["style", "1", "collect", "order", "slot"]) else {
            throw NativePDFError.unsupported("Bibliographies require an unordered list with bibliography style and no numbering options.")
        }
        var result: [FlowBlock] = []
        if let title = list.title ?? list.meta.title {
            result.append(.init(id: startID, kind: .heading,
                runs: try SemanticFlow.runs(title.inlines, style: .bold, footnotes: footnotes)))
        }
        for item in list.items {
            guard item.title == nil, item.meta.options.isEmpty, item.meta.attributes.isEmpty else {
                throw NativePDFError.unsupported("Bibliography entries support an anchor, label, and paragraph continuations.")
            }
            let key = item.id ?? item.meta.id
            if let key {
                guard !key.isEmpty, !key.contains(where: { $0.isWhitespace || "/#".contains($0) }),
                      !key.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                    throw NativePDFError.unsupported("Bibliography keys must be nonempty local IDs without whitespace, /, or #.")
                }
            }
            let label: String?
            var labelRuns: [StyledRun]?
            if let presentation = item.bibliography {
                guard presentation.lineSpacing.isFinite, (1...100).contains(presentation.lineSpacing),
                      presentation.entrySpacing.isFinite, (0...100).contains(presentation.entrySpacing) else {
                    throw NativePDFError.unsupported("Native CSL bibliographies require valid spacing.")
                }
                let prepared = try preparedLabel(presentation.label)
                label = prepared.text; labelRuns = prepared.runs
            } else if let key {
                let text = (item.reftext ?? item.meta.reftext)?.inlines.nativeLabelText ?? key
                guard !text.isEmpty, text == text.trimmingCharacters(in: .whitespacesAndNewlines),
                      !text.contains(where: \.isNewline),
                      !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                    throw NativePDFError.unsupported("Bibliography labels must be nonempty, single-line text without outer whitespace or control characters.")
                }
                label = "[" + text + "]"
            } else { label = nil }
            let parts = item.bibliography?.parts ?? []
            if !parts.isEmpty, !item.blocks.isEmpty {
                throw NativePDFError.unsupported("Structured CSL bibliography entries cannot also have paragraph continuations.")
            }
            let partLabels = try parts.map { try preparedLabel($0.label) }
            var paragraphs = parts.isEmpty ? [item.principal] : parts.map { AdocText(inlines:$0.body) }
            for block in item.blocks {
                guard case .paragraph(let paragraph) = block, paragraph.title == nil,
                      paragraph.id == nil, paragraph.meta.attributes.isEmpty,
                      paragraph.meta.options.isEmpty else {
                    throw NativePDFError.unsupported("Bibliography continuations currently support plain paragraphs.")
                }
                paragraphs.append(paragraph.text)
            }
            let entryID = startID+result.count
            for (index, paragraph) in paragraphs.enumerated() {
                let prepared: (text: String?, runs: [StyledRun]?) = parts.isEmpty ? (index == 0 ? (label,labelRuns) : (nil,nil)) : partLabels[index]
                let partLabel = prepared.text
                let metadata = BibliographyItem(id:entryID,groupID:startID,key:key,label:partLabel,presentation:item.bibliography,
                                                fullWidth:parts.isEmpty ? false : parts[index].fullWidth,
                                                indented:parts.isEmpty ? false : parts[index].indented,labelRuns:prepared.runs)
                let runs = try SemanticFlow.runs(paragraph.inlines, style: .regular, footnotes: footnotes)
                guard runs.contains(where: { $0.footnote != nil || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                    throw NativePDFError.unsupported("Bibliography entries need nonempty paragraphs.")
                }
                var block = FlowBlock(id: startID+result.count, kind: .bibliography, runs: runs,
                    marker: partLabel, keepWithNext: index < paragraphs.count-1,
                    spacingAfter: index < paragraphs.count-1 ? style.bibliographyParagraphSpacing : item.bibliography.map { $0.entrySpacing * $0.lineSpacing * style[.bibliography as NativePDFTextRole].leading } ?? style[.bibliography as NativePDFTextRole].spaceAfter,
                    bibliography: metadata)
                if index == 0, let key {
                    block.references = [.init(id: key, label:item.bibliography?.citation.plainText() ?? label ?? key, explicitLabel: true)]
                }
                result.append(block)
            }
        }
        return result
    }
    static func resolveLabel(_ runs: [StyledRun], labels: [String:String]) throws -> (text:String,runs:[StyledRun]) {
        let resolved = try NavigationResolver.resolve(runs,labels:labels)
        let text = resolved.map(\.logicalText).joined()
        guard !text.isEmpty, !text.contains(where: \.isNewline),
              !text.unicodeScalars.contains(where:{ $0.properties.generalCategory == .control }) else {
            throw NativePDFError.unsupported("Resolved bibliography labels require nonempty single-line text without control characters.")
        }
        return (text,resolved)
    }
    private static func preparedLabel(_ source: [AdocInline]) throws -> (text: String?, runs: [StyledRun]?) {
        func supported(_ nodes: [AdocInline]) -> Bool {
            nodes.allSatisfy { node in
                switch node {
                case .text: return true
                case .math(_,_,let display,_): return !display
                case .styled(let children,_,_), .strong(let children,_), .emphasis(let children,_),
                     .mono(let children,_), .superscript(let children,_), .subscript(let children,_): return supported(children)
                case .link(_,let children,_), .xref(_,let children,_): return supported(children)
                default: return false
                }
            }
        }
        guard supported(source) else { throw NativePDFError.unsupported("Native bibliography labels support styled text, inline equations and links; display math, notes and opaque content are unsupported.") }
        let nodes = AdocInlineAlignment.resolved(source)
        let plain = nodes.allSatisfy { if case .text = $0 { true } else { false } }
        let runs = plain ? nil : try SemanticFlow.runs(nodes,style:.regular)
        let text = runs?.map(\.logicalText).joined() ?? nodes.plainText()
        guard !text.contains(where: \.isNewline), !text.unicodeScalars.contains(where:{ $0.properties.generalCategory == .control }) else {
            throw NativePDFError.unsupported("Native bibliography labels require single-line text without control characters.")
        }
        guard !text.isEmpty || runs?.contains(where:{ $0.link?.kind == .internalID }) == true else { return (nil,nil) }
        return (text,runs)
    }
}

struct BibliographyParagraph: Codable {
    let blockID: Int
    let runs: [StyledRun]
}
struct PositionedBibliographyEntry: Codable {
    let id: Int
    let groupID: Int
    let key: String?
    let label: String?
    let paragraphs: [BibliographyParagraph]
    let lineIndices: [Int]
}

enum BibliographyGeometry {
    /// Record after page numbering, duplex translation, and endnote placement so
    /// entry references always describe final PDF coordinates and page indices.
    static func record(in layout: inout PageLayout, blocks: [FlowBlock]) {
        layout.bibliographyEntries = []
        var order: [Int] = [], grouped: [Int: [FlowBlock]] = [:]
        for block in blocks {
            guard let entry = block.bibliography else { continue }
            if grouped[entry.id] == nil { order.append(entry.id) }
            grouped[entry.id, default: []].append(block)
        }
        for id in order {
            let values = grouped[id]!
            let entry = values[0].bibliography!
            let ids = Set(values.map(\.id))
            layout.bibliographyEntries.append(.init(id: entry.id, groupID: entry.groupID, key: entry.key, label: entry.label,
                paragraphs: values.map { .init(blockID: $0.id, runs: $0.runs) },
                lineIndices: layout.lines.indices.filter { ids.contains(layout.lines[$0].blockID) }))
        }
    }
}
