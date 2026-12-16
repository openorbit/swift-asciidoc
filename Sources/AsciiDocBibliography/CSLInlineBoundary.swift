// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

/// Edit a text boundary without flattening semantic formatting or citation links.
enum CSLInlineBoundary {
    static func splice(_ range: Range<Int>, with replacement: String, in nodes: inout [AdocInline]) {
        var cursor = 0, inserted = false
        func walk(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.map { node in
                switch node {
                case .text(let text,let span):
                    let chars = Array(text), start = cursor
                    cursor += chars.count
                    let lo = max(0,min(chars.count,range.lowerBound-start))
                    let hi = max(lo,min(chars.count,range.upperBound-start))
                    // A replacement belongs to the leaf containing its first
                    // character, rather than the preceding leaf's end boundary.
                    let here = !inserted && range.lowerBound >= start && (range.isEmpty ? range.lowerBound <= cursor : range.lowerBound < cursor)
                    if here { inserted = true }
                    return .text(String(chars[..<lo])+(here ? replacement : "")+String(chars[hi...]),span:span)
                case .styled(let xs,let style,let span): return .styled(walk(xs),style:style,span:span)
                case .emphasis(let xs,let span): return .emphasis(walk(xs),span:span)
                case .strong(let xs,let span): return .strong(walk(xs),span:span)
                case .mono(let xs,let span): return .mono(walk(xs),span:span)
                case .mark(let xs,let span): return .mark(walk(xs),span:span)
                case .superscript(let xs,let span): return .superscript(walk(xs),span:span)
                case .subscript(let xs,let span): return .subscript(walk(xs),span:span)
                case .xref(let target,let xs,let span): return .xref(target:target,text:walk(xs),span:span)
                case .link(let target,let xs,let span): return .link(target:target,text:walk(xs),span:span)
                default: cursor += [node].plainText().count; return node
                }
            }
        }
        nodes = walk(nodes)
    }
}
