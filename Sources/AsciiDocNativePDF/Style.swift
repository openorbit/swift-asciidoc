// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
import SwiftPDF

public enum NativePDFTextRole: String, Codable, CaseIterable, Sendable {
    case title, heading, body, caption, listing, literal, imageCaption, tableCell, contentsEntry, footnote, endnote, equation, bibliography
}

public struct NativePDFTextStyle: Codable, Equatable, Sendable {
    public var size: Double
    public var leading: Double
    public var spaceBefore: Double
    public var spaceAfter: Double
    public init(size: Double, leading: Double, spaceBefore: Double = 0, spaceAfter: Double = 10) {
        self.size = size; self.leading = leading; self.spaceBefore = spaceBefore; self.spaceAfter = spaceAfter
    }
}

public struct NativePDFColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public init(red: Double, green: Double, blue: Double) { self.red = red; self.green = green; self.blue = blue }
    public init(hex: String) throws {
        guard hex.count == 7, hex.first == "#", let value = UInt32(hex.dropFirst(), radix: 16) else {
            throw NativePDFError.invalidStyle("Colors must use #RRGGBB notation.")
        }
        red = Double((value >> 16) & 255) / 255
        green = Double((value >> 8) & 255) / 255
        blue = Double(value & 255) / 255
    }
    var pdf: PDFColor { .rgb(red: red, green: green, blue: blue) }
    static func gray(_ value: Double) -> Self { .init(red: value, green: value, blue: value) }
}

/// Geometry and drawing consume this same resolved style. Document XAD style
/// values overlay the caller's base; explicit page geometry is a separate option.
public struct NativePDFStyle: Codable, Equatable, Sendable {
    public enum ParagraphAlignment: String, Codable, Sendable { case left, justified = "justify" }
    public var paragraphAlignment: ParagraphAlignment = .left
    public var hyphenate: Bool = false
    public var hyphenationLanguage: String = "en-US"
    /// Maximum extra space per eligible space, as a multiple of the narrowest
    /// natural space on the line. Lines exceeding the cap remain ragged.
    public var maximumWordSpaceExpansion: Double = 1.5
    public var equationAlignment: NativePDFCaptionPolicy.Alignment = .center
    public var captions: [String: NativePDFCaptionPolicy] = [:]
    private var text: [NativePDFTextRole: NativePDFTextStyle]
    public var textColor: NativePDFColor = .init(red: 0.12, green: 0.16, blue: 0.19)
    public var accentColor: NativePDFColor = .init(red: 0.10, green: 0.35, blue: 0.38)
    public var mutedColor: NativePDFColor = .gray(0.42)
    public var verbatimBackground: NativePDFColor = .gray(0.965)
    public var verbatimBorder: NativePDFColor = .gray(0.83)
    public var tableHeaderBackground: NativePDFColor = .init(red: 0.90, green: 0.95, blue: 0.95)
    public var tableBorder: NativePDFColor = .gray(0.78)
    public var pageRuleColor: NativePDFColor = .gray(0.82)
    public var columnRuleColor: NativePDFColor = .gray(0.9)
    public var generatedListIndent: Double = 14
    public var generatedListPageGap: Double = 12
    /// Maximum share of a body region reserved for notes while body text flows.
    /// Regions containing only continuations may use the complete body height.
    public var footnoteMaximumFraction: Double = 0.4
    public var runningTextSize: Double = 8
    public var verbatimPadding: Double = 8
    public var verbatimContinuationInset: Double = 8
    public var verbatimTabWidth: Int = 4
    public var tablePadding: Double = 6
    public var imageCaptionGap: Double = 6
    public var bibliographyLabelGap: Double = 8
    public var bibliographyMinimumLabelWidth: Double = 18
    public var bibliographyParagraphSpacing: Double = 4
    public var listMarkerGap: Double = 8
    public var listMinimumMarkerWidth: Double = 14
    public var listItemSpacing: Double = 8
    public var listPrincipalSpacing: Double = 4
    public var listSpacingAfter: Double = 10

    public init() {
        text = [.title: .init(size: 25, leading: 33, spaceAfter: 18),
            .heading: .init(size: 14.5, leading: 22, spaceBefore: 16, spaceAfter: 7),
            .body: .init(size: 11.2, leading: 17),
            .caption: .init(size: 10, leading: 15, spaceBefore: 4, spaceAfter: 5),
            .listing: .init(size: 9.2, leading: 14, spaceBefore: 6, spaceAfter: 12),
            .literal: .init(size: 9.2, leading: 14, spaceBefore: 6, spaceAfter: 12),
            .imageCaption: .init(size: 10, leading: 15, spaceBefore: 8, spaceAfter: 12),
            .tableCell: .init(size: 10, leading: 15, spaceBefore: 6, spaceAfter: 12),
            .bibliography: .init(size: 10.5, leading: 16, spaceAfter: 9),
            .equation: .init(size: 12.4, leading: 20, spaceBefore: 8, spaceAfter: 12),
            .endnote: .init(size: 10.5, leading: 16, spaceAfter: 8),
            .footnote: .init(size: 8.8, leading: 12, spaceAfter: 4),
            .contentsEntry: .init(size: 10.5, leading: 16, spaceAfter: 5)]
    }

    public subscript(_ role: NativePDFTextRole) -> NativePDFTextStyle {
        get { text[role] ?? Self()[role] }
        set { text[role] = newValue }
    }

    func validate() throws {
        guard Set(captions.keys).isSubset(of: CaptionPolicies.kinds) else { throw NativePDFError.invalidStyle("Unknown native caption kind.") }
        guard maximumWordSpaceExpansion.isFinite, (0...4).contains(maximumWordSpaceExpansion),
              (!hyphenate || !hyphenationLanguage.isEmpty) else { throw NativePDFError.invalidStyle("Paragraph word-space expansion must be 0...4 and a hyphenation language is required.") }
        for role in NativePDFTextRole.allCases {
            let value = self[role]
            guard [value.size, value.leading, value.spaceBefore, value.spaceAfter].allSatisfy(\.isFinite),
                  value.size > 0, value.leading >= value.size * 1.2, value.spaceBefore >= 0, value.spaceAfter >= 0 else {
                throw NativePDFError.invalidStyle("\(role.rawValue) needs positive size, leading of at least 1.2 times its size, and nonnegative spacing.")
            }
        }
        guard footnoteMaximumFraction.isFinite, footnoteMaximumFraction > 0, footnoteMaximumFraction <= 1 else {
            throw NativePDFError.invalidStyle("Footnote maximum fraction must be greater than zero and at most one.")
        }
        guard runningTextSize.isFinite, runningTextSize > 0 else {
            throw NativePDFError.invalidStyle("Running text needs a positive, finite size.")
        }
        guard [generatedListIndent, generatedListPageGap, verbatimPadding, verbatimContinuationInset, tablePadding, imageCaptionGap,
               listMarkerGap, listMinimumMarkerWidth, listItemSpacing, listPrincipalSpacing, listSpacingAfter,
               bibliographyLabelGap, bibliographyMinimumLabelWidth, bibliographyParagraphSpacing]
            .allSatisfy({ $0.isFinite && $0 >= 0 }), (1...32).contains(verbatimTabWidth) else {
            throw NativePDFError.invalidStyle("Padding, insets, gaps, and list spacing must be finite and nonnegative; tab width must be 1...32.")
        }
        for color in [textColor, accentColor, mutedColor, verbatimBackground, verbatimBorder,
                      tableHeaderBackground, tableBorder, pageRuleColor, columnRuleColor] {
            guard [color.red, color.green, color.blue].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else {
                throw NativePDFError.invalidStyle("RGB components must be finite and between zero and one.")
            }
        }
    }

    static func resolve(_ document: AdocDocument, base: Self, fonts: NativePDFFontSet) throws -> Self {
        var result = base
        result.captions = try CaptionPolicies.resolve(document, base: base.captions)
        if let language = document.attributes["lang"] ?? nil { result.hyphenationLanguage = language }
        guard let value = document.typedAttributes["style"] else {
            if (document.attributes["style"] ?? nil) != nil { throw NativePDFError.invalidStyle("style requires an XAD object; parse with XAD enabled.") }
            try result.validate()
            return result
        }
        func object(_ value: XADAttributeValue, keys: Set<String>, path: String) throws -> [String: XADAttributeValue] {
            guard case .dictionary(let values) = value, Set(values.keys).isSubset(of: keys) else {
                throw NativePDFError.invalidStyle("Unsupported keys or invalid object at \(path).")
            }
            return values
        }
        func string(_ value: XADAttributeValue, path: String) throws -> String {
            guard case .string(let text) = value else { throw NativePDFError.invalidStyle("\(path) must be a string.") }
            return text
        }
        let values = try object(value, keys: ["font", "size", "line", "color"], path: "style")
        if let value = values["font"] {
            let families = try object(value, keys: ["body", "heading", "mono"], path: "style.font")
            for (role, value) in families {
                let requested = try string(value, path: "style.font.\(role)")
                let supplied = role == "mono" ? fonts.monospaceFamily : fonts.bodyFamily
                guard requested == supplied else {
                    throw NativePDFError.invalidStyle("style.font.\(role) requests \(requested), but the supplied font set provides \(supplied). Supply matching font files; a separate heading family is not supported yet.")
                }
            }
        }
        if let value = values["size"] {
            let roles: [String: NativePDFTextRole] = ["body": .body, "h1": .title, "h2": .heading]
            let sizes = try object(value, keys: Set(roles.keys), path: "style.size")
            for (name, value) in sizes {
                let role = roles[name]!
                let size = try PageGeometry.points(string(value, path: "style.size.\(name)"))
                var text = result[role]
                text.leading *= size / text.size
                text.size = size
                result[role] = text
            }
        }
        if let value = values["line"] {
            let lines = try object(value, keys: ["leading", "align", "hyphenate"], path: "style.line")
            if let value = lines["align"] {
                guard let alignment = ParagraphAlignment(rawValue: try string(value, path: "style.line.align")) else {
                    throw NativePDFError.invalidStyle("Paragraph alignment supports left or justify.")
                }
                result.paragraphAlignment = alignment
            }
            if let value = lines["hyphenate"] {
                guard case .bool(let enabled) = value else { throw NativePDFError.invalidStyle("style.line.hyphenate must be boolean.") }
                result.hyphenate = enabled
            }
            if let value = lines["leading"] {
                guard case .number(let ratio) = value, ratio.isFinite, ratio >= 1.2 else {
                    throw NativePDFError.invalidStyle("style.line.leading must be a numeric multiplier of at least 1.2.")
                }
                for role in NativePDFTextRole.allCases { result[role].leading = result[role].size * ratio }
            }
        }
        if let value = values["color"] {
            let colors = try object(value, keys: ["text", "muted", "accent"], path: "style.color")
            for (name, value) in colors {
                let color = try NativePDFColor(hex: string(value, path: "style.color.\(name)"))
                switch name {
                case "text": result.textColor = color
                case "muted": result.mutedColor = color
                default: result.accentColor = color
                }
            }
        }
        try result.validate()
        return result
    }
}

public struct NativePDFFontSet: Sendable {
    public var regular: URL
    public var bold: URL
    public var italic: URL
    /// Supply the matching combined face when custom fonts use bold italic.
    public var boldItalic: URL?
    /// Supply matching light faces when custom fonts use light styling.
    public var light: URL?
    public var lightItalic: URL?
    /// Nil uses the bundled STIX Two Math face. Custom math faces must be TrueType.
    public var math: URL?
    public var monospace: URL
    public var bodyFamily: String
    public var monospaceFamily: String
    public init(regular: URL, bold: URL, italic: URL, monospace: URL, bodyFamily: String, monospaceFamily: String, math: URL? = nil, boldItalic: URL? = nil, light: URL? = nil, lightItalic: URL? = nil) {
        self.boldItalic = boldItalic; self.light = light; self.lightItalic = lightItalic
        self.regular = regular; self.bold = bold; self.italic = italic; self.monospace = monospace
        self.math = math
        self.bodyFamily = bodyFamily; self.monospaceFamily = monospaceFamily
    }
    static func bundledMath() throws -> URL {
        guard let url = Bundle.module.url(forResource: "STIXTwoMath-Regular", withExtension: "ttf", subdirectory: "Resources/MathFonts") else {
            throw NativePDFError.missingResource("STIXTwoMath-Regular")
        }
        return url
    }
    public static func bundled() throws -> Self {
        func file(_ name: String) throws -> URL {
            guard let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Resources/Fonts") else {
                throw NativePDFError.missingResource(name)
            }
            return url
        }
        return try .init(regular: file("NotoSerif-Regular"), bold: file("NotoSerif-Bold"),
            italic: file("NotoSerif-Italic"), monospace: file("NotoSansMono-Regular"),
            bodyFamily: "Noto Serif", monospaceFamily: "Noto Sans Mono", boldItalic:file("NotoSerif-BoldItalic"),light:file("NotoSerif-Light"),lightItalic:file("NotoSerif-LightItalic"))
    }
}

extension NativePDFStyle {
    subscript(_ kind: BlockKind) -> NativePDFTextStyle {
        switch kind {
        case .title: self[.title as NativePDFTextRole]
        case .heading: self[.heading as NativePDFTextRole]
        case .paragraph: self[.body]
        case .bibliography: self[.bibliography as NativePDFTextRole]
        case .equation: self[.equation as NativePDFTextRole]
        case .caption: self[.caption as NativePDFTextRole]
        case .listing: self[.listing as NativePDFTextRole]
        case .literal: self[.literal as NativePDFTextRole]
        case .image: self[.imageCaption]
        case .table: self[.tableCell]
        case .footnote: self[.footnote as NativePDFTextRole]
        case .endnote: self[.endnote as NativePDFTextRole]
        case .generatedEntry, .generatedPageNumber: self[.contentsEntry]
        default: .init(size: 0, leading: 0, spaceAfter: 0)
        }
    }
}
