// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A bounded parser for the CSL input dialect, not a general HTML interpreter.
/// Unsupported tags stay literal. Unbalanced recognized tags preserve the whole
/// input, and entity decoding happens after tokenization to prevent reparsing.
enum CSLInputMarkup {
    enum Kind { case italic, bold, superscript, `subscript`, nocase, smallCaps, nodecor }
    indirect enum Part {
        case text(String)
        case formatted(Kind, [Part])
    }
    private struct Frame {
        var tag: String
        var kind: Kind?
        var raw = ""
        var parts: [Part] = []
    }
    static func parse(_ text: String) -> [Part] {
        var result: [Part] = [], stack: [Frame] = []
        func append(_ part: Part) {
            if stack.isEmpty { result.append(part) }
            else { stack[stack.count-1].parts.append(part) }
        }
        // Tag delimiters are Unicode scalars: a following combining mark may
        // otherwise join a closing angle bracket into one Character.
        let scalars = text.unicodeScalars
        var cursor = scalars.startIndex
        while cursor < scalars.endIndex {
            guard let start = scalars[cursor...].firstIndex(of:"<") else {
                append(.text(decode(String(String.UnicodeScalarView(scalars[cursor...]))))); break
            }
            if cursor < start { append(.text(decode(String(String.UnicodeScalarView(scalars[cursor..<start]))))) }
            guard let end = scalars[start...].firstIndex(of:">") else {
                append(.text(decode(String(String.UnicodeScalarView(scalars[start...]))))); break
            }
            let next = scalars.index(after:end)
            let raw = String(String.UnicodeScalarView(scalars[start..<next]))
            let tag = raw.lowercased()
            let kinds: [String:Kind] = ["i":.italic,"b":.bold,"sup":.superscript,"sub":.subscript,"sc":.smallCaps]
            if let kind = kinds[String(tag.dropFirst().dropLast())] {
                guard stack.count < 64 else { return [.text(decode(text))] }
                stack.append(.init(tag:String(tag.dropFirst().dropLast()),kind:kind))
            } else if tag.range(of:#"^<span\s+class\s*=\s*("nocase"|'nocase')\s*>$"#,options:.regularExpression) != nil {
                guard stack.count < 64 else { return [.text(decode(text))] }
                stack.append(.init(tag:"span",kind:.nocase))
            } else if tag.range(of:#"^<span\s+class\s*=\s*("nodecor"|'nodecor')\s*>$"#,options:.regularExpression) != nil {
                guard stack.count < 64 else { return [.text(decode(text))] }
                stack.append(.init(tag:"span",kind:.nodecor))
            } else if tag.range(of:#"^<span\s+style\s*=\s*("font-variant:\s*small-caps;?"|'font-variant:\s*small-caps;?')\s*>$"#,options:.regularExpression) != nil {
                guard stack.count < 64 else { return [.text(decode(text))] }
                stack.append(.init(tag:"span",kind:.smallCaps))
            } else if tag.range(of:#"^<span(?:\s[^>]*)?>$"#,options:.regularExpression) != nil {
                guard stack.count < 64 else { return [.text(decode(text))] }
                stack.append(.init(tag:"span",kind:nil,raw:raw))
            } else if ["</i>","</b>","</sup>","</sub>","</sc>","</span>"].contains(tag) {
                let name = String(tag.dropFirst(2).dropLast())
                if name == "span" && stack.last?.tag != "span" {
                    // Closing an unsupported span is ordinary literal text.
                    append(.text(raw))
                } else {
                    guard let frame = stack.popLast(), frame.tag == name else { return [.text(decode(text))] }
                    if let kind = frame.kind { append(.formatted(kind,frame.parts)) }
                    else {
                        append(.text(decode(frame.raw)))
                        for part in frame.parts { append(part) }
                        append(.text(raw))
                    }
                }
            } else { append(.text(decode(raw))) }
            cursor = next
        }
        return stack.isEmpty ? result : [.text(decode(text))]
    }

    static func plain(_ text: String) -> String {
        func flatten(_ parts: [Part]) -> String {
            parts.map { part in
                switch part {
                case .text(let value): value
                case .formatted(_,let children): flatten(children)
                }
            }.joined()
        }
        return flatten(parse(text))
    }
    /// Encode a computed plain value as CSL input text so the ordinary renderer
    /// decodes it once without interpreting literal angle brackets as new tags.
    static func literalSource(_ text: String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;")
            .replacingOccurrences(of:"<",with:"&lt;")
            .replacingOccurrences(of:">",with:"&gt;")
    }
    static func decode(_ text: String) -> String {
        let named = ["amp":"&","lt":"<","gt":">","quot":"\"","apos":"'","nbsp":"\u{00a0}"]
        let scalars = text.unicodeScalars
        var result = "", cursor = scalars.startIndex
        while cursor < scalars.endIndex {
            let c = scalars[cursor]
            guard c == "&" else { result.unicodeScalars.append(c); cursor = scalars.index(after:cursor); continue }
            let start = scalars.index(after:cursor)
            let limit = scalars.index(start,offsetBy:16,limitedBy:scalars.endIndex) ?? scalars.endIndex
            guard let end = scalars[start..<limit].firstIndex(of:";") else { result.unicodeScalars.append(c); cursor = start; continue }
            let body = String(String.UnicodeScalarView(scalars[start..<end]))
            var value = named[body]
            if body.hasPrefix("#") {
                let hex = body.hasPrefix("#x") || body.hasPrefix("#X")
                if let number = UInt32(body.dropFirst(hex ? 2 : 1),radix:hex ? 16 : 10),
                   let scalar = UnicodeScalar(number),
                   [9,10,13].contains(number) || (0x20...0xD7FF).contains(number) ||
                    (0xE000...0xFFFD).contains(number) || (0x10000...0x10FFFF).contains(number) { value = String(scalar) }
            }
            if let value { result += value; cursor = scalars.index(after:end) }
            else { result.unicodeScalars.append(c); cursor = start }
        }
        return result
    }
}
