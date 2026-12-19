// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

public struct NativePDFCaptionPolicy: Codable, Equatable, Sendable {
    public enum Position: String, Codable, Sendable { case top, bottom, none }
    public enum Alignment: String, Codable, Sendable { case left, center, right }
    public var position: Position
    /// Nil preserves the renderer default: image alignment for figures, left for other kinds.
    public var alignment: Alignment?
    public init(position: Position = .top, alignment: Alignment? = nil) {
        self.position = position; self.alignment = alignment
    }
}

struct ObjectCaption {
    let kind: String
    let bodyBlockID: Int
    let policy: NativePDFCaptionPolicy
}

struct PositionedCaption: Codable {
    let kind: String
    let bodyBlockID: Int
    let captionBlockID: Int
    let position: NativePDFCaptionPolicy.Position
    let alignment: NativePDFCaptionPolicy.Alignment
    let lineIndices: [Int]
}

enum CaptionPolicies {
    static let kinds: Set<String> = ["figure", "table", "listing", "literal", "equation"]
    static func resolve(_ document: AdocDocument, base: [String: NativePDFCaptionPolicy]) throws -> [String: NativePDFCaptionPolicy] {
        var result = base
        guard let value = document.typedAttributes["objects"] else {
            if (document.attributes["objects"] ?? nil) != nil { throw NativePDFError.unsupported("objects requires valid typed XAD attributes.") }
            return result
        }
        guard case .dictionary(let objects) = value else { throw NativePDFError.unsupported("objects must be a dictionary.") }
        for (kind, value) in objects {
            guard case .dictionary(let values) = value, Set(values.keys).isSubset(of: ["label", "caption"]) else {
                throw NativePDFError.unsupported("Object presentation supports label and caption policies.")
            }
            guard let caption = values["caption"] else { continue }
            guard kinds.contains(kind), case .dictionary(let fields) = caption,
                  Set(fields.keys).isSubset(of: ["position", "align"]) else {
                throw NativePDFError.unsupported("Caption policies support position/align for figure, table, listing, literal, and equation.")
            }
            var policy = result[kind] ?? defaults(kind)
            if let value = fields["position"] {
                guard case .string(let text) = value, let position = NativePDFCaptionPolicy.Position(rawValue: text) else {
                    throw NativePDFError.unsupported("Caption position must be top, bottom, or none.")
                }
                policy.position = position
            }
            if let value = fields["align"] {
                guard case .string(let text) = value, let alignment = NativePDFCaptionPolicy.Alignment(rawValue: text) else {
                    throw NativePDFError.unsupported("Caption alignment must be left, center, or right.")
                }
                policy.alignment = alignment
            }
            result[kind] = policy
        }
        return result
    }
    static func defaults(_ kind: String) -> NativePDFCaptionPolicy { .init(position: kind == "figure" ? .bottom : .top) }
    static func overridden(_ base: NativePDFCaptionPolicy, attributes: [String: String]) throws -> NativePDFCaptionPolicy {
        var result = base
        if let text = attributes["captionpos"] {
            guard let value = NativePDFCaptionPolicy.Position(rawValue: text) else { throw NativePDFError.unsupported("captionpos must be top, bottom, or none.") }
            result.position = value
        }
        if let text = attributes["captionalign"] {
            guard let value = NativePDFCaptionPolicy.Alignment(rawValue: text) else { throw NativePDFError.unsupported("captionalign must be left, center, or right.") }
            result.alignment = value
        }
        return result
    }

    /// Counters have already run in semantic source order. Move only the caption,
    /// retaining object identity and moving its navigation/registry to the body.
    static func relocate(_ blocks: [FlowBlock]) -> [FlowBlock] {
        let trailing = blocks.filter { $0.kind == .caption && $0.caption?.policy.position == .bottom }
        let ids = Set(trailing.map(\.id))
        let byBody = Dictionary(uniqueKeysWithValues: trailing.map { ($0.caption!.bodyBlockID, $0) })
        var result: [FlowBlock] = []
        for var block in blocks where !ids.contains(block.id) {
            if var caption = byBody[block.id] {
                block.trailingCaptionID = caption.id
                block.references += caption.references; caption.references = []
                block.objects += caption.objects.map { item in var value = item; value.blockID = block.id; return value }
                caption.objects = []
                result += [block, caption]
            } else { result.append(block) }
        }
        return result
    }
}
