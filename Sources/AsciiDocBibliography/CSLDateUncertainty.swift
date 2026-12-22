// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Read the source flag without interpreting literal or raw date prose.
enum CSLDateUncertainty {
    static func isUncertain(_ date: CSLValue?) -> Bool {
        switch date?.object?["circa"] {
        case .bool(let value): return value
        case .number(let value): return value == 1
        case .string(let value): return ["true","1"].contains(value.lowercased())
        default: return false
        }
    }
}
