// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

/// Last-stage display projection. Raw records, link destinations and existing
/// script/code scopes remain intact; no general compatibility normalization or
/// markup reparsing occurs.
enum CSLUnicodeSuperscripts {
    static func publication(_ nodes: [AdocInline]) -> [AdocInline] {
        expand(AdocInlineDecoration.resolved(AdocInlineAlignment.resolved(nodes)))
    }
    static func expand(_ nodes: [AdocInline]) -> [AdocInline] {
        func text(_ text: String, span: AdocRange?) -> [AdocInline] {
            var result: [AdocInline] = [], plain = "", script = ""
            func flushPlain() {
                if !plain.isEmpty { result.append(.text(plain,span:span)); plain = "" }
            }
            func flushScript() {
                if !script.isEmpty { result.append(.superscript([.text(script,span:span)],span:span)); script = "" }
            }
            for scalar in text.unicodeScalars {
                if let mapped = CSLUnicodeSuperscriptData.scalars[scalar.value] {
                    flushPlain(); flushScript(); script = mapped
                } else if !script.isEmpty, [.nonspacingMark,.spacingMark,.enclosingMark].contains(scalar.properties.generalCategory) {
                    script.unicodeScalars.append(scalar)
                } else {
                    flushScript(); plain.unicodeScalars.append(scalar)
                }
            }
            flushScript(); flushPlain()
            return result
        }
        return nodes.flatMap { node -> [AdocInline] in
            switch node {
            case .text(let value,let span): return text(value,span:span)
            case .styled(let children,let style,let span): return [.styled(expand(children),style:style,span:span)]
            case .strong(let children,let span): return [.strong(expand(children),span:span)]
            case .emphasis(let children,let span): return [.emphasis(expand(children),span:span)]
            case .mark(let children,let span): return [.mark(expand(children),span:span)]
            case .link(let target,let children,let span): return [.link(target:target,text:expand(children),span:span)]
            case .xref(let target,let children,let span): return [.xref(target:target,text:expand(children),span:span)]
            // Explicit scripts retain their existing content and nesting rules.
            // Code, math and opaque payloads keep their literal source.
            default: return [node]
            }
        }
    }
}
