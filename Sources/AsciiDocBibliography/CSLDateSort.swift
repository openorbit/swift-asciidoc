// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Chronological keys keep signed years separate from localized display text.
enum CSLDateSort {
    static func key(_ endpoints: [[Int]], selected: Set<Int> = [0,1,2]) -> [String] {
        guard let first = endpoints.first, !first.isEmpty else { return [] }
        func parts(_ values: [Int]) -> [String] {
            let year = selected.contains(0) ? values[0] : 0
            // Bias the signed value without arithmetic overflow, including
            // Int.min. Numeric string comparison then orders BC years inversely.
            let orderedYear = UInt(bitPattern:year) ^ (UInt(1) << (UInt.bitWidth-1))
            let seasonal = values.count > 1 && CSLSeasons.index(values[1]) != nil
            return [String(orderedYear)] + [1,2].map { index in
                String(!seasonal && selected.contains(index) && index < values.count ? values[index] : 0)
            }
        }
        // A single date precedes a range with the same start. Fixed-width key
        // components also keep subsequent macro/secondary keys aligned.
        let last = endpoints.count > 1 ? endpoints[1] : []
        return parts(first) + [last.isEmpty ? "0" : "1"] + (last.isEmpty ? ["0","0","0"] : parts(last))
    }
}
