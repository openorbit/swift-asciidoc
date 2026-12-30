// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Zero-based CSL suffixes use bijective base 26: a…z, aa…az, ba… .
enum CSLYearSuffix {
    static func label(_ index: Int) -> String {
        precondition(index >= 0)
        var number = index, result = ""
        repeat {
            result.insert(Character(UnicodeScalar(97 + number % 26)!),at:result.startIndex)
            number = number / 26 - 1
        } while number >= 0
        return result
    }
}
