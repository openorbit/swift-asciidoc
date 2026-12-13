// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Native body geometry from the existing XAD default page master. Columns
/// are a prototype option until the layout-program bridge supplies regions.
public struct NativePDFPageGeometry: Codable, Equatable, Sendable {
    public var width: Double = 595.28
    public var height: Double = 841.89
    public var left: Double = 58
    public var right: Double = 58
    public var top: Double = 91
    public var bottom: Double = 69
    /// Recto left/right margins mirror on verso; parity follows physical pages.
    public var duplex: Bool = false
    /// Optional physical verso margins; their total must equal left + right.
    public var versoLeft: Double?
    public var versoRight: Double?
    public var columns: Int = 1
    public var columnGap: Double = 24
    public init(width: Double = 595.28, height: Double = 841.89, left: Double = 58, right: Double = 58,
                top: Double = 91, bottom: Double = 69, columns: Int = 1, columnGap: Double = 24,
                duplex: Bool = false, versoLeft: Double? = nil, versoRight: Double? = nil) {
        self.width = width; self.height = height; self.left = left; self.right = right
        self.top = top; self.bottom = bottom; self.columns = columns; self.columnGap = columnGap
        self.duplex = duplex; self.versoLeft = versoLeft; self.versoRight = versoRight
    }
    var contentWidth: Double { width - left - right }
    var columnWidth: Double { (contentWidth - Double(columns - 1) * columnGap) / Double(columns) }

    func margins(page: Int) -> (left: Double, right: Double) {
        duplex && page % 2 == 1 ? (versoLeft ?? right, versoRight ?? left) : (left, right)
    }

    func validate() throws {
        let verso = margins(page: 1)
        guard [verso.left, verso.right].allSatisfy({ $0.isFinite && $0 >= 0 }),
              abs(verso.left + verso.right - left - right) < 0.00001,
              duplex || (versoLeft == nil && versoRight == nil) else {
            throw NativePDFError.unsupported("Recto and verso must have equal body dimensions; verso margins require duplex.")
        }
        guard [width, height, left, right, top, bottom, columnGap].allSatisfy(\.isFinite),
              width > 0, height > 0, [left, right, top, bottom, columnGap].allSatisfy({ $0 >= 0 }),
              (1...8).contains(columns), columnWidth >= 48, height - top - bottom >= 66 else {
            throw NativePDFError.invalidPageGeometry
        }
    }

    static func resolve(_ document: AdocDocument, columns: Int = 1, columnGap: Double = 24) throws -> Self {
        var result = Self(columns: columns, columnGap: columnGap)
        if let value = document.typedAttributes["page.masters"] {
            guard case .dictionary(let masters) = value,
                  case .dictionary(let master)? = masters["default"] else {
                throw NativePDFError.unsupported("page.masters requires a default master dictionary.")
            }
            guard Set(master.keys).isSubset(of: ["size", "margins", "duplex"]) else {
                throw NativePDFError.unsupported("Unsupported default page-master property.")
            }
            if let duplex = master["duplex"] {
                guard case .bool(let value) = duplex else { throw NativePDFError.invalidPageGeometry }
                result.duplex = value
            }
            if let size = master["size"] {
                guard case .string(let value) = size else { throw NativePDFError.invalidPageGeometry }
                (result.width, result.height) = try pageSize(value)
            }
            if let margins = master["margins"] {
                guard case .dictionary(let values) = margins,
                      Set(values.keys).isSubset(of: ["top", "right", "bottom", "left", "inner", "outer", "recto", "verso"]) else {
                    throw NativePDFError.invalidPageGeometry
                }
                func margin(_ name: String, fallback: Double) throws -> Double {
                    guard let value = values[name] else { return fallback }
                    guard case .string(let text) = value else { throw NativePDFError.invalidPageGeometry }
                    return try points(text)
                }
                result.top = try margin("top", fallback: result.top)
                result.right = try margin("right", fallback: result.right)
                result.bottom = try margin("bottom", fallback: result.bottom)
                result.left = try margin("inner", fallback: margin("left", fallback: result.left))
                result.right = try margin("outer", fallback: result.right)
                if values["inner"] != nil || values["outer"] != nil || values["recto"] != nil || values["verso"] != nil {
                    guard result.duplex, values["left"] == nil, values["right"] == nil else {
                        throw NativePDFError.unsupported("Binding margins require duplex and cannot be mixed with left/right margins.")
                    }
                }
                func side(_ name: String, left: Double, right: Double) throws -> (Double, Double) {
                    guard let value = values[name] else { return (left, right) }
                    guard case .dictionary(let side) = value,
                          Set(side.keys).isSubset(of: ["inner", "outer", "top", "bottom"]) else { throw NativePDFError.invalidPageGeometry }
                    func length(_ key: String, _ fallback: Double) throws -> Double {
                        guard let value = side[key] else { return fallback }
                        guard case .string(let text) = value else { throw NativePDFError.invalidPageGeometry }
                        return try points(text)
                    }
                    guard abs(try length("top", result.top) - result.top) < 0.00001,
                          abs(try length("bottom", result.bottom) - result.bottom) < 0.00001 else {
                        throw NativePDFError.unsupported("Recto and verso must have equal body dimensions.")
                    }
                    return name == "recto" ? (try length("inner", left), try length("outer", right)) :
                        (try length("outer", left), try length("inner", right))
                }
                let commonLeft = result.left, commonRight = result.right
                (result.left, result.right) = try side("recto", left: commonLeft, right: commonRight)
                if values["recto"] != nil || values["verso"] != nil {
                    (result.versoLeft, result.versoRight) = try side("verso", left: commonRight, right: commonLeft)
                }
            }
        } else if (document.attributes["page.masters"] ?? nil) != nil {
            throw NativePDFError.unsupported("page.masters must contain a valid XAD object.")
        }
        try result.validate()
        return result
    }

    static func points(_ text: String) throws -> Double {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for (unit, scale) in [("pt", 1.0), ("mm", 72.0 / 25.4), ("cm", 72.0 / 2.54), ("in", 72.0)] {
            if value.hasSuffix(unit), let number = Double(value.dropLast(unit.count).trimmingCharacters(in: .whitespaces)),
               number.isFinite, number >= 0 { return number * scale }
        }
        throw NativePDFError.invalidPageGeometry
    }

    private static func pageSize(_ text: String) throws -> (Double, Double) {
        var parts = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let landscape = parts.last == "landscape"
        let portrait = parts.last == "portrait"
        if landscape || portrait { parts.removeLast() }
        let size: (Double, Double)
        switch parts {
        case ["a4"]: size = (595.28, 841.89)
        case ["a5"]: size = (419.53, 595.28)
        case ["letter"]: size = (612, 792)
        case ["legal"]: size = (612, 1008)
        default:
            guard parts.count == 2 else { throw NativePDFError.invalidPageGeometry }
            size = try (points(parts[0]), points(parts[1]))
        }
        if landscape { return (max(size.0, size.1), min(size.0, size.1)) }
        if portrait { return (min(size.0, size.1), max(size.0, size.1)) }
        return size
    }
}

typealias PageGeometry = NativePDFPageGeometry
