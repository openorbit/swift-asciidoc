//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

import Foundation

public final class AdocFileStack: @unchecked Sendable, Equatable {
    public let frames: [String]

    public init(frames: [String]) {
        self.frames = frames
    }

    public static func == (lhs: AdocFileStack, rhs: AdocFileStack) -> Bool {
        lhs.frames == rhs.frames
    }
}

public struct AdocLocationBoundary: Sendable, Equatable {
    public var line: Int
    public var col: Int
    public var file: [String]? // optional file stack/source provenance
}

public struct AdocLocation: Sendable, Equatable {
    public var start: AdocLocationBoundary
    public var end: AdocLocationBoundary
}

public struct AdocPos: Sendable, Equatable {
    public let offset: String.Index   // Location in source
    public let line: Int     // 1-based
    public let column: Int   // 1-based
    public let fileStack: AdocFileStack?   // Include stack provenance (outermost → innermost)

    public init(
        offset: String.Index,
        line: Int,
        column: Int,
        fileStack: AdocFileStack? = nil
    ) {
        self.offset = offset
        self.line = line
        self.column = column
        self.fileStack = fileStack
    }
}

public struct AdocRange: Sendable, Equatable {
    public let start: AdocPos
    public let end: AdocPos

    public init(start: AdocPos, end: AdocPos) {
        self.start = start
        self.end = end
    }
}

/// Font and alignment changes on a semantic span. Toggle reverses surrounding
/// decoration independently for each font property.
public struct AdocInlineStyle: Sendable, Equatable, Codable {
    public enum Weight: String, Sendable, Codable { case normal, bold, light }
    public enum Slant: String, Sendable, Codable { case normal, italic, oblique }
    public enum VerticalAlignment: String, Sendable, Codable { case baseline, superscript, `subscript` }
    public enum Value: String, Sendable, Codable { case on, off, toggle
        public func resolve(_ inherited: Bool) -> Bool { self == .toggle ? !inherited : self == .on }
    }
    public var italic: Value?
    public var bold: Value?
    public var smallCaps: Value?
    public var underline: Value?
    public var weight: Weight?
    public var slant: Slant?
    public var verticalAlignment: VerticalAlignment?
    public init(italic: Value? = nil, bold: Value? = nil, smallCaps: Value? = nil, underline: Value? = nil, weight: Weight? = nil, slant: Slant? = nil, verticalAlignment: VerticalAlignment? = nil) {
        self.italic = italic; self.bold = bold; self.smallCaps = smallCaps
        self.underline = underline; self.weight = weight; self.slant = slant
        self.verticalAlignment = verticalAlignment
    }
    public struct State: Sendable, Equatable {
        public var slant: Slant = .normal
        public var italic: Bool {
            get { slant == .italic }
            set { slant = newValue ? .italic : .normal }
        }
        public var weight: Weight = .normal
        public var bold: Bool {
            get { weight == .bold }
            set { weight = newValue ? .bold : .normal }
        }
        public var smallCaps = false, underline = false
        public init() {}
    }
    /// Resolve font flags; AdocInlineAlignment handles vertical positioning.
    public func resolved(over inherited: State) -> State {
        var state = inherited
        if let slant { state.slant = slant }
        if let weight { state.weight = weight }
        if let italic { state.italic = italic.resolve(state.italic) }
        if let bold { state.bold = bold.resolve(state.bold) }
        if let smallCaps { state.smallCaps = smallCaps.resolve(state.smallCaps) }
        if let underline { state.underline = underline.resolve(state.underline) }
        return state
    }
}

public enum AdocInline: Sendable, Equatable {
    case text(String, span: AdocRange?)           // plain text leaf
    case styled([AdocInline], style: AdocInlineStyle, span: AdocRange?)
    case strong([AdocInline], span: AdocRange?)   // ** ** or __ __
    case emphasis([AdocInline], span: AdocRange?) // * * or _ _
    case mono([AdocInline], span: AdocRange?)     // `code` (constrained/unconstrained left for later)
    case mark([AdocInline], span: AdocRange?)     // mark
    case link(target: String, text: [AdocInline], span: AdocRange?)
    case xref(target: AdocXrefTarget, text: [AdocInline], span: AdocRange?)
    case passthrough(String, span: AdocRange?)    // raw passthrough
    case superscript([AdocInline], span: AdocRange?) // ^x^
    case `subscript`([AdocInline], span: AdocRange?)   // ~x~
    case math(kind: AdocMathKind, body: String, display: Bool, span: AdocRange?)
    case inlineMacro(name: String, target: String?, body: String, span: AdocRange?)
    case footnote(content: [AdocInline], ref: String?, id: Int?, span: AdocRange?)
    case indexTerm(terms: [String], visible: Bool, span: AdocRange?)
}

public extension Array where Element == AdocInline {
    func plainText() -> String {
        var out = String()
        out.reserveCapacity(self.count * 8)

        func walk(_ n: AdocInline) {
            switch n {
            case .text(let s, _):
                out.append(s)

            case .styled(let xs, _, _),
                 .strong(let xs, _),
                 .emphasis(let xs, _),
                 .mono(let xs, _),
                 .mark(let xs, _),
                 .superscript(let xs, _),
                 .`subscript`(let xs, _):
                xs.forEach(walk)

            case .link(_, let text, _),
                 .xref(_, let text, _):
                text.forEach(walk)

            case .passthrough(let s, _),
                 .math(_, let s, _, _):
                out.append(s)

            case .inlineMacro(_, let t, let b, _):
                // Approximation: if target exists, assume we want to render it?
                // Actually, for plain text, usually we just want the body or fallback.
                out.append(b)
                if let t = t { out.append(t) } // very naive plain text logic

            case .footnote(let content, _, _, _):
                content.forEach(walk)

            case .indexTerm(let terms, let visible, _):
                if visible, let first = terms.first {
                   out.append(first)
                }
            }
        }

        for n in self { walk(n) }
        return out
    }
}

public struct AdocBlockMeta: Sendable, Equatable {
    public var attributes: [String: String] = [:]
    public var options: Set<String> = []
    public var roles: [String] = []

    /// Block title from `.Title` line, if any.
    public var title: AdocText? = nil

    /// Block reference text from `[[id,reftext]]` or similar.
    public var reftext: AdocText? = nil

    /// Block ID from `[ #id ]` or `[[id]]`.
    public var id: String?

    /// Span of the *metadata lines* only (anchor, blockMeta, title).
    public var span: AdocRange?

    public init(attributes: [String: String] = [:],
        options: Set<String> = [],
        roles: [String] = [],
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        id: String? = nil,
        span: AdocRange? = nil) {
        self.attributes = attributes
        self.options = options
        self.roles = roles
        self.title = title
        self.reftext = reftext
        self.id = id
        self.span = span

    }
}

/// Holds both parsed inlines and a precomputed plain text view.
public struct AdocText: Sendable, Equatable {
    public var inlines: [AdocInline]
    public var plain: String
    public var span: AdocRange?

    public init(inlines: [AdocInline], span: AdocRange? = nil) {
        self.inlines = inlines
        self.plain = inlines.plainText()
        self.span = span
    }

    public init(plain: String, span: AdocRange? = nil) {
        self.inlines = parseInlines(plain, baseSpan: span)
        self.plain = plain
        self.span = span
    }
}

public indirect enum AdocBlock: Sendable, Equatable {
    case section(AdocSection)
    case paragraph(AdocParagraph)
    case listing(AdocListing)
    case list(AdocList)
    case dlist(AdocDList)
    case discreteHeading(AdocDiscreteHeading)
    case sidebar(AdocSidebar)
    case example(AdocExample)
    case quote(AdocQuote)
    case open(AdocOpen)
    case admonition(AdocAdmonition)
    case verse(AdocVerse)
    case literalBlock(AdocLiteralBlock)
    case table(AdocTable)
    case math(AdocMathBlock)
    case blockMacro(AdocBlockMacro)
}

public struct AdocSection: Sendable, Equatable {
    public var level: Int
    public var title: AdocText
    public var blocks: [AdocBlock]
    public var id: String?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        level: Int,
        title: AdocText,
        blocks: [AdocBlock] = [],
        id: String? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.level = level
        self.title = title
        self.blocks = blocks
        self.id = id
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocParagraph: Sendable, Equatable {
    public var text: AdocText // paragraph body
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        text: AdocText,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.text = text
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocListing: Sendable, Equatable {
    public var text: AdocText // verbatim; inlines usually unparsed by substitutions
    public var delimiter: String? // captured fence like "----"
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        text: AdocText,
        delimiter: String? = "----",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.text = text
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public enum AdocListKind: Sendable, Equatable {
    case unordered(marker: String)
    case ordered(marker: String)
    case callout
}

/// One full-width/indented bibliography block or a label/body row, in source order.
public struct AdocBibliographyPart: Sendable, Equatable {
    public enum Display: Sendable, Equatable {
        case flow, block, indent, row
    }
    public var label: [AdocInline]
    public var body: [AdocInline]
    public var display: Display
    public var fullWidth: Bool {
        get { display != .row }
        set {
            if !newValue { display = .row }
            else if display == .row { display = .block }
        }
    }
    public var indented: Bool {
        get { display == .indent }
        set {
            if newValue { display = .indent }
            else if display == .indent { display = .block }
        }
    }
    public init(label: [AdocInline] = [], body: [AdocInline], fullWidth: Bool = false, indented: Bool = false, display: Display? = nil) {
        self.label = label; self.body = body
        self.display = display ?? (indented ? .indent : fullWidth ? .block : .row)
    }
}

/// A processed bibliography separates its destination, visible label, and
/// citation text. Authored triple-bracket lists keep their original defaults.
public struct AdocBibliographyPresentation: Sendable, Equatable {
    public enum Alignment: String, Sendable, Equatable { case flush, margin }
    public var alignment: Alignment?
    public var label: [AdocInline]
    public var citation: [AdocInline]
    public var parts: [AdocBibliographyPart]
    public var hangingIndent: Bool
    public var lineSpacing: Double
    public var entrySpacing: Double
    public init(label: [AdocInline], citation: [AdocInline], hangingIndent: Bool = false,
                lineSpacing: Double = 1, entrySpacing: Double = 1, parts: [AdocBibliographyPart] = [], alignment: Alignment? = nil) {
        self.label = label; self.citation = citation; self.hangingIndent = hangingIndent
        self.lineSpacing = lineSpacing; self.entrySpacing = entrySpacing; self.parts = parts; self.alignment = alignment
    }
}

public struct AdocListItem: Sendable, Equatable {
    public var marker: String // "*", "-", "1.", etc.
    public var principal: AdocText // the item’s first line / principal text
    public var bibliography: AdocBibliographyPresentation? = nil
    public var blocks: [AdocBlock] = [] // follow-on blocks via continuations
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        marker: String,
        principal: AdocText,
        blocks: [AdocBlock] = [],
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.marker = marker
        self.principal = principal
        self.blocks = blocks
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocList: Sendable, Equatable {
    public var kind: AdocListKind
    public var items: [AdocListItem]
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        kind: AdocListKind,
        items: [AdocListItem],
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.kind = kind
        self.items = items
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocDListItem: Sendable, Equatable {
    /// Terms on the left: `term::` or `term1:: term2::`
    public var term: AdocText

    /// Optional principal description on the same line (after the last `::`)
    public var principal: AdocText?

    /// Nested blocks following the item (via continuations)
    public var blocks: [AdocBlock] = []

    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        term: AdocText,
        principal: AdocText? = nil,
        blocks: [AdocBlock] = [],
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.term = term
        self.principal = principal
        self.blocks = blocks
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocDList: Sendable, Equatable {
    public var marker: String              // "::", ";;", ":::", "::::".
    public var items: [AdocDListItem]
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        marker: String = "::",
        items: [AdocDListItem],
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.marker = marker
        self.items = items
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocDiscreteHeading: Sendable, Equatable {
    public var level: Int
    public var title: AdocText
    public var id: String?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        level: Int,
        title: AdocText,
        id: String? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.level = level
        self.title = title
        self.id = id
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocSidebar: Sendable, Equatable {
    public var blocks: [AdocBlock]
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        blocks: [AdocBlock],
        delimiter: String? = "****",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocExample: Sendable, Equatable {
    public var blocks: [AdocBlock]
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        blocks: [AdocBlock],
        delimiter: String? = "====",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocQuote: Sendable, Equatable {
    public var blocks: [AdocBlock]
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var attribution: AdocText?    // "-- Author")
    public var citetitle: AdocText?      // Optional work title line
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        blocks: [AdocBlock],
        delimiter: String? = "____",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        attribution: AdocText? = nil,
        citetitle: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.attribution = attribution
        self.citetitle = citetitle
        self.meta = meta
        self.span = span
    }
}

public struct AdocOpen: Sendable, Equatable {
    public var blocks: [AdocBlock]
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        blocks: [AdocBlock],
        delimiter: String? = "--",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocAdmonition: Sendable, Equatable {
    public var kind: String? // note, tip, warning, caution, important
    public var blocks: [AdocBlock]
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        kind: String? = nil,
        blocks: [AdocBlock],
        delimiter: String? = "====",
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.kind = kind
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocVerse: Sendable, Equatable {
    public var text: AdocText?           // verse can be text-only
    public var blocks: [AdocBlock] = []  // or nested blocks if delimited
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var attribution: AdocText?    // "-- Author")
    public var citetitle: AdocText?      // Optional work title line
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        text: AdocText? = nil,
        blocks: [AdocBlock] = [],
        delimiter: String? = nil,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        attribution: AdocText? = nil,
        citetitle: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.text = text
        self.blocks = blocks
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.attribution = attribution
        self.citetitle = citetitle
        self.meta = meta
        self.span = span
    }
}

public struct AdocLiteralBlock: Sendable, Equatable {
    public var text: AdocText
    public var delimiter: String?
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        text: AdocText,
        delimiter: String? = nil,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.text = text
        self.delimiter = delimiter
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public struct AdocAuthor: Sendable, Equatable {
    public var fullname: String?
    public var initials: String?
    public var firstname: String?
    public var middlename: String?
    public var lastname: String?
    public var address: String?

    public init(
        fullname: String? = nil,
        initials: String? = nil,
        firstname: String? = nil,
        middlename: String? = nil,
        lastname: String? = nil,
        address: String? = nil
    ) {
        self.fullname = fullname
        self.initials = initials
        self.firstname = firstname
        self.middlename = middlename
        self.lastname = lastname
        self.address = address
    }
}

public struct AdocRevision: Sendable, Equatable {
    public var number: String?
    public var date: String?
    public var remark: String?

    public init(
        number: String? = nil,
        date: String? = nil,
        remark: String? = nil
    ) {
        self.number = number
        self.date = date
        self.remark = remark
    }
}

public struct AdocHeader: Sendable, Equatable {
    public var title: AdocText?
    public var authors: [AdocAuthor]? // ISM-native author model
    public var revisions: [AdocRevision]? // XAD: multiple revision lines
    public var location: AdocLocation? // ISM-native location

    public init(
        title: AdocText? = nil,
        authors: [AdocAuthor]? = nil,
        revisions: [AdocRevision]? = nil,
        location: AdocLocation? = nil
    ) {
        self.title = title
        self.authors = authors
        self.revisions = revisions
        self.location = location
    }
}

public struct AdocWarning: Sendable, Equatable {
    public var message: String
    public var span: AdocRange?

    public init(message: String, span: AdocRange? = nil) {
        self.message = message
        self.span = span
    }
}

public struct AdocDocument: Sendable, Equatable {
    public var attributes: [String: String?] = [:]
    public var typedAttributes: [String: XADAttributeValue] = [:]
    public var header: AdocHeader? = nil
    public var blocks: [AdocBlock] = []
    public var warnings: [AdocWarning] = []
    public var span: AdocRange?
    public var xadOptions: XADOptions = .init()

    public init(
        attributes: [String: String?] = [:],
        typedAttributes: [String: XADAttributeValue] = [:],
        header: AdocHeader? = nil,
        blocks: [AdocBlock] = [],
        warnings: [AdocWarning] = [],
        span: AdocRange? = nil,
        xadOptions: XADOptions = .init()
    ) {
        self.attributes = attributes
        self.typedAttributes = typedAttributes
        self.header = header
        self.blocks = blocks
        self.warnings = warnings
        self.span = span
        self.xadOptions = xadOptions
    }

    public init(
        attributes: [String: String?] = [:],
        header: AdocHeader? = nil,
        blocks: [AdocBlock] = [],
        warnings: [AdocWarning] = [],
        span: AdocRange? = nil,
        xadOptions: XADOptions = .init()
    ) {
        self.init(
            attributes: attributes,
            typedAttributes: [:],
            header: header,
            blocks: blocks,
            warnings: warnings,
            span: span,
            xadOptions: xadOptions
        )
    }
}

public enum AdocMathKind: Sendable, Equatable {
    case latex
    case asciimath
}

public extension AdocMathKind {
    init?(macroName: String) {
        switch macroName.lowercased() {
        case "stem", "latexmath":
            self = .latex
        case "asciimath":
            self = .asciimath
        default:
            return nil
        }
    }
}

public struct AdocMathBlock: Sendable, Equatable {
    public var kind: AdocMathKind
    public var body: String
    public var display: Bool
    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        kind: AdocMathKind,
        body: String,
        display: Bool = true,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.kind = kind
        self.body = body
        self.display = display
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
    }
}

public protocol AdocRenderable {
    /// Append AsciiDoc to the provided buffer.
    func renderAsAsciiDoc(into out: inout String)
}

public extension AdocRenderable {
    /// Convenience: return a String directly (so callers can just do `x.renderAsAsciiDoc()`).
    func renderAsAsciiDoc() -> String {
        var s = String()
        renderAsAsciiDoc(into: &s)
        return s
    }
}

extension AdocDocument: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        var wroteHeader = false
        if let t = header?.title?.plain, !t.isEmpty {
            out += "= \(t)\n"
            wroteHeader = true
        }
        if let authors = header?.authors, !authors.isEmpty {
            let formatted = authors.compactMap { author -> String? in
                let name = author.fullname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let email = author.address?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !name.isEmpty else { return nil }
                return email.isEmpty ? name : "\(name) <\(email)>"
            }.joined(separator: "; ")
            if !formatted.isEmpty {
                out += "\(formatted)\n"
                wroteHeader = true
            }
        }
        if let revisions = header?.revisions, !revisions.isEmpty {
            for rev in revisions {
                var line = ""
                if let num = rev.number?.trimmingCharacters(in: .whitespacesAndNewlines), !num.isEmpty {
                    line += num.hasPrefix("v") ? num : "v\(num)"
                }
                if let date = rev.date?.trimmingCharacters(in: .whitespacesAndNewlines), !date.isEmpty {
                    line += line.isEmpty ? date : ", \(date)"
                }
                if let remark = rev.remark?.trimmingCharacters(in: .whitespacesAndNewlines), !remark.isEmpty {
                    line += line.isEmpty ? ": \(remark)" : ": \(remark)"
                }
                if !line.isEmpty {
                    out += "\(line)\n"
                    wroteHeader = true
                }
            }
        }
        let headerDerivedAttributes: Set<String> = [
            "doctitle", "author", "authors", "firstname", "middlename",
            "lastname", "authorinitials", "email", "revnumber", "revdate", "revremark"
        ]
        let sortedAttributes = attributes.keys.sorted()
        for key in sortedAttributes {
            let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedKey.isEmpty, !headerDerivedAttributes.contains(trimmedKey.lowercased()) else { continue }
            if let value = attributes[key] ?? nil, !value.isEmpty {
                out += ":\(trimmedKey): \(value)\n"
            } else {
                out += ":\(trimmedKey):\n"
            }
            wroteHeader = true
        }
        if wroteHeader {
            out += "\n"
        }
        for b in blocks { b.renderAsAsciiDoc(into: &out) }
    }
}

extension AdocBlock: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        switch self {
        case .section(let s): s.renderAsAsciiDoc(into: &out)
        case .paragraph(let p): p.renderAsAsciiDoc(into: &out)
        case .listing(let l): l.renderAsAsciiDoc(into: &out)
        case .list(let l): l.renderAsAsciiDoc(into: &out)
        case .dlist(let d): d.renderAsAsciiDoc(into: &out)
        case .discreteHeading(let h): h.renderAsAsciiDoc(into: &out)

        case .sidebar(let s): s.renderAsAsciiDoc(into: &out)
        case .example(let e): e.renderAsAsciiDoc(into: &out)
        case .quote(let q): q.renderAsAsciiDoc(into: &out)
        case .open(let o): o.renderAsAsciiDoc(into: &out)
        case .admonition(let a): a.renderAsAsciiDoc(into: &out)
        case .verse(let v): v.renderAsAsciiDoc(into: &out)
        case .literalBlock(let l): l.renderAsAsciiDoc(into: &out)
        case .table(let t): t.renderAsAsciiDoc(into: &out)
        case .math(let m):
            let macro = (m.kind == .asciimath) ? "asciimath" : "stem"
            if m.display {
                out += "\(macro)::[\(m.body)]\n\n"
            } else {
                out += "\(macro):[\(m.body)]\n\n"
            }
        case .blockMacro(let m): m.renderAsAsciiDoc(into: &out)
        }
    }
}

extension AdocSection: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += String(repeating: "=", count: max(1, level)) + " " + title.plain + "\n\n"
        for b in blocks { b.renderAsAsciiDoc(into: &out) }
    }
}

extension AdocParagraph: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        out += text.plain + "\n\n"
    }
}

extension AdocListing: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        let fence = delimiter ?? "----"
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        out += fence + "\n" + text.plain + "\n" + fence + "\n\n"
    }
}

extension AdocList: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        for item in items { item.renderAsAsciiDoc(into: &out, kind: kind) }
        out += "\n"
    }
}

extension AdocDList: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        let markerText = marker.isEmpty ? "::" : marker
        for item in items { item.renderAsAsciiDoc(into: &out, marker: markerText) }
        out += "\n"
    }
}


extension AdocListItem {
    public func renderAsAsciiDoc(into out: inout String, kind: AdocListKind) {
        let markerText: String
        switch kind {
        case .unordered(let m), .ordered(let m): markerText = m
        case .callout:
            markerText = marker.isEmpty ? "<1>" : marker
        }
        out += markerText + " " + principal.plain + "\n"
        for b in blocks { b.renderAsAsciiDoc(into: &out) }
    }
}
extension AdocDListItem {
    public func renderAsAsciiDoc(into out: inout String, marker: String) {
        out += term.plain
        out += marker
        if let principalText = principal?.plain, !principalText.isEmpty {
            out += " "
            out += principalText
        }
        out += "\n"
        for b in blocks { b.renderAsAsciiDoc(into: &out) }
    }
}

extension AdocDiscreteHeading: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += ".== \(title.plain)\n\n"
    }
}

extension AdocExample: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += "<<example>>\n\n"
    }
}

extension AdocSidebar: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += "<<sidebar>>\n\n"
    }
}
extension AdocQuote: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += "<<quote>>\n\n"
    }
}

extension AdocOpen: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        out += "<<open>>\n\n"
    }
}

extension AdocAdmonition: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        out += "[\(kind ?? "NOTE")]\n====\n"
        for block in blocks { block.renderAsAsciiDoc(into: &out) }
        out += "====\n\n"
    }
}


extension AdocVerse: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        out += "[verse]\n____\n"
        if let text = text?.plain {
            out += text + "\n"
        }
        out += "____\n\n"
    }
}

extension AdocLiteralBlock: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let t = title?.plain, !t.isEmpty { out += ".\(t)\n" }
        out += "....\n" + text.plain + "\n....\n\n"
    }
}
extension AdocTable: AdocRenderable {
    public func renderAsAsciiDoc(into out: inout String) {
        if let title = title?.plain, !title.isEmpty {
            out += ".\(title)\n"
        }
        if let alignments = columnAlignments, !alignments.isEmpty,
           alignments.contains(where: { $0 != .left }) {
            let spec = alignments.map { align -> String in
                switch align {
                case .left: "<"
                case .center: "^"
                case .right: ">"
                }
            }.joined(separator: ",")
            out += "[cols=\"\(spec)\"]\n"
        }
        let delim = String(styleChar) + "===\n"
        out += delim
        for (idx, row) in rawRows.enumerated() {
             out += row + "\n"
             if headerRowCount > 0, idx + 1 == headerRowCount {
                 out += "\n"
             }
        }
        out += delim + "\n"
    }
}


public enum AdocTableFormat: Sendable, Equatable {
    case psv
    case csv
    case tsv
    case dsv
}

public enum AdocTableColumnAlignment: String, Sendable, Equatable {
    case left
    case center
    case right
}

public enum AdocTableCellStyle: Sendable, Equatable {
    case data
    case header
    case literal
    case monospace
    case emphasis
    case strong
    case asciidoc
    case passthrough
    case unknown(Character)
}

public enum AdocTableVerticalAlignment: String, Sendable, Equatable {
    case top
    case middle
    case bottom
}

public struct AdocTableCell: Sendable, Equatable {
    public var text: String
    /// Optional semantic content produced by shared processing, such as CSL.
    public var inlines: [AdocInline]? = nil
    public var columnSpan: Int
    public var rowSpan: Int
    public var horizontalAlignment: AdocTableColumnAlignment?
    public var verticalAlignment: AdocTableVerticalAlignment?
    public var style: AdocTableCellStyle
    public var rawSpecifier: String?

    public init(
        text: String,
        columnSpan: Int = 1,
        rowSpan: Int = 1,
        horizontalAlignment: AdocTableColumnAlignment? = nil,
        verticalAlignment: AdocTableVerticalAlignment? = nil,
        style: AdocTableCellStyle = .data,
        rawSpecifier: String? = nil
    ) {
        self.text = text
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.style = style
        self.rawSpecifier = rawSpecifier
    }
}

public struct AdocTableRow: Sendable, Equatable {
    public var cells: [AdocTableCell]
    public var isHeader: Bool

    public init(cells: [AdocTableCell], isHeader: Bool = false) {
        self.cells = cells
        self.isHeader = isHeader
    }
}

public struct AdocTable: Sendable, Equatable {
    public var format: AdocTableFormat
    public var separator: Character       // actual delimiter character
    public var styleChar: Character       // char used in the fence (| , : ;)
    public var rows: [AdocTableRow]

    public var headerRowCount: Int = 0 {
        didSet { synchronizeHeaderRows() }
    }
    public var columnAlignments: [AdocTableColumnAlignment]? = nil

    public var id: String?
    public var title: AdocText?
    public var reftext: AdocText?
    public var meta: AdocBlockMeta = .init()
    public var span: AdocRange?

    public init(
        format: AdocTableFormat = .psv,
        separator: Character = "|",
        styleChar: Character = "|",
        rows: [AdocTableRow],
        headerRowCount: Int = 0,
        columnAlignments: [AdocTableColumnAlignment]? = nil,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.format = format
        self.separator = separator
        self.styleChar = styleChar
        self.rows = rows
        self.headerRowCount = headerRowCount
        self.columnAlignments = columnAlignments
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
        synchronizeHeaderRows()
    }

    /// Compatibility/import initializer for raw AsciiDoc table body lines.
    /// The raw representation is immediately parsed into structured rows.
    public init(
        format: AdocTableFormat = .psv,
        separator: Character = "|",
        styleChar: Character = "|",
        rows rawRows: [String],
        headerRowCount: Int = 0,
        columnAlignments: [AdocTableColumnAlignment]? = nil,
        id: String? = nil,
        title: AdocText? = nil,
        reftext: AdocText? = nil,
        meta: AdocBlockMeta = .init(),
        span: AdocRange? = nil
    ) {
        self.format = format
        self.separator = separator
        self.styleChar = styleChar
        self.rows = []
        self.headerRowCount = headerRowCount
        self.columnAlignments = columnAlignments
        self.id = id
        self.title = title
        self.reftext = reftext
        self.meta = meta
        self.span = span
        self.rows = parseRawRows(rawRows)
        synchronizeHeaderRows()
    }

    private mutating func synchronizeHeaderRows() {
        for index in rows.indices {
            rows[index].isHeader = index < headerRowCount
        }
    }
}



public extension AdocTable {
    /// Parsed cells per row, format-aware.
    /// For now:
    ///  - PSV: backslash escapes the separator (and backslash itself).
    ///         If the line starts with the separator (e.g. `|`), a leading
    ///         empty cell is dropped so `| A | B` → ["A", "B"].
    ///  - CSV / TSV / DSV: naive split on separator (no quoting yet).
    var cells: [[String]] {
        rows.map { $0.cells.map(\.text) }
    }

    /// Compatibility projection of structured cell rows.
    var parsedRows: [[AdocTableCell]] {
        rows.map(\.cells)
    }

    /// Canonical AsciiDoc body lines generated from the structured rows.
    var rawRows: [String] {
        rows.map { row in
            switch format {
            case .psv:
                return serializePSVRow(row.cells, separator: separator)
            case .csv, .tsv, .dsv:
                return row.cells.map(\.text).joined(separator: String(separator))
            }
        }
    }

    private func parseRawRows(_ rawRows: [String]) -> [AdocTableRow] {
        switch format {
        case .psv:
            return parsePSVRawRows(rawRows)
        case .csv, .tsv, .dsv:
            return groupedRowStrings(rawRows).enumerated().map { index, rowString in
                let cells = parseDelimitedRow(rowString, separator: separator)
                return AdocTableRow(cells: cells, isHeader: index < headerRowCount)
            }
        }
    }

    private func parsePSVRawRows(_ rawRows: [String]) -> [AdocTableRow] {
        var declaredColumnCount = columnAlignments?.count ?? 0
        var rows: [AdocTableRow] = []
        var pendingCells: [AdocTableCell] = []
        var pendingSpan = 0
        // Tracks remaining rows occupied by active rowspans per column slot.
        var activeRowSpans: [Int] = []

        func occupiedSpanInCurrentRow() -> Int {
            activeRowSpans.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }
        }

        func advanceRowSpans(for rowCells: [AdocTableCell]) {
            var next: [Int] = activeRowSpans.map { max(0, $0 - 1) }
            var col = 0
            for cell in rowCells {
                while col < next.count && next[col] > 0 {
                    col += 1
                }
                let span = max(1, cell.columnSpan)
                let remaining = max(0, cell.rowSpan - 1)
                for offset in 0..<span {
                    let slot = col + offset
                    if slot >= next.count {
                        next.append(remaining)
                    } else {
                        next[slot] = max(next[slot], remaining)
                    }
                }
                col += span
            }
            activeRowSpans = next
        }

        func flushPendingRow() {
            guard !pendingCells.isEmpty else { return }
            let rowIndex = rows.count
            rows.append(AdocTableRow(cells: pendingCells, isHeader: rowIndex < headerRowCount))
            advanceRowSpans(for: pendingCells)
            pendingCells.removeAll(keepingCapacity: true)
            pendingSpan = 0
        }

        for line in rawRows {
            if line.isEmpty {
                flushPendingRow()
                continue
            }

            let lineCells = parsePSVRow(line, separator: separator)
            if lineCells.isEmpty {
                // Continuation text belonging to the previous cell (no separator on this line).
                if !pendingCells.isEmpty {
                    let lastIndex = pendingCells.count - 1
                    let existing = pendingCells[lastIndex].text
                    let trimmedLine = line.trimmingCharacters(in: .whitespaces)
                    pendingCells[lastIndex].text = existing.isEmpty ? trimmedLine : "\(existing)\n\(trimmedLine)"
                } else if !rows.isEmpty, !rows[rows.count - 1].cells.isEmpty {
                    let rowIdx = rows.count - 1
                    let cellIdx = rows[rowIdx].cells.count - 1
                    let existing = rows[rowIdx].cells[cellIdx].text
                    let trimmedLine = line.trimmingCharacters(in: .whitespaces)
                    rows[rowIdx].cells[cellIdx].text = existing.isEmpty ? trimmedLine : "\(existing)\n\(trimmedLine)"
                }
                continue
            }

            let lineSpan = lineCells.reduce(0) { $0 + max(1, $1.columnSpan) }
            if declaredColumnCount == 0 && rows.isEmpty && pendingCells.isEmpty {
                declaredColumnCount = lineSpan
            }

            let targetColumns = declaredColumnCount
            let availableInRow = max(1, targetColumns - occupiedSpanInCurrentRow())

            // If this line already contains a full row of cells, flush any incomplete prior row first
            // and emit this line as its own row.
            if targetColumns > 0 && lineSpan >= availableInRow {
                flushPendingRow()
                let rowIndex = rows.count
                rows.append(AdocTableRow(cells: lineCells, isHeader: rowIndex < headerRowCount))
                advanceRowSpans(for: lineCells)
                continue
            }

            for cell in lineCells {
                pendingCells.append(cell)
                pendingSpan += max(1, cell.columnSpan)
                let currentAvailable = max(1, targetColumns - occupiedSpanInCurrentRow())
                if targetColumns > 0 && pendingSpan >= currentAvailable {
                    flushPendingRow()
                }
            }
        }

        flushPendingRow()
        return rows
    }

    private func groupedRowStrings(_ rawRows: [String]) -> [String] {
        var grouped: [String] = []
        var buffer: [String] = []
        var rowCanSpanMultipleLines = false

        func flush() {
            guard !buffer.isEmpty else { return }
            grouped.append(buffer.joined(separator: "\n"))
            buffer.removeAll(keepingCapacity: true)
            rowCanSpanMultipleLines = false
        }

        for line in rawRows {
            if line.isEmpty {
                flush()
                rowCanSpanMultipleLines = true
                continue
            }
            buffer.append(line)
            if !rowCanSpanMultipleLines {
                flush()
            }
        }

        flush()
        return grouped
    }

    private func serializePSVRow(_ cells: [AdocTableCell], separator: Character) -> String {
        cells.reduce(into: String()) { output, cell in
            if let specifier = cell.rawSpecifier, !specifier.isEmpty {
                output += specifier
            }
            output.append(separator)
            output.append(" ")
            for character in cell.text {
                if character == separator || character == "\\" {
                    output.append("\\")
                }
                output.append(character)
            }
            output.append(" ")
        }
    }

    /// PSV splitting with `\` escaping the separator and `\` itself.
    private func parsePSVRow(_ line: String, separator sep: Character) -> [AdocTableCell] {
        var result: [AdocTableCell] = []
        var specBuffer = ""
        var contentBuffer = ""
        var collectingContent = false
        var escaped = false
        var currentSpec: String?

        func flushCell() {
            guard collectingContent else { return }
            let text = contentBuffer.trimmedCell()
            let specInfo = parsePSVSpecifier(currentSpec)
            let cell = AdocTableCell(
                text: text,
                columnSpan: specInfo.columnSpan,
                rowSpan: specInfo.rowSpan,
                horizontalAlignment: specInfo.alignment,
                verticalAlignment: specInfo.verticalAlignment,
                style: specInfo.style,
                rawSpecifier: specInfo.raw
            )
            result.append(cell)
            contentBuffer.removeAll(keepingCapacity: false)
            collectingContent = false
            currentSpec = nil
        }

        for ch in line {
            if escaped {
                // PSV only escapes its separator and the backslash itself.
                // Preserve TeX commands and other inline escapes for consumers.
                let prefix = ch == sep || ch == "\\" ? "" : "\\"
                if collectingContent {
                    contentBuffer += prefix; contentBuffer.append(ch)
                } else {
                    specBuffer += prefix; specBuffer.append(ch)
                }
                escaped = false
                continue
            }
            if ch == "\\" {
                escaped = true
                continue
            }

            if ch == sep {
                if collectingContent {
                    flushCell()
                }
                currentSpec = specBuffer.trimmedCell().isEmpty ? nil : specBuffer.trimmedCell()
                specBuffer.removeAll(keepingCapacity: false)
                collectingContent = true
                continue
            }

            if collectingContent {
                contentBuffer.append(ch)
            } else {
                specBuffer.append(ch)
            }
        }

        if escaped {
            if collectingContent { contentBuffer.append("\\") }
            else { specBuffer.append("\\") }
        }

        if collectingContent {
            flushCell()
        } else if result.isEmpty && !specBuffer.trimmingCharacters(in: .whitespaces).isEmpty {
            // Degenerate row missing separator — treat entire line as a single cell.
            result.append(AdocTableCell(
                text: specBuffer.trimmedCell(),
                columnSpan: 1,
                rowSpan: 1,
                horizontalAlignment: nil,
                verticalAlignment: nil,
                style: .data,
                rawSpecifier: nil
            ))
        }

        return result
    }

    /// Simple split on a separator, no escaping/quoting.
    private func parseDelimitedRow(_ line: String, separator sep: Character) -> [AdocTableCell] {
        let pieces = line.split(separator: sep, omittingEmptySubsequences: false)
        return pieces.map { piece in
            AdocTableCell(
                text: String(piece).trimmedCell(),
                columnSpan: 1,
                rowSpan: 1,
                horizontalAlignment: nil,
                verticalAlignment: nil,
                style: .data,
                rawSpecifier: nil
            )
        }
    }

    private struct ParsedPSVSpecifier {
        var columnSpan: Int = 1
        var rowSpan: Int = 1
        var alignment: AdocTableColumnAlignment?
        var verticalAlignment: AdocTableVerticalAlignment?
        var style: AdocTableCellStyle = .data
        var raw: String?
    }

    private func parsePSVSpecifier(_ rawSpec: String?) -> ParsedPSVSpecifier {
        guard let spec = rawSpec?.trimmingCharacters(in: .whitespaces), !spec.isEmpty else {
            return ParsedPSVSpecifier()
        }

        var parsed = ParsedPSVSpecifier()
        parsed.raw = spec

        var idx = spec.startIndex
        while idx < spec.endIndex {
            let ch = spec[idx]
            switch ch {
            case ".":
                let afterDot = spec.index(after: idx)
                // Check if followed by digits (Row Span)
                let (number, advanced) = consumeDigits(in: spec, from: afterDot)
                if let number, advanced < spec.endIndex, spec[advanced] == "+" {
                    parsed.rowSpan = max(1, number)
                    idx = spec.index(after: advanced)
                } else {
                    // Check for vertical alignment indicators
                    if afterDot < spec.endIndex {
                        let nextChar = spec[afterDot]
                        switch nextChar {
                        case "<":
                            parsed.verticalAlignment = .top
                            idx = spec.index(after: afterDot)
                        case ">":
                            parsed.verticalAlignment = .bottom
                            idx = spec.index(after: afterDot)
                        case "^":
                            parsed.verticalAlignment = .middle
                            idx = spec.index(after: afterDot)
                        default:
                            idx = afterDot // Just a dot, maybe part of something else or invalid
                        }
                    } else {
                        idx = afterDot
                    }
                }
            case "0"..."9":
                let (number, advanced) = consumeDigits(in: spec, from: idx)
                if let number, advanced < spec.endIndex, spec[advanced] == "+" {
                    parsed.columnSpan = max(1, number)
                    idx = spec.index(after: advanced)
                } else if let number, advanced < spec.endIndex, spec[advanced] == "*" {
                     // 2* is sometimes used for span in older docs, or repetition.
                     // Here mapping to span for simplicity if + is standard.
                     // But strictly 2*|A generates |A|A. Repetition is harder to handle in *Parser* returning 1 cell.
                     // We will treat 2* as 2+ for span support if user intends span.
                     parsed.columnSpan = max(1, number)
                     idx = spec.index(after: advanced)
                } else {
                    idx = advanced
                }
            case "<":
                parsed.alignment = .left
            case ">":
                parsed.alignment = .right
                idx = spec.index(after: idx)
            case "^":
                parsed.alignment = .center
                idx = spec.index(after: idx)
            default:
                if ch.isLetter {
                    parsed.style = styleFromIndicator(ch)
                }
                idx = spec.index(after: idx)
            }
        }

        return parsed
    }

    private func consumeDigits(in text: String, from start: String.Index) -> (Int?, String.Index) {
        var idx = start
        while idx < text.endIndex, text[idx].isNumber {
            idx = text.index(after: idx)
        }
        let digits = text[start..<idx]
        let value = Int(digits)
        return (value, idx)
    }

    private func styleFromIndicator(_ indicator: Character) -> AdocTableCellStyle {
        let lower = Character(String(indicator).lowercased())
        switch lower {
        case "h": return .header
        case "a": return .asciidoc
        case "l": return .literal
        case "m": return .monospace
        case "e": return .emphasis
        case "s": return .strong
        case "p": return .passthrough
        case "d": return .data
        default:  return .unknown(indicator)
        }
    }
}

private extension String {
    func trimmedCell() -> String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}


extension AdocBlock {
    /// Unified access to the block’s span (getter + setter).
    public var span: AdocRange? {
        get {
            switch self {
            case .section(let x):          return x.span
            case .paragraph(let x):        return x.span
            case .listing(let x):          return x.span
            case .list(let x):             return x.span
            case .dlist(let x):            return x.span
            case .discreteHeading(let x):  return x.span
            case .sidebar(let x):          return x.span
            case .example(let x):          return x.span
            case .quote(let x):            return x.span
            case .open(let x):             return x.span
            case .admonition(let x):       return x.span
        case .verse(let x):            return x.span
        case .literalBlock(let x):     return x.span
        case .table(let x):            return x.span
        case .math(let x):             return x.span
        case .blockMacro(let x):       return x.span
        }
    }
    set {
        switch self {
            case .section(var x):
                x.span = newValue
                self = .section(x)
            case .paragraph(var x):
                x.span = newValue
                self = .paragraph(x)
            case .listing(var x):
                x.span = newValue
                self = .listing(x)
            case .list(var x):
                x.span = newValue
                self = .list(x)
            case .dlist(var x):
                x.span = newValue
                self = .dlist(x)
            case .discreteHeading(var x):
                x.span = newValue
                self = .discreteHeading(x)
            case .sidebar(var x):
                x.span = newValue
                self = .sidebar(x)
            case .example(var x):
                x.span = newValue
                self = .example(x)
            case .quote(var x):
                x.span = newValue
                self = .quote(x)
            case .open(var x):
                x.span = newValue
                self = .open(x)
            case .admonition(var x):
                x.span = newValue
                self = .admonition(x)
        case .verse(var x):
            x.span = newValue
            self = .verse(x)
        case .literalBlock(var x):
            x.span = newValue
            self = .literalBlock(x)
        case .table(var x):
            x.span = newValue
            self = .table(x)
        case .math(var x):
            x.span = newValue
            self = .math(x)
        case .blockMacro(var x):
            x.span = newValue
            self = .blockMacro(x)
        }
    }
    }
}
