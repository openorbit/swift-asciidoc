// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Structured particles remain distinct from the family name for display and sorting.
enum CSLNameParts {
    /// Apply a caller-selected legacy default in a derived catalog view. Explicit
    /// per-name flags and structured particles remain authoritative.
    static func project(_ item: CSLItem, variables: Set<String>) throws -> CSLItem {
        var fields = item.fields, changed = false
        for variable in variables {
            guard let values = fields[variable]?.array else { continue }
            let names = values.map { value -> CSLValue in
                guard var source = value.object,
                      source["literal"]?.string == nil, source["parse-names"] == nil,
                      source["family"]?.string != nil || source["given"]?.string != nil else { return value }
                source["parse-names"] = .bool(true)
                var name = parsed(source)
                name.removeValue(forKey:"parse-names")
                return .object(name)
            }
            if names != values { fields[variable] = .array(names); changed = true }
        }
        return changed ? try CSLItem(fields:fields,validation:.allowMissingOrEmptyType) : item
    }

    /// Chinese/Japanese abbreviation terms attach without an invented space.
    /// A term's supplied leading whitespace is already its own separator.
    /// Explicit name delimiters are selected separately by the name-list rules.
    static func etAlSpace(_ term: String) -> String {
        term.range(of:#"\A[\p{Han}\p{Hiragana}\p{Katakana}\s]"#,options:.regularExpression) == nil ? " " : ""
    }

    /// Boundary whitespace explicitly supplies a conjunction's padding. Keep
    /// those literal boundaries instead of adding ordinary name-list spaces.
    static func conjunctionSpace(_ term: String) -> String {
        term.first?.isWhitespace == true || term.last?.isWhitespace == true ? "" : " "
    }

    /// Optional input rescue is a derived view, never a rewrite of CSL-JSON.
    static func parsed(_ source: [String:CSLValue]) -> [String:CSLValue] {
        let flag = source["parse-names"]
        let enabled = CSLInputFlag.isTrue(flag)
        guard source["literal"]?.string == nil, flag == nil || enabled else { return source }
        var name = source
        // An explicit legacy quote wrapper protects the entire surname even
        // when particle inference is disabled by default. Opt-outs above keep
        // the original text, and markup-bearing fields retain their own syntax.
        var protectedFamily = false
        if let raw = source["family"]?.string, !raw.contains("<") {
            let family = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if family.count >= 2 && family.first == "\"" && family.last == "\"" {
                name["family"] = .string(String(family.dropFirst().dropLast()))
                if source["non-dropping-particle"]?.string == nil { name["non-dropping-particle"] = .string("") }
                protectedFamily = true
            }
        }
        // Legacy CSL input can put a suffix after a single comma in "given".
        // Explicit structured fields and parsing opt-outs remain authoritative.
        if source["suffix"] == nil,
           let family = source["family"]?.string, !family.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
           let given = source["given"]?.string, !given.contains("<"), !given.contains(where:{ "\"“”".contains($0) }),
           let comma = given.firstIndex(of:","), !given[given.index(after:comma)...].contains(",") {
            let first = String(given[..<comma]).trimmingCharacters(in:.whitespacesAndNewlines)
            var suffix = String(given[given.index(after:comma)...]).trimmingCharacters(in:.whitespacesAndNewlines)
            let commaSuffix = suffix.first == "!"
            if commaSuffix { suffix = String(suffix.dropFirst()).trimmingCharacters(in:.whitespacesAndNewlines) }
            if !first.isEmpty, !suffix.isEmpty {
                name["given"] = .string(first)
                name["suffix"] = .string(suffix)
                if source["comma-suffix"] == nil, commaSuffix { name["comma-suffix"] = .bool(true) }
            }
        }
        // Particle inference remains an explicit opt-in.
        guard enabled else { return name }
        if !protectedFamily, source["non-dropping-particle"]?.string == nil,
           let raw = source["family"]?.string, !raw.contains("<") {
            let family = raw.trimmingCharacters(in:.whitespacesAndNewlines)
            let expression = try! NSRegularExpression(pattern:#"^((?:['’]?[\p{Ll}\p{M}]+(?:['’\-]|\.\s*|\s+))+)(?=\p{Lu})"#)
            if let match = expression.firstMatch(in:family,range:NSRange(family.startIndex...,in:family)),
               let prefix = Range(match.range(at:1),in:family) {
                name["non-dropping-particle"] = .string(String(family[prefix]).trimmingCharacters(in:.whitespacesAndNewlines))
                name["family"] = .string(String(family[prefix.upperBound...]))
            }
        }
        if source["dropping-particle"]?.string == nil, let given = name["given"]?.string,
           !given.contains("<"), !given.contains(",") {
            let words = given.split(whereSeparator: \.isWhitespace).map(String.init)
            var start = words.count
            while start > 0 && words[start-1].range(of:#"^['’]?[\p{Ll}][\p{Ll}\p{M}'’.\-]*$"#,options:.regularExpression) != nil { start -= 1 }
            if start > 0 && start < words.count {
                name["given"] = .string(words[..<start].joined(separator:" "))
                name["dropping-particle"] = .string(words[start...].joined(separator:" "))
            }
        }
        return name
    }

    static func display(_ source: [String:CSLValue]) -> [String:CSLValue] {
        var name = parsed(source)
        guard name["literal"]?.string == nil else { return name }
        for field in ["given","family","dropping-particle","non-dropping-particle","suffix"] {
            guard let text = name[field]?.string else { continue }
            var chars = Array(text), inTag = false
            for i in chars.indices {
                if chars[i] == "<" { inTag = true }
                if !inTag && chars[i] == "'" && ((i > 0 && chars[i-1].isLetter) || (i+1 < chars.count && chars[i+1].isLetter)) { chars[i] = "’" }
                if chars[i] == ">" { inTag = false }
            }
            name[field] = .string(String(chars))
        }
        return name
    }

    /// An explicit name-order hint is independent of script recognition and
    /// does not disable the style's ordinary initialization of romanized names.
    static func staticOrdering(_ name: [String:CSLValue]) -> Bool {
        name["literal"]?.string == nil && CSLInputFlag.isTrue(name["static-ordering"])
    }

    /// Recognize unambiguously East Asian structured names without inferring
    /// order from the processor locale or a romanized spelling.
    static func familyFirst(_ name: [String:CSLValue]) -> Bool {
        guard name["literal"]?.string == nil,
              ["suffix","dropping-particle","non-dropping-particle"].allSatisfy({ (name[$0]?.string ?? "").isEmpty }) else { return false }
        let family = CSLInputMarkup.plain(name["family"]?.string ?? "")
        let given = CSLInputMarkup.plain(name["given"]?.string ?? "")
        func asian(_ text: String) -> Bool {
            text.range(of:#"\A[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{M}\s・·ー]+\z"#,options:.regularExpression) != nil &&
                text.range(of:#"[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]"#,options:.regularExpression) != nil
        }
        return asian(family) && (given.isEmpty || asian(given))
    }

    static func joined(_ parts: [String], tightParticles: Bool = true) -> String {
        parts.filter { !$0.isEmpty }.reduce("") { result, part in
            guard let last = result.last else { return part }
            return result + ((last.isWhitespace || (tightParticles && "-'’".contains(last))) ? "" : " ") + part
        }
    }
    static func sortKey(_ source: [String:CSLValue], demotion: String, short: Bool = false, initializeWith: String? = nil, initialize: Bool = true, hyphenate: Bool = true) -> [String] {
        let name = parsed(source)
        if let literal = name["literal"]?.string {
            var value = CSLInputMarkup.plain(literal)
            for article in ["the ","an ","a "] where value.lowercased().hasPrefix(article) { value = String(value.dropFirst(article.count)); break }
            return [comparisonText(value),"","",""]
        }
        if familyFirst(name) {
            return [comparisonText(CSLInputMarkup.plain(name["family"]?.string ?? "")),"",
                    short ? "" : comparisonText(CSLInputMarkup.plain(name["given"]?.string ?? "")),""]
        }
        let particle = CSLInputMarkup.plain(name["non-dropping-particle"]?.string ?? "")
        let family = CSLInputMarkup.plain(name["family"]?.string ?? "")
        let dropping = short ? "" : CSLInputMarkup.plain(name["dropping-particle"]?.string ?? "")
        var given = CSLInputMarkup.plain(name["given"]?.string ?? "")
        if family.isEmpty {
            // A sole given name is the identifying name, never an initial.
            return [comparisonText(joined([particle,short ? "" : given],tightParticles:false)),"","",""]
        }
        if !short, let initializeWith {
            given = CSLNameInitialization.format(given,with:initializeWith,initialize:initialize,hyphenate:hyphenate)
        }
        let keepParticle = demotion == "never" || staticOrdering(name)
        return [keepParticle ? joined([particle,family],tightParticles:false) : family,
                joined([dropping,keepParticle ? "" : particle],tightParticles:false),
                short ? "" : given,short ? "" : CSLInputMarkup.plain(name["suffix"]?.string ?? "")].map(comparisonText)
    }
    /// Ignore punctuation after joining decoded comparison components. Sorting
    /// keeps word boundaries between particles; display may join them tightly.
    private static func comparisonText(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !CharacterSet.punctuationCharacters.contains($0)
        }))
    }
}
