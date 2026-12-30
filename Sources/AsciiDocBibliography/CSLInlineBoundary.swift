// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

/// Edit a text boundary without flattening semantic formatting or citation links.
enum CSLInlineBoundary {
    /// Select visible graphemes while retaining their semantic containers. Quote
    /// recognition uses the whole field, but each selected delimiter keeps the
    /// font state of its own source character.
    static func slice(_ range: Range<Int>, in nodes: [AdocInline]) -> [AdocInline] {
        guard !range.isEmpty else { return [] }
        // A grapheme can cross a font boundary (e.g. a base letter followed
        // by a separately styled combining mark). Convert the visible range to
        // scalar positions before descending into individual text leaves.
        let plain = nodes.plainText()
        let selected = plain.prefix(range.upperBound)
        let bounds = plain.prefix(range.lowerBound).unicodeScalars.count..<selected.unicodeScalars.count
        var cursor = 0
        func walk(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.compactMap { node in
                let count = [node].plainText().unicodeScalars.count, start = cursor
                guard start < bounds.upperBound && start+count > bounds.lowerBound else { cursor += count; return nil }
                if bounds.lowerBound <= start && start+count <= bounds.upperBound { cursor += count; return node }
                switch node {
                case .text(let text,let span):
                    cursor += count
                    let scalars = Array(text.unicodeScalars)
                    return .text(String(String.UnicodeScalarView(scalars[max(0,bounds.lowerBound-start)..<min(count,bounds.upperBound-start)])),span:span)
                case .styled(let xs,let style,let span): return .styled(walk(xs),style:style,span:span)
                case .emphasis(let xs,let span): return .emphasis(walk(xs),span:span)
                case .strong(let xs,let span): return .strong(walk(xs),span:span)
                case .mono(let xs,let span): return .mono(walk(xs),span:span)
                case .mark(let xs,let span): return .mark(walk(xs),span:span)
                case .superscript(let xs,let span): return .superscript(walk(xs),span:span)
                case .subscript(let xs,let span): return .subscript(walk(xs),span:span)
                case .xref(let target,let xs,let span): return .xref(target:target,text:walk(xs),span:span)
                case .link(let target,let xs,let span): return .link(target:target,text:walk(xs),span:span)
                default: cursor += count; return node
                }
            }
        }
        return walk(nodes)
    }

    /// Rejoin containers split by slicing. In particular, adjacent toggle spans
    /// with the same style must be siblings, rather than accidentally nested.
    static func coalesced(_ nodes: [AdocInline]) -> [AdocInline] {
        var result: [AdocInline] = []
        for node in nodes {
            guard let last = result.last else { result.append(node); continue }
            let merged: AdocInline?
            switch (last,node) {
            case (.text(let a,let s),.text(let b,let t)) where s == t: merged = .text(a+b,span:s)
            case (.styled(let a,let style,let s),.styled(let b,let other,let t)) where style == other && s == t: merged = .styled(coalesced(a+b),style:style,span:s)
            case (.emphasis(let a,let s),.emphasis(let b,let t)) where s == t: merged = .emphasis(coalesced(a+b),span:s)
            case (.strong(let a,let s),.strong(let b,let t)) where s == t: merged = .strong(coalesced(a+b),span:s)
            case (.mono(let a,let s),.mono(let b,let t)) where s == t: merged = .mono(coalesced(a+b),span:s)
            case (.mark(let a,let s),.mark(let b,let t)) where s == t: merged = .mark(coalesced(a+b),span:s)
            case (.superscript(let a,let s),.superscript(let b,let t)) where s == t: merged = .superscript(coalesced(a+b),span:s)
            case (.subscript(let a,let s),.subscript(let b,let t)) where s == t: merged = .subscript(coalesced(a+b),span:s)
            case (.xref(let target,let a,let s),.xref(let other,let b,let t)) where target == other && s == t: merged = .xref(target:target,text:coalesced(a+b),span:s)
            case (.link(let target,let a,let s),.link(let other,let b,let t)) where target == other && s == t: merged = .link(target:target,text:coalesced(a+b),span:s)
            default: merged = nil
            }
            if let merged { result[result.count-1] = merged } else { result.append(node) }
        }
        return result
    }

    /// Give generated punctuation the semantic style of its source glyph.
    /// A separately styled combining mark does not change the base glyph style.
    static func inheritingStyle(at index: Int, in nodes: [AdocInline], text: String) -> [AdocInline] {
        let scalar = nodes.plainText().prefix(index).unicodeScalars.count
        func locate(_ nodes: [AdocInline], at offset: Int) -> [AdocInline] {
            var cursor = 0
            for node in nodes {
                let count = [node].plainText().unicodeScalars.count
                defer { cursor += count }
                guard offset < cursor+count else { continue }
                let local = offset-cursor
                switch node {
                case .styled(let xs,let style,let span): return [.styled(locate(xs,at:local),style:style,span:span)]
                case .strong(let xs,let span): return [.strong(locate(xs,at:local),span:span)]
                case .emphasis(let xs,let span): return [.emphasis(locate(xs,at:local),span:span)]
                case .mono(let xs,let span): return [.mono(locate(xs,at:local),span:span)]
                case .mark(let xs,let span): return [.mark(locate(xs,at:local),span:span)]
                case .superscript(let xs,let span): return [.superscript(locate(xs,at:local),span:span)]
                case .subscript(let xs,let span): return [.subscript(locate(xs,at:local),span:span)]
                case .xref(let target,let xs,let span): return [.xref(target:target,text:locate(xs,at:local),span:span)]
                case .link(let target,let xs,let span): return [.link(target:target,text:locate(xs,at:local),span:span)]
                default: return [.text(text,span:nil)]
                }
            }
            return [.text(text,span:nil)]
        }
        return locate(nodes,at:scalar)
    }

    static func splice(_ range: Range<Int>, with replacement: String, in nodes: inout [AdocInline]) {
        let plain = nodes.plainText()
        let bounds = plain.prefix(range.lowerBound).unicodeScalars.count..<plain.prefix(range.upperBound).unicodeScalars.count
        var cursor = 0, inserted = false
        func walk(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.map { node in
                switch node {
                case .text(let text,let span):
                    let chars = Array(text.unicodeScalars), start = cursor
                    cursor += chars.count
                    let lo = max(0,min(chars.count,bounds.lowerBound-start))
                    let hi = max(lo,min(chars.count,bounds.upperBound-start))
                    // A replacement belongs to the leaf containing its first
                    // character, rather than the preceding leaf's end boundary.
                    let here = !inserted && bounds.lowerBound >= start && (range.isEmpty ? bounds.lowerBound <= cursor : bounds.lowerBound < cursor)
                    if here { inserted = true }
                    return .text(String(String.UnicodeScalarView(chars[..<lo]))+(here ? replacement : "")+String(String.UnicodeScalarView(chars[hi...])),span:span)
                case .styled(let xs,let style,let span): return .styled(walk(xs),style:style,span:span)
                case .emphasis(let xs,let span): return .emphasis(walk(xs),span:span)
                case .strong(let xs,let span): return .strong(walk(xs),span:span)
                case .mono(let xs,let span): return .mono(walk(xs),span:span)
                case .mark(let xs,let span): return .mark(walk(xs),span:span)
                case .superscript(let xs,let span): return .superscript(walk(xs),span:span)
                case .subscript(let xs,let span): return .subscript(walk(xs),span:span)
                case .xref(let target,let xs,let span): return .xref(target:target,text:walk(xs),span:span)
                case .link(let target,let xs,let span): return .link(target:target,text:walk(xs),span:span)
                default: cursor += [node].plainText().unicodeScalars.count; return node
                }
            }.filter { node in
                // Removing a styled range must not leave empty markup behind.
                switch node {
                case .text, .styled, .emphasis, .strong, .mono, .mark,
                     .superscript, .subscript, .xref, .link:
                    return ![node].plainText().isEmpty
                default: return true
                }
            }
        }
        nodes = walk(nodes)
    }
}
