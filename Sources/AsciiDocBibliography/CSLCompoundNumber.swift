// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Historical number fields may combine a primary number with labelled pages.
/// Keep this grammar separate from CSL's strict is-numeric predicate.
enum CSLCompoundNumber {
    static func hasExplicitLabel(_ text: String) -> Bool {
        text.range(of:#"^\s*(?:vol\.|fol\.|pp?\.|chap\.|sec\.)\s*\d"#,options:[.regularExpression,.caseInsensitive]) != nil
    }
    static func formatted(_ text: String, form: String, variable: String, locale: CSLLocaleRules, terms: [String:String]) -> String? {
        let pattern = #"^\s*([0-9]+),\s*p{1,2}\.\s*([0-9]+\s*[-–]\s*[0-9]+)\s*$"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),
              let first = Range(match.range(at:1),in:text), let page = Range(match.range(at:2),in:text),
              let primary = CSLNumber(String(text[first])), let pages = CSLNumber(String(text[page])) else { return nil }
        return primary.formatted(form:form,variable:variable,gender:locale.genders[variable],locale:locale) + ", " +
            (terms["page:short:plural"] ?? terms["page:short"] ?? "pp.") + " " + pages.formatted(form:"numeric",variable:"locator",gender:nil,locale:locale)
    }
}
