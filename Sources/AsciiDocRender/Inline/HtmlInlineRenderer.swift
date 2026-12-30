//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

import AsciiDocCore
public struct HtmlInlineRenderer: AdocInlineRenderer {
    /// Exact historical CSL markup for archival comparisons. The default
    /// resolves baseline resets into correctly positioned HTML script scopes.
    public var historicalCSLAlignment = false
    public var xrefResolver: XrefResolver?

    public init(xrefResolver: XrefResolver? = nil) {
        self.xrefResolver = xrefResolver
    }

    public init(xrefResolver: XrefResolver? = nil, historicalCSLAlignment: Bool) {
        self.xrefResolver = xrefResolver
        self.historicalCSLAlignment = historicalCSLAlignment
    }

    public func render(_ inlines: [AdocInline], context: InlineContext) -> String {
        var out = ""
        for n in AdocInlineDecoration.resolved(historicalCSLAlignment ? inlines : AdocInlineAlignment.resolved(inlines)) {
            render(node: n, context: context, into: &out)
        }
        return out
    }

    private func render(node: AdocInline, context: InlineContext, into out: inout String, style: AdocInlineStyle.State = .init()) {
        switch node {
        case .text(let s, _):
            out += htmlEscape(s)

        case .styled(let xs, let change, _):
            let next = change.resolved(over:style)
            var wrappers: [(String,String)] = []
            if (change.italic != nil || change.slant != nil) && (next.slant != .normal || style.slant != .normal) {
                wrappers.append(next.slant == .italic ? ("<em>","</em>") : ("<span style=\"font-style:\(next.slant.rawValue);\">","</span>"))
            }
            if (change.bold != nil || change.weight != nil) && (next.weight != .normal || style.weight != .normal) {
                wrappers.append(next.bold ? ("<strong>","</strong>") : ("<span style=\"font-weight:\(next.weight == .light ? "300" : "normal");\">","</span>"))
            }
            if change.smallCaps != nil && (next.smallCaps || style.smallCaps) { wrappers.append(("<span style=\"font-variant:\(next.smallCaps ? "small-caps" : "normal");\">","</span>")) }
            if change.underline != nil && next.underline { wrappers.append(("<span style=\"text-decoration:underline;\">","</span>")) }
            if historicalCSLAlignment, let alignment = change.verticalAlignment {
                switch alignment {
                case .baseline: wrappers.append(("<span style=\"baseline\">","</span>"))
                case .superscript: wrappers.append(("<sup>","</sup>"))
                case .subscript: wrappers.append(("<sub>","</sub>"))
                }
            }
            for wrapper in wrappers { out += wrapper.0 }
            xs.forEach { render(node:$0,context:context,into:&out,style:next) }
            for wrapper in wrappers.reversed() { out += wrapper.1 }

        case .strong(let xs, _):
            var next = style; next.bold = true
            out += "<strong>"
            xs.forEach { render(node: $0, context: context, into: &out, style:next) }
            out += "</strong>"

        case .emphasis(let xs, _):
            var next = style; next.italic = true
            out += "<em>"
            xs.forEach { render(node: $0, context: context, into: &out, style:next) }
            out += "</em>"

        case .mono(let xs, _):
            out += "<code>"
            xs.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</code>"

        case .mark(let xs, _):
            out += "<mark>"
            xs.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</mark>"

        case .link(let target, let text, _):
            out += "<a href=\""
            out += htmlEscapeAttr(target)
            out += "\">"
            text.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</a>"

        case .xref(let target, let text, _):
            var href = target.raw
            if let custom = xrefResolver?.resolve(target: target, source: context.sourceURL) {
                href = custom
            } else {
                 if !href.hasPrefix("#") && !href.contains(".") {
                     href = "#" + href
                 }
            }
            
            out += "<a href=\""
            out += htmlEscapeAttr(href)
            out += "\" class=\"xref\">"
            text.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</a>"

        case .superscript(let xs, _):
            out += "<sup>"
            xs.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</sup>"

        case .subscript(let xs, _):
            out += "<sub>"
            xs.forEach { render(node: $0, context: context, into: &out, style:style) }
            out += "</sub>"

        case .math(let kind, let body, let display, _):
            let mathML = MathMLRenderer.render(kind: kind, body: body, display: display)
            if display {
                out += "<div class=\"math\">"
                out += mathML
                out += "</div>"
            } else {
                out += "<span class=\"math\">"
                out += mathML
                out += "</span>"
            }

        case .inlineMacro(let name, let target, let body, _):
            switch name {
            case "image":
                let t = target ?? ""
                // Simple parsing for alt,width,height
                let attrs = parseAttributes(from: body)
                let alt = attrs.first ?? ""
                let width = attrs.count > 1 ? attrs[1] : nil
                let height = attrs.count > 2 ? attrs[2] : nil
                
                out += "<img src=\"" + htmlEscapeAttr(t) + "\" alt=\"" + htmlEscapeAttr(alt) + "\""
                if let w = width, !w.isEmpty { out += " width=\"" + htmlEscapeAttr(w) + "\"" }
                if let h = height, !h.isEmpty { out += " height=\"" + htmlEscapeAttr(h) + "\"" }
                out += ">"

            case "icon":
                let t = target ?? ""
                // Icon body often contains size=2x role=foo etc, or just positional
                // Assuming FontAwesome default mapping
                out += "<i class=\"fa fa-" + htmlEscapeAttr(t) + "\"></i>"

            case "kbd":
                // kbd:[Ctrl+C] -> <kbd>Ctrl</kbd>+<kbd>C</kbd>
                // If keys has commas, it's distinct keystrokes? Standard is + for chords.
                let keys = body.split(separator: "+")
                for (idx, key) in keys.enumerated() {
                    if idx > 0 { out += "+" }
                    out += "<kbd>" + htmlEscape(String(key).trimmingCharacters(in: .whitespaces)) + "</kbd>"
                }

            case "btn":
                out += "<b class=\"button\">" + htmlEscape(body) + "</b>"

            case "menu":
                // menu:View[Zoom > In] -> <span class="menu">View</span><span class="menuitem">Zoom</span>...
                out += "<span class=\"menu\">" + htmlEscape(target ?? "") + "</span>"
                if !body.isEmpty {
                    out += "<span class=\"menuitem\">" + htmlEscape(body) + "</span>"
                }

            default:
                // Fallback to generic macro
                out += "<span class=\"macro\" data-name=\""
                out += htmlEscapeAttr(name)
                if let t = target {
                     out += "\" data-target=\""
                     out += htmlEscapeAttr(t)
                }
                out += "\">"
                out += htmlEscape(body)
                out += "</span>"
            }

            case .footnote(let content, _, let id, _):
                // If ID is set, render the reference.
                if let i = id {
                    out.append("<sup class=\"footnote\">[<a id=\"_footnoteref_\(i)\" class=\"footnote\" href=\"#_footnotedef_\(i)\" title=\"View footnote.\">\(i)</a>]</sup>")
                } else {
                    // Fallback if no ID (should rely on resolver)
                    content.forEach { render(node: $0, context: context, into: &out, style:style) }
                }

            case .indexTerm(let terms, let visible, _):
                // HTML: If visible, output the text. If invisible, output nothing.
                // AsciiDoc HTML doesn't typically output explicit index markers unless using generic HTML renderer.
                if visible, let first = terms.first {
                    out.append(first)
                }

            case .passthrough(let raw, _):
            // trust caller: raw HTML
            out += raw
        }
    }
    private func parseAttributes(from body: String) -> [String] {
        return body.split(separator: ",").map { 
            String($0).trimmingCharacters(in: .whitespaces) 
        }
    }
}

private func htmlEscape(_ s: String) -> String {
    var out = ""
    out.reserveCapacity(s.count + 8)
    for ch in s {
        switch ch {
        case "&":  out.append("&amp;")
        case "<":  out.append("&lt;")
        case ">":  out.append("&gt;")
        case "\"": out.append("&quot;")
        case "'":  out.append("&#39;")
        default:   out.append(ch)
        }
    }
    return out
}

private func htmlEscapeAttr(_ s: String) -> String { htmlEscape(s) }
