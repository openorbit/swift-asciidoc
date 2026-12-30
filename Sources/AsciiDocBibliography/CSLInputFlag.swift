// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Interpret the supported CSL-JSON Boolean, numeric and string flag forms
/// without applying general string/number truthiness or rewriting source data.
enum CSLInputFlag {
    static func isTrue(_ value: CSLValue?) -> Bool {
        switch value {
        case .bool(let value): return value
        case .number(let value): return value == 1
        case .string(let value): return ["true","1"].contains(value.lowercased())
        default: return false
        }
    }
}
