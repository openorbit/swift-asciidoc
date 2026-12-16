//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

import Foundation
import AsciiDocCore

/// Result of a footnote resolution pass.
public struct FootnoteResolution {
    /// The document with footnote IDs assigned.
    public let document: AdocDocument
    /// The collected definitions, ordered by ID.
    public let definitions: [FootnoteDefinition]
}

/// A footnote definition extracted from the document.
public struct FootnoteDefinition: Sendable, Equatable {
    public let id: Int
    /// The content of the footnote.
    public let content: [AdocInline]
}

public final class FootnoteResolver {
    public init() {}

    public func resolve(_ document: AdocDocument) -> FootnoteResolution {
        var collected: [FootnoteDefinition] = []
        var nextId = 1
        var refs: [String: Int] = [:]
        var idToIndex: [Int: Int] = [:] // Map ID -> Index in collected

        var header = document.header
        if let title = header?.title {
            header?.title = resolveText(title, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex)
        }
        let newBlocks = document.blocks.map { resolveBlock($0, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex) }
        
        let newDoc = AdocDocument(
            attributes: document.attributes,
            typedAttributes: document.typedAttributes,
            header: header,
            blocks: newBlocks,
            warnings: document.warnings,
            span: document.span,
            xadOptions: document.xadOptions
        )
        
        return FootnoteResolution(document: newDoc, definitions: collected)
    }

    private func resolveBlock(_ block: AdocBlock, collected: inout [FootnoteDefinition], nextId: inout Int, refs: inout [String: Int], idToIndex: inout [Int: Int]) -> AdocBlock {
        func text(_ value: AdocText) -> AdocText {
            resolveText(value, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex)
        }
        func optional(_ value: AdocText?) -> AdocText? { value.map(text) }
        func blocks(_ values: [AdocBlock]) -> [AdocBlock] {
            values.map { resolveBlock($0, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex) }
        }
        switch block {
        case .section(var x):
            x.title = text(x.title); x.blocks = blocks(x.blocks); return .section(x)
        case .paragraph(var x):
            x.title = optional(x.title); x.text = text(x.text); return .paragraph(x)
        case .list(var x):
            x.title = optional(x.title)
            x.items = x.items.map { item in
                var item = item
                item.title = optional(item.title); item.principal = text(item.principal); item.blocks = blocks(item.blocks)
                return item
            }; return .list(x)
        case .dlist(var x):
            x.title = optional(x.title)
            x.items = x.items.map { item in
                var item = item
                item.term = text(item.term); item.principal = optional(item.principal)
                item.title = optional(item.title); item.blocks = blocks(item.blocks)
                return item
            }; return .dlist(x)
        case .table(var x):
            x.title = optional(x.title)
            x.rows = x.rows.map { row in
                var row = row
                row.cells = row.cells.map { cell in
                    var cell = cell
                    // Resolve semantic cells produced by preprocessing. Legacy raw
                    // cell strings and literal/source content remain untouched.
                    if let inlines = cell.inlines {
                        cell.inlines = resolveInlines(inlines, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex)
                    }
                    return cell
                }; return row
            }; return .table(x)
        case .admonition(var x):
            x.title = optional(x.title); x.blocks = blocks(x.blocks); return .admonition(x)
        case .example(var x):
            x.title = optional(x.title); x.blocks = blocks(x.blocks); return .example(x)
        case .sidebar(var x):
            x.title = optional(x.title); x.blocks = blocks(x.blocks); return .sidebar(x)
        case .quote(var x):
            x.title = optional(x.title); x.attribution = optional(x.attribution)
            x.citetitle = optional(x.citetitle); x.blocks = blocks(x.blocks); return .quote(x)
        case .open(var x):
            x.title = optional(x.title); x.blocks = blocks(x.blocks); return .open(x)
        case .verse(var x):
            x.title = optional(x.title); x.text = optional(x.text); x.blocks = blocks(x.blocks); return .verse(x)
        case .listing(var x):
            x.title = optional(x.title); return .listing(x)
        case .literalBlock(var x):
            x.title = optional(x.title); return .literalBlock(x)
        case .math(var x):
            x.title = optional(x.title); return .math(x)
        case .blockMacro(var x):
            x.title = optional(x.title); return .blockMacro(x)
        case .discreteHeading(var x):
            x.title = text(x.title); return .discreteHeading(x)
        }
    }

    private func resolveText(_ text: AdocText, collected: inout [FootnoteDefinition], nextId: inout Int, refs: inout [String: Int], idToIndex: inout [Int: Int]) -> AdocText {
        let newInlines = resolveInlines(text.inlines, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex)
        return AdocText(inlines: newInlines, span: text.span)
    }

    private func resolveInlines(_ inlines: [AdocInline], collected: inout [FootnoteDefinition], nextId: inout Int, refs: inout [String: Int], idToIndex: inout [Int: Int]) -> [AdocInline] {
        return inlines.map { node in
            switch node {
            case .footnote(let content, let ref, _, let span):
                var idToUse: Int
                
                // Recurse content
                // Note: content for definitions should be resolved (footnotes in footnotes)
                // But check potential infinite recursion/cycles? (footnote:x[...footnote:x[...]])
                // Assuming well-formed.
                let resolvedContent = resolveInlines(content, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex)

                if let r = ref {
                    if let existing = refs[r] {
                        idToUse = existing
                        // Existing ref logic
                        if !resolvedContent.isEmpty {
                            // Check if previously collected definition was empty
                            if let idx = idToIndex[idToUse], collected[idx].content.isEmpty {
                                // Update previous definition (was likely a forward ref)
                                collected[idx] = FootnoteDefinition(id: idToUse, content: resolvedContent)
                                // Treating this node as the defining instance
                                return .footnote(content: resolvedContent, ref: ref, id: idToUse, span: span)
                            } else {
                                // Previous definition exists. Treat this as reference.
                                // Return empty content to signal "reference" to renderers
                                return .footnote(content: [], ref: ref, id: idToUse, span: span)
                            }
                        } else {
                            // Reference (empty content). 
                            // Return empty content.
                            return .footnote(content: [], ref: ref, id: idToUse, span: span)
                        }
                    } else {
                        // New ref
                        idToUse = nextId
                        nextId += 1
                        refs[r] = idToUse
                        
                        let def = FootnoteDefinition(id: idToUse, content: resolvedContent)
                        let idx = collected.count
                        collected.append(def)
                        idToIndex[idToUse] = idx
                        
                        return .footnote(content: resolvedContent, ref: ref, id: idToUse, span: span)
                    }
                } else {
                    // Anonymous
                    idToUse = nextId
                    nextId += 1
                    
                    let def = FootnoteDefinition(id: idToUse, content: resolvedContent)
                    let idx = collected.count
                    collected.append(def)
                    idToIndex[idToUse] = idx
                    
                    return .footnote(content: resolvedContent, ref: ref, id: idToUse, span: span)
                }

            case .indexTerm(let terms, let visible, let span):
                // Index terms don't need resolution in this pass (unless we wanted to collect them here?)
                // For now, simple pass-through.
                return .indexTerm(terms: terms, visible: visible, span: span)
            
            case .strong(let xs, let span):
                return .strong(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .styled(let xs, let style, let span):
                return .styled(resolveInlines(xs,collected:&collected,nextId:&nextId,refs:&refs,idToIndex:&idToIndex),style:style,span:span)
            case .emphasis(let xs, let span):
                return .emphasis(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .mono(let xs, let span):
                return .mono(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .mark(let xs, let span):
                return .mark(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .superscript(let xs, let span):
                return .superscript(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .`subscript`(let xs, let span):
                return .`subscript`(resolveInlines(xs, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
                
            case .link(let target, let text, let span):
                return .link(target: target, text: resolveInlines(text, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)
            case .xref(let target, let text, let span):
                return .xref(target: target, text: resolveInlines(text, collected: &collected, nextId: &nextId, refs: &refs, idToIndex: &idToIndex), span: span)

            case .text, .passthrough, .math, .inlineMacro:
                return node
            }
        }
    }
}
