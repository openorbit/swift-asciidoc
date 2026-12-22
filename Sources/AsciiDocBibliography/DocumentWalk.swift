// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

/// One traversal defines citation order for collection and replacement, including
/// captions, table cells, and notes. Verbatim/source blocks remain literal.
struct CSLDocumentWalk {
    var inline: (String, String?, String, Bool) throws -> [AdocInline]?
    var macro: (AdocBlockMacro) throws -> AdocBlock?
    var note: (String?, Bool) -> Void = { _,_ in }
    var reference: (AdocXrefTarget, [AdocInline], AdocRange?) -> [AdocInline]? = { _,_,_ in nil }
    func text(_ text: AdocText) throws -> AdocText { .init(inlines:try nodes(text.inlines),span:text.span) }
    func optional(_ value: AdocText?) throws -> AdocText? { try value.map(text) }
    func nodes(_ nodes: [AdocInline], inNote: Bool = false) throws -> [AdocInline] {
        try nodes.flatMap { node in
            switch node {
            case .inlineMacro(let name,let target,let body,_): return try inline(name,target,body,inNote) ?? [node]
            case .styled(let xs,let style,let span): return [.styled(try self.nodes(xs,inNote:inNote),style:style,span:span)]
            case .strong(let xs,let span): return [.strong(try self.nodes(xs,inNote:inNote),span:span)]
            case .emphasis(let xs,let span): return [.emphasis(try self.nodes(xs,inNote:inNote),span:span)]
            case .mono(let xs,let span): return [.mono(try self.nodes(xs,inNote:inNote),span:span)]
            case .mark(let xs,let span): return [.mark(try self.nodes(xs,inNote:inNote),span:span)]
            case .superscript(let xs,let span): return [.superscript(try self.nodes(xs,inNote:inNote),span:span)]
            case .subscript(let xs,let span): return [.subscript(try self.nodes(xs,inNote:inNote),span:span)]
            case .link(let target,let xs,let span): return [.link(target:target,text:try self.nodes(xs,inNote:inNote),span:span)]
            case .xref(let target,let xs,let span):
                let children = try self.nodes(xs,inNote:inNote)
                return reference(target,children,span) ?? [.xref(target:target,text:children,span:span)]
            case .footnote(let xs,let ref,let id,let span):
                note(ref,true)
                defer { note(ref,false) }
                return [.footnote(content:try self.nodes(xs,inNote:true),ref:ref,id:id,span:span)]
            default: return [node]
            }
        }
    }
    func document(_ input: AdocDocument) throws -> AdocDocument {
        var document = input
        if var header = document.header { header.title = try optional(header.title); document.header = header }
        document.blocks = try blocks(document.blocks)
        return document
    }
    func blocks(_ blocks: [AdocBlock]) throws -> [AdocBlock] { try blocks.map(block) }
    func block(_ block: AdocBlock) throws -> AdocBlock {
        switch block {
        case .section(var x):
            x.title = try text(x.title); x.blocks = try blocks(x.blocks)
            func hasBibliography(_ blocks: [AdocBlock]) -> Bool {
                blocks.contains { block in
                    if case .list(let list) = block { return list.items.contains { $0.bibliography != nil } }
                    if case .section(let section) = block { return hasBibliography(section.blocks) }
                    return false
                }
            }
            if hasBibliography(x.blocks), x.meta.attributes["slot"] == nil { x.meta.attributes["slot"] = "main" }
            return .section(x)
        case .paragraph(var x): x.title = try optional(x.title); x.text = try text(x.text); return .paragraph(x)
        case .discreteHeading(var x): x.title = try text(x.title); return .discreteHeading(x)
        case .list(var x):
            x.title = try optional(x.title)
            x.items = try x.items.map { item in
                var item = item
                item.title = try optional(item.title); item.principal = try text(item.principal); item.blocks = try blocks(item.blocks)
                return item
            }; return .list(x)
        case .dlist(var x):
            x.title = try optional(x.title)
            x.items = try x.items.map { item in
                var item = item; item.term = try text(item.term); item.principal = try optional(item.principal); item.title = try optional(item.title); item.blocks = try blocks(item.blocks); return item
            }; return .dlist(x)
        case .sidebar(var x): x.title = try optional(x.title); x.blocks = try blocks(x.blocks); return .sidebar(x)
        case .example(var x): x.title = try optional(x.title); x.blocks = try blocks(x.blocks); return .example(x)
        case .open(var x): x.title = try optional(x.title); x.blocks = try blocks(x.blocks); return .open(x)
        case .admonition(var x): x.title = try optional(x.title); x.blocks = try blocks(x.blocks); return .admonition(x)
        case .quote(var x): x.title = try optional(x.title); x.attribution = try optional(x.attribution); x.citetitle = try optional(x.citetitle); x.blocks = try blocks(x.blocks); return .quote(x)
        case .verse(var x): x.title = try optional(x.title); x.text = try optional(x.text); x.blocks = try blocks(x.blocks); return .verse(x)
        case .listing(var x): x.title = try optional(x.title); return .listing(x)
        case .literalBlock(var x): x.title = try optional(x.title); return .literalBlock(x)
        case .math(var x): x.title = try optional(x.title); return .math(x)
        case .table(var x):
            x.title = try optional(x.title)
            x.rows = try x.rows.map { row in
                var row = row
                row.cells = try row.cells.map { cell in
                    var cell = cell
                    if cell.style != .literal && cell.style != .monospace && cell.style != .passthrough {
                        cell.inlines = try nodes(cell.inlines ?? AdocText(plain:cell.text).inlines)
                    }
                    return cell
                }; return row
            }; return .table(x)
        case .blockMacro(var x): x.title = try optional(x.title); return try macro(x) ?? .blockMacro(x)
        }
    }
}
