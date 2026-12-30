// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// CSL-JSON's legacy and EDTF-compatible structured season encodings.
enum CSLSeasons {
    static func index(_ month: Int, historical: Bool = false) -> Int? {
        if historical, (17...20).contains(month) { return month-16 }
        switch month {
        case 13...16: return month-12
        case 21...24: return month-20
        default: return nil
        }
    }
}
