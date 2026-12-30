// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// A bounded, locale-independent projection of unambiguous raw date strings.
/// Supplied structured/literal representations remain authoritative.
enum CSLRawDate {
    static func parts(_ raw: String) -> [[Int]]? {
        guard raw.utf8.count <= 21 else { return nil }
        let endpoints = raw.split(separator:"/",omittingEmptySubsequences:false)
        guard (1...2).contains(endpoints.count) else { return nil }
        var result: [[Int]] = []
        for endpoint in endpoints {
            if endpoints.count == 2, endpoint == ".." { result.append([0]); continue }
            let fields = endpoint.split(separator:"-",omittingEmptySubsequences:false)
            guard (1...3).contains(fields.count), fields[0].utf8.count == 4,
                  fields.dropFirst().allSatisfy({ $0.utf8.count == 2 }),
                  fields.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy({ (48...57).contains($0) }) }) else { return nil }
            let values = fields.compactMap { Int($0) }
            guard values.count == fields.count, (1...9999).contains(values[0]) else { return nil }
            if values.count == 2, (21...24).contains(values[1]) { result.append(values); continue }
            if values.count > 1, !(1...12).contains(values[1]) { return nil }
            if values.count > 2 {
                let year = values[0], month = values[1]
                let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
                let days = [31,leap ? 29 : 28,31,30,31,30,31,31,30,31,30,31]
                guard (1...days[month-1]).contains(values[2]) else { return nil }
            }
            result.append(values)
        }
        return result.contains(where:{ $0 != [0] }) ? result : nil
    }
    private static func parsed(_ raw: String) -> (parts:[[Int]],qualified:Bool)? {
        guard raw.utf8.count <= 22 else { return nil }
        if let last = raw.last, "?~%".contains(last) {
            // CSL has one date-level circa flag, not per-endpoint qualifiers.
            guard !raw.contains("/"), let values = parts(String(raw.dropLast())), values.count == 1 else { return nil }
            return (values,true)
        }
        return parts(raw).map { ($0,false) }
    }
    static func project(_ item: CSLItem) throws -> CSLItem {
        var fields = item.fields, changed = false
        for variable in CSLDateContent.variables {
            guard var date = fields[variable]?.object,
                  date["date-parts"] == nil, date["literal"] == nil,
                  let raw = date["raw"]?.string, let parsed = parsed(raw) else { continue }
            date["date-parts"] = .array(parsed.parts.map { .array($0.map { .number(Decimal($0)) }) })
            if parsed.qualified, date["circa"] == nil { date["circa"] = .bool(true) }
            fields[variable] = .object(date); changed = true
        }
        return changed ? try CSLItem(fields:fields,validation:.allowMissingOrEmptyType) : item
    }
}
