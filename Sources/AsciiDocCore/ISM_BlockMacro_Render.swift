//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

extension AdocBlockMacro: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty {
            out += ".\(t)\n"
        }
        let t = target ?? ""
        let attrParts = attributes.keys.sorted().compactMap { key -> String? in
            guard let val = attributes[key] else { return nil }
            if key == "alt" && attributes.count == 1 {
                return val
            }
            return "\(key)=\"\(val)\""
        }
        let attrString = attrParts.joined(separator: ",")
        out += "\(name)::\(t)[\(attrString)]\n\n"
    }
}
