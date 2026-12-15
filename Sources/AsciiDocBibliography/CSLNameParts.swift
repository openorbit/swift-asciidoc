// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Structured particles remain distinct from the family name for display and sorting.
enum CSLNameParts {
    static func joined(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.reduce("") { result, part in
            guard let last = result.last else { return part }
            return result + ((last.isWhitespace || "-'’".contains(last)) ? "" : " ") + part
        }
    }
    static func sortKey(_ name: [String:CSLValue], demotion: String, short: Bool = false) -> [String] {
        if let literal = name["literal"]?.string {
            var value = literal
            for article in ["the ","an ","a "] where value.lowercased().hasPrefix(article) { value = String(value.dropFirst(article.count)); break }
            return [value,"","",""]
        }
        let particle = name["non-dropping-particle"]?.string ?? ""
        let family = name["family"]?.string ?? ""
        let dropping = short ? "" : name["dropping-particle"]?.string ?? ""
        return [demotion == "never" ? joined([particle,family]) : family,
                joined([dropping,demotion == "never" ? "" : particle]),
                short ? "" : name["given"]?.string ?? "",short ? "" : name["suffix"]?.string ?? ""]
    }
}
