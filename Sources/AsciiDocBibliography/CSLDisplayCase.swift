// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// A semantic region and its boundary within one word-case scope.
struct CSLCaseRegion {
    var nodes: [AdocInline]
    var protectedCase: Set<Int> = []
    var separator = ""
}

enum CSLDisplayCase {
    /// Transparent temporary wrappers retain region ownership through scalar
    /// edits. Neither the wrappers nor virtual separators escape into output.
    static func apply(_ regions: [CSLCaseRegion], form: CSLWordCase.Form?, stripPeriods: Bool, locale: Locale) -> [CSLCaseRegion] {
        var nodes: [AdocInline] = [], slots: [Int] = [], flags: [Bool] = []
        for region in regions {
            if !region.separator.isEmpty {
                nodes.append(.text(region.separator,span:nil))
                flags += Array(repeating:false,count:region.separator.unicodeScalars.count)
            }
            slots.append(nodes.count)
            nodes.append(.styled(region.nodes,style:.init(),span:nil))
            flags += scalarFlags(region.nodes.plainText(),protectedCase:region.protectedCase)
        }
        var protection = graphemeProtection(nodes.plainText(),flags:flags)
        let converted = CSLWordCase.apply(nodes,protectedCase:&protection,form:form,stripPeriods:stripPeriods,locale:locale)
        let outputFlags = scalarFlags(converted.plainText(),protectedCase:protection)
        var result = regions, cursor = 0, regionIndex = 0
        for (index,node) in converted.enumerated() {
            let text = [node].plainText()
            if regionIndex < slots.count, index == slots[regionIndex], case .styled(let children,_,_) = node {
                result[regionIndex].nodes = children
                result[regionIndex].protectedCase = graphemeProtection(text,flags:outputFlags,offset:cursor)
                regionIndex += 1
            }
            cursor += text.unicodeScalars.count
        }
        return result
    }
    private static func scalarFlags(_ text: String, protectedCase: Set<Int>) -> [Bool] {
        text.enumerated().flatMap { index,character in
            Array(repeating:protectedCase.contains(index),count:String(character).unicodeScalars.count)
        }
    }
    private static func graphemeProtection(_ text: String, flags: [Bool], offset: Int = 0) -> Set<Int> {
        var cursor = offset, result = Set<Int>()
        for (index,character) in text.enumerated() {
            let end = cursor + String(character).unicodeScalars.count
            if flags[cursor..<end].contains(true) { result.insert(index) }
            cursor = end
        }
        return result
    }
}
