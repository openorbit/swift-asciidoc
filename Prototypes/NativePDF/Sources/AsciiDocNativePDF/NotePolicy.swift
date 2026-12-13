// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Interprets one literal XAD sink declaration as a native note policy. This
/// does not execute the surrounding layout tree or choose arbitrary regions.
public struct NativePDFNoteSink: Codable, Equatable, Sendable {
    public let kind: String
    public let scope: String

    public init(expression: String) throws {
        let (program, warnings) = LayoutDSLParser().parse(text: expression)
        guard warnings.isEmpty, let expressions = program?.expressions, expressions.count == 1,
              case .node(let node) = expressions[0] else {
            throw NativePDFError.unsupported("A note sink requires one valid literal sink(kind:..., scope:...) declaration.")
        }
        try self.init(node: node)
    }

    public init(node: LayoutNode) throws {
        guard node.name == "sink", node.children.isEmpty, node.args.count == 2 else {
            throw NativePDFError.unsupported("Only one literal sink(kind:..., scope:...) declaration is supported; complete layout programs require a layout engine.")
        }
        var values: [String: String] = [:]
        for arg in node.args {
            guard let name = arg.name, ["kind", "scope"].contains(name), values[name] == nil,
                  case .value(.string(let value)) = arg.value else {
                throw NativePDFError.unsupported("Note sink kind/scope must be unique literal string arguments.")
            }
            values[name] = value
        }
        guard let kind = values["kind"], let scope = values["scope"],
              (kind == "footnote" && scope == "page") || (kind == "endnote" && ["doc", "chapter"].contains(scope)) else {
            throw NativePDFError.unsupported("Supported note sinks are footnote/page, endnote/doc, and endnote/chapter.")
        }
        self.kind = kind; self.scope = scope
    }

    private enum CodingKeys: String, CodingKey { case kind, scope }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try values.decode(String.self, forKey: .kind)
        let scope = try values.decode(String.self, forKey: .scope)
        try self.init(node: .init(name: "sink", args: [
            .init(name: "kind", value: .value(.string(kind)), span: nil),
            .init(name: "scope", value: .value(.string(scope)), span: nil)], children: [], span: nil))
    }

    func placement(geometry: PageGeometry) throws -> NativePDFNotePlacement {
        if kind == "footnote" {
            guard geometry.columns == 1 else {
                throw NativePDFError.unsupported("XAD page footnote sinks require one body column until full-width page sinks are implemented; use native footnotes for column-bottom notes.")
            }
            return .footnotes
        }
        return scope == "doc" ? .documentEndnotes : .sectionEndnotes
    }
}

struct NoteNumberAssignment {
    let definitionID: String
    let id: String
    let number: Int
    let label: String
    let counter: String
    let ordinal: Int
}

enum NoteLabels {
    static func body(_ label: String, number: Int) -> String {
        label == String(number) ? label + ". " : label + " "
    }
}
