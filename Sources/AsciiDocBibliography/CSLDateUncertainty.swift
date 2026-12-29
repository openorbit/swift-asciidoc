// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Read the source flag without interpreting literal or raw date prose.
enum CSLDateUncertainty {
    static func isUncertain(_ date: CSLValue?) -> Bool {
        CSLInputFlag.isTrue(date?.object?["circa"])
    }
}
