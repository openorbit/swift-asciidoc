// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

public struct CSLError: Error, LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// A portable JSON value. Booleans and numbers never pass through NSNumber.
public indirect enum CSLValue: Codable, Equatable, Sendable {
    case string(String), number(Decimal), bool(Bool), array([CSLValue]), object([String: CSLValue]), null
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let x = try? c.decode(Bool.self) { self = .bool(x) }
        else if let x = try? c.decode(String.self) { self = .string(x) }
        else if let x = try? c.decode(Decimal.self) { self = .number(x) }
        else if let x = try? c.decode([CSLValue].self) { self = .array(x) }
        else { self = .object(try c.decode([String: CSLValue].self)) }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .string(let x): try c.encode(x)
        case .number(let x): try c.encode(x)
        case .bool(let x): try c.encode(x)
        case .array(let x): try c.encode(x)
        case .object(let x): try c.encode(x)
        }
    }
    public var string: String? { if case .string(let x) = self { x } else { nil } }
    public var object: [String: CSLValue]? { if case .object(let x) = self { x } else { nil } }
    public var array: [CSLValue]? { if case .array(let x) = self { x } else { nil } }
    var scalar: String? {
        switch self { case .string(let x): x; case .number(let x): x.description; default: nil }
    }
}

/// CSL-JSON fields stay structured, including names, date ranges, and extensions.
public struct CSLItem: Codable, Equatable, Sendable {
    public enum Validation: Sendable, Equatable {
        case strict
        /// Accept legacy/partial records without inventing a record type.
        case allowMissingType
        /// Also accept an explicitly empty type, preserving the original field.
        case allowMissingOrEmptyType
    }
    public static let validationUserInfoKey = CodingUserInfoKey(rawValue:"AsciiDocBibliography.CSLItem.validation")!
    public private(set) var fields: [String: CSLValue]
    public init(fields: [String: CSLValue]) throws {
        try self.init(fields:fields,validation:.strict)
    }
    public init(fields: [String: CSLValue], validation: Validation) throws {
        guard let id = fields["id"]?.scalar, !id.isEmpty,
              !id.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
              fields["type"].map({ value in
                  guard let type = value.string else { return false }
                  return !type.isEmpty || validation == .allowMissingOrEmptyType
              }) ?? (validation != .strict) else {
            throw CSLError("CSL items need a nonempty string/numeric id and a string type.")
        }
        for field in ["author", "editor", "translator"] {
            if let value = fields[field] {
                guard let names = value.array, names.allSatisfy({ $0.object != nil }) else {
                    throw CSLError("CSL \(field) must be an array of name objects in \(id).")
                }
            }
        }
        if let value = fields["categories"], value.array?.allSatisfy({ $0.string != nil }) != true {
            throw CSLError("CSL categories must be an array of strings in \(id).")
        }
        self.fields = fields
    }
    public init(from decoder: any Decoder) throws {
        try self.init(fields: decoder.singleValueContainer().decode([String: CSLValue].self),
                      validation:decoder.userInfo[Self.validationUserInfoKey] as? Validation ?? .strict)
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer(); try c.encode(fields)
    }
    public var id: String { fields["id"]!.scalar! }
    /// Empty only for explicitly accepted untyped records; the source field stays unchanged.
    public var type: String { fields["type"]?.string ?? "" }
    public var categories: [String] { fields["categories"]?.array?.compactMap(\.string) ?? [] }
    public subscript(_ field: String) -> CSLValue? { fields[field] }
}

public struct CSLSource: Sendable {
    public var name: String
    public var items: [CSLItem]
    public init(name: String, data: Data) throws {
        try self.init(name:name,data:data,validation:.strict)
    }
    public init(name: String, data: Data, validation: CSLItem.Validation) throws {
        self.name = name
        do {
            let decoder = JSONDecoder()
            decoder.userInfo[CSLItem.validationUserInfoKey] = validation
            items = try decoder.decode([CSLItem].self, from: data)
        }
        catch { throw CSLError("Invalid CSL-JSON source \(name): \(error.localizedDescription)") }
    }
    public init(name: String, items: [CSLItem]) { self.name = name; self.items = items }
}

public struct CSLCatalog: Sendable {
    public let items: [CSLItem]
    public let provenance: [String: String]
    public init(sources: [CSLSource]) throws {
        var items: [CSLItem] = [], origins: [String: String] = [:]
        for source in sources {
            for item in source.items {
                if let previous = origins[item.id] {
                    throw CSLError("Duplicate CSL id \(item.id) in \(previous) and \(source.name).")
                }
                origins[item.id] = source.name; items.append(item)
            }
        }
        self.items = items; provenance = origins
    }
}
