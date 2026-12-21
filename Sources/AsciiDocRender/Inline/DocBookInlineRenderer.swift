//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

import AsciiDocCore

public struct DocBookInlineRenderer: AdocInlineRenderer {
    public init() {}

    public func render(_ inlines: [AdocInline], context: InlineContext) -> String {
        var out = ""
        for n in AdocInlineDecoration.resolved(AdocInlineAlignment.resolved(inlines)) {
            render(node: n, into: &out)
        }
        return out
    }

    private func render(node: AdocInline, into out: inout String, style: AdocInlineStyle.State = .init()) {
        switch node {
        case .text(let s, _):
            out += xmlEscape(s)

        case .styled(let xs, let change, _):
            let next = change.resolved(over:style)
            var roles: [String] = []
            if (change.italic != nil || change.slant != nil) && (next.slant != .normal || style.slant != .normal) { roles.append(next.slant.rawValue) }
            if (change.bold != nil || change.weight != nil) && (next.weight != .normal || style.weight != .normal) { roles.append(next.bold ? "strong" : next.weight == .light ? "light" : "normal-weight") }
            if change.smallCaps != nil && (next.smallCaps || style.smallCaps) { roles.append(next.smallCaps ? "smallcaps" : "normal-variant") }
            if change.underline != nil && next.underline { roles.append("underline") }
            for role in roles { out += "<emphasis role=\"\(role)\">" }
            xs.forEach { render(node:$0,into:&out,style:next) }
            for _ in roles { out += "</emphasis>" }

        case .strong(let xs, _):
            var next = style; next.bold = true
            out += "<emphasis role=\"strong\">"
            xs.forEach { render(node: $0, into: &out, style:next) }
            out += "</emphasis>"

        case .emphasis(let xs, _):
            var next = style; next.italic = true
            out += "<emphasis>"
            xs.forEach { render(node: $0, into: &out, style:next) }
            out += "</emphasis>"

        case .mono(let xs, _):
            out += "<literal>"
            xs.forEach { render(node: $0, into: &out, style:style) }
            out += "</literal>"

        case .mark(let xs, _):
            out += "<emphasis role=\"mark\">"
            xs.forEach { render(node: $0, into: &out, style:style) }
            out += "</emphasis>"

        case .link(let target, let text, _):
            out += "<link xmlns:xlink=\"http://www.w3.org/1999/xlink\" xlink:href=\""
            out += xmlEscapeAttr(target)
            out += "\">"
            text.forEach { render(node: $0, into: &out, style:style) }
            out += "</link>"

        case .xref(let target, let text, _):
            let linkend = target.raw.trimmingCharacters(in: ["#"])
            // DocBook xref has an empty content model; authored/generated text
            // belongs in link, which preserves CSL's exact citation formatting.
            let element = text.isEmpty ? "xref" : "link"
            out += "<\(element) linkend=\""
            out += xmlEscapeAttr(linkend)
            out += "\">"
            text.forEach { render(node: $0, into: &out, style:style) }
            out += "</\(element)>"

        case .math(let kind, let body, let display, _):
            let mathML = MathMLRenderer.render(kind: kind, body: body, display: display)
            if display {
                out += "<equation>\(mathML)</equation>"
            } else {
                out += "<inlineequation>\(mathML)</inlineequation>"
            }

        case .passthrough(let raw, _):
            out += raw

        case .superscript(let xs, _):
            out += "<superscript>"
            xs.forEach { render(node: $0, into: &out, style:style) }
            out += "</superscript>"

        case .subscript(let xs, _):
            out += "<subscript>"
            xs.forEach { render(node: $0, into: &out, style:style) }
            out += "</subscript>"

        case .inlineMacro(let name, let target, let body, _):
            switch name {
            case "http", "https", "link":
                let href = name == "link" ? (target ?? "") : name + ":" + (target ?? "")
                out += "<link xmlns:xlink=\"http://www.w3.org/1999/xlink\" xlink:href=\""
                out += xmlEscapeAttr(href) + "\">" + xmlEscape(body.isEmpty ? href : body) + "</link>"

            case "image":
                let t = target ?? ""
                let attrs = parseAttributes(from: body)
                let alt = attrs.first ?? ""
                // DocBook uses fileref
                out += "<inlinemediaobject><imageobject><imagedata fileref=\""
                out += xmlEscapeAttr(t)
                out += "\"/></imageobject><textobject><phrase>"
                out += xmlEscape(alt)
                out += "</phrase></textobject></inlinemediaobject>"

            case "icon":
                // Assuming font-based icon
                let t = target ?? ""
                out += "<phrase role=\"icon\">" + xmlEscape(t) + "</phrase>"

            case "kbd":
                // kbd:[Ctrl+C] -> <keycombo action="simul"><keycap>Ctrl</keycap><keycap>C</keycap></keycombo>
                let keys = body.split(separator: "+")
                if keys.count > 1 {
                    out += "<keycombo action=\"simul\">"
                    for key in keys {
                        out += "<keycap>" + xmlEscape(String(key).trimmingCharacters(in: .whitespaces)) + "</keycap>"
                    }
                    out += "</keycombo>"
                } else {
                    out += "<keycap>" + xmlEscape(body) + "</keycap>"
                }

            case "btn":
                out += "<guibutton>" + xmlEscape(body) + "</guibutton>"

            case "menu":
                // menu:View[Zoom > In]
                out += "<menuchoice><guimenu>" + xmlEscape(target ?? "") + "</guimenu>"
                if !body.isEmpty {
                    // Split body by '>' ?
                    let items = body.split(separator: ">")
                    for item in items {
                         // Whitespace trimming?
                         out += "<guimenuitem>" + xmlEscape(String(item).trimmingCharacters(in: .whitespaces)) + "</guimenuitem>"
                    }
                }
                out += "</menuchoice>"

            default:
                out += "<phrase role=\"inline-macro-"
                out += xmlEscapeAttr(name)
                if let t = target {
                     out += "\" remap=\""
                     out += xmlEscapeAttr(t)
                }
                out += "\">"
                out += xmlEscape(body)
                out += "</phrase>"
            }

        case .footnote(let content, _, let id, _):
            if content.isEmpty, let i = id {
                out.append("<footnoteref linkend=\"_footnotedef_\(i)\"/>")
            } else {
                let i = id ?? 0
                out.append("<footnote xml:id=\"_footnotedef_\(i)\"><simpara>")
                content.forEach { render(node: $0, into: &out, style:style) }
                out.append("</simpara></footnote>")
            }

        case .indexTerm(let terms, let visible, _):
            if visible, let first = terms.first {
                out.append(first)
            }
            out.append("<indexterm>")
            if let p = terms.first { out.append("<primary>\(p)</primary>") }
            if terms.count > 1 { out.append("<secondary>\(terms[1])</secondary>") }
            if terms.count > 2 { out.append("<tertiary>\(terms[2])</tertiary>") }
            out.append("</indexterm>")
        }
    }

    private func parseAttributes(from body: String) -> [String] {
        return body.split(separator: ",").map { 
            String($0).trimmingCharacters(in: .whitespaces) 
        }
    }
}

private func xmlEscape(_ s: String) -> String {
    // same idea as htmlEscape but for XML
    var out = ""
    for ch in s {
        switch ch {
        case "&":  out.append("&amp;")
        case "<":  out.append("&lt;")
        case ">":  out.append("&gt;")
        case "\"": out.append("&quot;")
        case "'":  out.append("&apos;")
        default:   out.append(ch)
        }
    }
    return out
}

private func xmlEscapeAttr(_ s: String) -> String { xmlEscape(s) }
