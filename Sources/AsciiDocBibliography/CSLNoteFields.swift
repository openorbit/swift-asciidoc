// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Explicit legacy import syntax. Projection never changes the source record.
enum CSLNoteFields {
    static let names: Set<String> = ["author","editor","translator","collection-editor","container-author","director","editorial-director","illustrator","interviewer","original-author","recipient","reviewed-author","composer","contributor"]
    static func project(_ item: CSLItem) throws -> CSLItem {
        guard let note = item["note"]?.string else { return item }
        var fields = item.fields, lines = note.components(separatedBy:"\n"), changed = false
        var accumulated: [String:[CSLValue]] = [:]
        func populated(_ value: CSLValue?) -> Bool {
            switch value { case nil,.null,.bool(false),.string(""),.number(0): return false; default: return true }
        }
        for index in lines.indices {
            let line = lines[index].trimmingCharacters(in:.whitespacesAndNewlines)
            if line.isEmpty { continue }
            guard let colon = line.firstIndex(of:":") else { if index == 0 { continue }; break }
            let key = String(line[..<colon])
            let lower = !key.isEmpty && key.allSatisfy { $0.isASCII && ($0.isLowercase || $0 == "-" || $0 == "_") }
            let upper = !key.isEmpty && key.allSatisfy { $0.isASCII && $0.isUppercase }
            guard lower || upper else { if index == 0 { continue }; break }
            let value = String(line[line.index(after:colon)...]).trimmingCharacters(in:.whitespaces)
            guard key != "id", key != "note" else { continue }
            if names.contains(key) {
                guard !populated(item[key]) else { continue }
                let parts = value.components(separatedBy:"||").map { $0.trimmingCharacters(in:.whitespaces) }
                guard (1...2).contains(parts.count) else { continue }
                let name: [String:CSLValue] = parts.count == 1 ? ["literal":.string(parts[0])] : ["family":.string(parts[0]),"given":.string(parts[1])]
                accumulated[key,default:[]].append(.object(name))
                fields[key] = .array(accumulated[key]!)
            } else if CSLDateContent.variables.contains(key) {
                fields[key] = .object(["raw":.string(value)])
            } else {
                guard key == "type" || !populated(fields[key]) else { continue }
                fields[key] = .string(value)
            }
            lines[index] = ""; changed = true
        }
        guard changed else { return item }
        fields["note"] = .string(lines.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines))
        return try CSLItem(fields:fields,validation:.allowMissingOrEmptyType)
    }
}
