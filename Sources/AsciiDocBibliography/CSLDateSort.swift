// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Chronological keys keep signed years separate from localized display text.
enum CSLDateSort {
    /// A completely zero endpoint is an unknown boundary only in an explicitly
    /// two-ended range. Legacy input may pad its missing month/day with zero.
    static func isOpen(_ parts: [Int], endpointCount: Int) -> Bool {
        endpointCount == 2 && (1...3).contains(parts.count) && parts.allSatisfy { $0 == 0 }
    }

    static func key(_ endpoints: [[Int]], selected: Set<Int> = [0,1,2]) -> [String] {
        guard let first = endpoints.first, !first.isEmpty else { return [] }
        // Open-bound tags and ignored season components cannot supply a key
        // when no selected chronological component remains. A real year zero
        // still counts as a supplied year in a single finite date.
        guard endpoints.contains(where:{ values in
            guard !isOpen(values,endpointCount:endpoints.count) else { return false }
            let seasonal = values.count > 1 && CSLSeasons.index(values[1]) != nil
            return selected.contains { values.indices.contains($0) && ($0 == 0 || !seasonal) }
        }) else { return [] }
        // Open bounds have separate tags outside the full finite signed range.
        func parts(_ values: [Int], end: Bool = false) -> [String] {
            if isOpen(values,endpointCount:endpoints.count) { return [end ? "2" : "0","0","0","0"] }
            let year = selected.contains(0) ? values[0] : 0
            // Bias the signed value without arithmetic overflow, including
            // Int.min. Numeric string comparison then orders BC years inversely.
            let orderedYear = UInt(bitPattern:year) ^ (UInt(1) << (UInt.bitWidth-1))
            let seasonal = values.count > 1 && CSLSeasons.index(values[1]) != nil
            return ["1",String(orderedYear)] + [1,2].map { index in
                String(!seasonal && selected.contains(index) && index < values.count ? values[index] : 0)
            }
        }
        // A single date precedes a range with the same start. Fixed-length keys
        // also keep subsequent macro/secondary keys aligned.
        let last = endpoints.count > 1 ? endpoints[1] : []
        return parts(first) + [last.isEmpty ? "0" : "1"] + (last.isEmpty ? ["0","0","0","0"] : parts(last,end:true))
    }
}
