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
    public var columns: Int = 1
    public var columnGap: Double = 24
    public init(width: Double = 595.28, height: Double = 841.89, left: Double = 58, right: Double = 58,
                top: Double = 91, bottom: Double = 69, columns: Int = 1, columnGap: Double = 24) {
        self.width = width; self.height = height; self.left = left; self.right = right
        self.top = top; self.bottom = bottom; self.columns = columns; self.columnGap = columnGap
    }
    var contentWidth: Double { width - left - right }
    var columnWidth: Double { (contentWidth - Double(columns - 1) * columnGap) / Double(columns) }

    func validate() throws {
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
            if let duplex = master["duplex"], duplex != .bool(false) {
                throw NativePDFError.unsupported("Duplex page masters are outside this renderer.")
            }
            if let size = master["size"] {
                guard case .string(let value) = size else { throw NativePDFError.invalidPageGeometry }
                (result.width, result.height) = try pageSize(value)
            }
            if let margins = master["margins"] {
                guard case .dictionary(let values) = margins,
                      Set(values.keys).isSubset(of: ["top", "right", "bottom", "left"]) else {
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
                result.left = try margin("left", fallback: result.left)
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
