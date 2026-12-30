// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Move underline decoration to leaves so a reset really ends an ancestor's
/// line. CSS text-decoration and LaTeX underline boxes cannot be cancelled by
/// merely placing an undecorated child inside the decorated ancestor.
public enum AdocInlineDecoration {
    public static func resolved(_ nodes: [AdocInline]) -> [AdocInline] {
        func containsDecoration(_ nodes: [AdocInline]) -> Bool {
            nodes.contains { node in
                switch node {
                case .styled(let children,let style,_):
                    return style.underline != nil || containsDecoration(children)
                case .strong(let children,_), .emphasis(let children,_), .mono(let children,_),
                     .mark(let children,_), .superscript(let children,_), .subscript(let children,_),
                     .link(_,let children,_), .xref(_,let children,_), .footnote(let children,_,_,_):
                    return containsDecoration(children)
                default: return false
                }
            }
        }
        guard containsDecoration(nodes) else { return nodes }
        func walk(_ nodes: [AdocInline], underline: Bool, span: AdocRange?) -> [AdocInline] {
            nodes.flatMap { node -> [AdocInline] in
                func decorated(_ node: AdocInline) -> [AdocInline] {
                    underline ? [.styled([node],style:.init(underline:.on),span:span)] : [node]
                }
                func children(_ values: [AdocInline]) -> [AdocInline] {
                    walk(values,underline:underline,span:span)
                }
                switch node {
                case .styled(let values,var style,let source):
                    let active = style.underline?.resolve(underline) ?? underline
                    let origin = style.underline == nil ? span : source
                    style.underline = nil
                    let result = walk(values,underline:active,span:origin)
                    if style.weight == nil && style.slant == nil && style.italic == nil && style.bold == nil && style.smallCaps == nil && style.verticalAlignment == nil { return result }
                    return [.styled(result,style:style,span:source)]
                case .strong(let values,let source): return [.strong(children(values),span:source)]
                case .emphasis(let values,let source): return [.emphasis(children(values),span:source)]
                case .mono(let values,let source): return [.mono(children(values),span:source)]
                case .mark(let values,let source): return [.mark(children(values),span:source)]
                case .superscript(let values,let source): return [.superscript(children(values),span:source)]
                case .subscript(let values,let source): return [.subscript(children(values),span:source)]
                case .link(let target,let values,let source):
                    return values.isEmpty ? decorated(node) : [.link(target:target,text:children(values),span:source)]
                case .xref(let target,let values,let source):
                    return values.isEmpty ? decorated(node) : [.xref(target:target,text:children(values),span:source)]
                case .footnote(let values,let ref,let id,let source):
                    return decorated(.footnote(content:resolved(values),ref:ref,id:id,span:source))
                default: return decorated(node)
                }
            }
        }
        return walk(nodes,underline:false,span:nil)
    }
}
