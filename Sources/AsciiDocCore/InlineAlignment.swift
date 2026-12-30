// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Resolve explicit script positioning into ordinary inline containers before
/// rendering. A baseline reset ends inherited script scopes, restoring both
/// normal position and size. Trees without explicit alignment stay unchanged.
public enum AdocInlineAlignment {
    private struct Frame: Equatable {
        let alignment: AdocInlineStyle.VerticalAlignment
        let span: AdocRange?
    }
    private struct Piece {
        var frames: [Frame]
        var nodes: [AdocInline]
    }
    public static func resolved(_ nodes: [AdocInline]) -> [AdocInline] {
        func containsAlignment(_ nodes: [AdocInline]) -> Bool {
            nodes.contains { node in
                switch node {
                case .styled(let children,let style,_):
                    return style.verticalAlignment != nil || containsAlignment(children)
                case .strong(let children,_), .emphasis(let children,_), .mono(let children,_),
                     .mark(let children,_), .superscript(let children,_), .subscript(let children,_),
                     .link(_,let children,_), .xref(_,let children,_), .footnote(let children,_,_,_):
                    return containsAlignment(children)
                default: return false
                }
            }
        }
        guard containsAlignment(nodes) else { return nodes }
        func walk(_ nodes: [AdocInline], frames: [Frame]) -> [Piece] {
            var result: [Piece] = []
            func append(_ pieces: [Piece]) {
                for piece in pieces {
                    if result.last?.frames == piece.frames {
                        result[result.count-1].nodes += piece.nodes
                    } else { result.append(piece) }
                }
            }
            func container(_ children: [AdocInline], rebuild: ([AdocInline]) -> AdocInline) -> [Piece] {
                if children.isEmpty { return [.init(frames:frames,nodes:[rebuild([])])] }
                return walk(children,frames:frames).map { .init(frames:$0.frames,nodes:[rebuild($0.nodes)]) }
            }
            for node in nodes {
                switch node {
                case .superscript(let children,let span):
                    append(walk(children,frames:frames+[.init(alignment:.superscript,span:span)]))
                case .subscript(let children,let span):
                    append(walk(children,frames:frames+[.init(alignment:.subscript,span:span)]))
                case .styled(let children,var style,let span):
                    var next = frames
                    if let alignment = style.verticalAlignment {
                        next = alignment == .baseline ? [] : frames+[.init(alignment:alignment,span:span)]
                        style.verticalAlignment = nil
                    }
                    let pieces = walk(children,frames:next)
                    if style.weight == nil && style.slant == nil && style.italic == nil && style.bold == nil && style.smallCaps == nil && style.underline == nil { append(pieces) }
                    else { append(pieces.map { .init(frames:$0.frames,nodes:[.styled($0.nodes,style:style,span:span)]) }) }
                case .strong(let children,let span):
                    append(container(children) { .strong($0,span:span) })
                case .emphasis(let children,let span):
                    append(container(children) { .emphasis($0,span:span) })
                case .mono(let children,let span):
                    append(container(children) { .mono($0,span:span) })
                case .mark(let children,let span):
                    append(container(children) { .mark($0,span:span) })
                case .link(let target,let children,let span):
                    append(container(children) { .link(target:target,text:$0,span:span) })
                case .xref(let target,let children,let span):
                    append(container(children) { .xref(target:target,text:$0,span:span) })
                case .footnote(let children,let ref,let id,let span):
                    append([.init(frames:frames,nodes:[.footnote(content:resolved(children),ref:ref,id:id,span:span)])])
                default: append([.init(frames:frames,nodes:[node])])
                }
            }
            return result
        }
        return walk(nodes,frames:[]).flatMap { piece in
            piece.frames.reversed().reduce(piece.nodes) { children, frame in
                frame.alignment == .superscript ? [.superscript(children,span:frame.span)] : [.subscript(children,span:frame.span)]
            }
        }
    }
}
