// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Shared locale grammar options and ordinal rules. Ordinal overrides replace
/// the suffix set atomically, while individual options inherit independently.
struct CSLLocaleRules: Sendable {
    var rules: [CSLNode] = [
        .init(name:"term",attributes:["name":"ordinal"],text:"th"),
        .init(name:"term",attributes:["name":"ordinal-01"],text:"st"),
        .init(name:"term",attributes:["name":"ordinal-02"],text:"nd"),
        .init(name:"term",attributes:["name":"ordinal-03"],text:"rd")
    ] + [11,12,13].map { .init(name:"term",attributes:["name":"ordinal-\($0)"],text:"th") }
    var monthGenders: [String:String] = [:]
    var limitToFirstDay = false
    var punctuationInQuote = true

    mutating func apply(_ locale: CSLNode) throws {
        let terms = locale.child("terms")?.children ?? []
        let ordinals = terms.filter { $0["name"] == "ordinal" || ($0["name"]?.hasPrefix("ordinal-") ?? false) }
        if !ordinals.isEmpty { rules = ordinals }
        for term in terms {
            for key in ["gender","gender-form"] {
                if let value = term[key], !["masculine","feminine"].contains(value) { throw CSLError("Invalid CSL term \(key).") }
            }
            if let match = term["match"], !["last-digit","last-two-digits","whole-number"].contains(match) { throw CSLError("Invalid CSL ordinal match.") }
            if let name = term["name"], name.hasPrefix("ordinal-") {
                guard name.count == 10, let number = Int(name.suffix(2)), (0...99).contains(number) else { throw CSLError("Invalid CSL ordinal term name.") }
            }
            if let name = term["name"], name.hasPrefix("month-"), (term["form"] ?? "long") == "long", let gender = term["gender"] { monthGenders[name] = gender }
        }
        let options = locale.children.filter { $0.name == "style-options" }
        guard options.count <= 1 else { throw CSLError("Duplicate CSL locale style-options.") }
        if let options = options.first {
            guard options.children.isEmpty, Set(options.attributes.keys).isSubset(of:["limit-day-ordinals-to-day-1","punctuation-in-quote"]) else { throw CSLError("Unsupported CSL locale style-options; unknown option.") }
            if let raw = options["punctuation-in-quote"] {
                guard ["true","false"].contains(raw) else { throw CSLError("Invalid CSL punctuation-in-quote.") }
                punctuationInQuote = raw == "true"
            }
            if let raw = options["limit-day-ordinals-to-day-1"] {
                guard ["true","false"].contains(raw) else { throw CSLError("Invalid CSL limit-day-ordinals-to-day-1.") }
                limitToFirstDay = raw == "true"
            }
        }
    }
    func day(_ number: Int, month: Int?) -> String {
        if limitToFirstDay && number != 1 { return String(number) }
        let gender = month.flatMap { monthGenders[String(format:"month-%02d",$0)] }
        let legacy = !rules.contains { $0["name"] == "ordinal" } && (1...4).allSatisfy { n in rules.contains { $0["name"] == String(format:"ordinal-%02d",n) } }
        if legacy {
            let digit = number % 10, teen = number % 100
            let index = (1...3).contains(digit) && !(11...13).contains(teen) ? digit : 4
            return String(number)+(rules.first { $0["name"] == String(format:"ordinal-%02d",index) }?.text ?? "")
        }
        var selected: (score:Int,text:String)?
        for rule in rules {
            if let form = rule["gender-form"], form != gender { continue }
            let rank: Int
            if rule["name"] == "ordinal" { rank = 0 }
            else {
                guard let target = rule["name"].flatMap({ Int($0.suffix(2)) }) else { continue }
                switch rule["match"] ?? (target < 10 ? "last-digit" : "last-two-digits") {
                case "whole-number": guard number == target else { continue }; rank = 3
                case "last-two-digits": guard number % 100 == target else { continue }; rank = 2
                default: guard number % 10 == target else { continue }; rank = 1
                }
            }
            let score = rank * 2 + (rule["gender-form"] == nil ? 0 : 1)
            if selected == nil || score > selected!.score { selected = (score,rule.text) }
        }
        return String(number)+(selected?.text ?? "")
    }
}
