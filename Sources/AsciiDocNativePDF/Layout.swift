// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct StyledRun: Equatable, Codable, Sendable {
    /// A deterministic 12-degree synthetic slant; glyph advances stay unchanged.
    static let obliqueShear = 0.2125565616700221
    enum Script: String, Codable, Sendable { case superscript, `subscript` }
    var text: String
    var style: FontStyle
    var link: LinkTarget? = nil
    var footnote: FootnoteReference? = nil
    var equation: Equation? = nil
    var script: Script? = nil
    var smallCaps: Bool? = nil
    var oblique: Bool? = nil
    var underline: Bool? = nil
    /// Logical text is attached once to the first painted fragment of a word.
    /// Later fragments and the inserted hyphen carry an empty replacement.
    var sourceText: String? = nil
    var logicalText: String { sourceText ?? text }
    var stretchableSpaces: Int { style == .code || footnote != nil || equation != nil ? 0 : text.filter { $0 == " " }.count }
    func extraWidth(_ spacing: Double) -> Double { Double(stretchableSpaces) * spacing }
    func fontSize(_ size: Double) -> Double { size * (footnote == nil ? 1 : 0.7) * (script == nil ? 1 : 0.7) }
    /// Synthesized small capitals keep logical source text while measurement
    /// and painting share the same uppercase glyphs and relative sizes.
    func textSegments(_ size: Double) -> [(text:String,size:Double)] {
        guard smallCaps == true else { return [(text,fontSize(size))] }
        var result: [(text:String,size:Double)] = []
        for c in text {
            let raw = String(c), upper = raw.uppercased()
            let lower = raw == raw.lowercased() && raw != upper
            let actualSize = fontSize(size) * (lower ? 0.8 : 1)
            if let last = result.indices.last, result[last].size == actualSize { result[last].text += lower ? upper : raw }
            else { result.append((lower ? upper : raw,actualSize)) }
        }
        return result
    }
    func baseline(_ baseline: Double, size: Double) -> Double {
        baseline - (footnote == nil ? 0 : size * 0.3) + (script == .superscript ? -size * 0.3 : script == .subscript ? size * 0.2 : 0)
    }
}

enum BlockKind: String, Codable, Equatable {
    case title, heading, paragraph, bibliography, equation, caption, listing, literal, image, table, generatedList, generatedEntry, generatedPageNumber, footnote, endnote, pageBreak, columnBreak
    var isBreak: Bool { self == .pageBreak || self == .columnBreak }
    var isVerbatim: Bool { self == .listing || self == .literal }
    var isHeading: Bool { self == .title || self == .heading || self == .caption }

}

struct FlowBlock {
    let id: Int
    let kind: BlockKind
    var runs: [StyledRun]
    var listPath: [ListLevel] = []
    var listItemID: Int? = nil
    var marker: String? = nil
    var keepWithNext: Bool = false
    var spacingAfter: Double? = nil
    var equationAlignment: NativePDFCaptionPolicy.Alignment? = nil
    var language: String? = nil
    var caption: ObjectCaption? = nil
    var trailingCaptionID: Int? = nil
    var keepsFollowing: Bool { (kind.isHeading && caption?.policy.position != .bottom) || keepWithNext }
    var image: ImageRequest? = nil
    var table: TableRequest? = nil
    var references: [BlockReference] = []
    var startsNewPage: Bool = false
    var bookmarkLevel: Int? = nil
    var objects: [RegisteredObject] = []
    var registryWarnings: [String] = []
    var generatedList: GeneratedListRequest? = nil
    var generatedEntry: GeneratedEntry? = nil
    var footnotes: [FootnoteDefinition] = []
    var endnote: EndnoteEntry? = nil
    var bibliography: BibliographyItem? = nil
}

struct ListLevel {
    let id: Int
    let markers: [String]
}

struct PositionedMarker: Codable {
    let text: String
    var x: Double
    let width: Double
    var runs: [StyledRun]? = nil
}

struct PositionedLine: Codable {
    let blockID: Int
    let kind: BlockKind
    var page: Int
    let column: Int
    var x: Double
    let baseline: Double
    let size: Double
    let leading: Double
    let width: Double
    let indent: Double
    let availableWidth: Double
    let rightInset: Double
    let sourceLine: Int?
    let sourceFragment: Int?
    let listID: Int?
    let listItemID: Int?
    let listDepth: Int
    var marker: PositionedMarker?
    let runs: [StyledRun]
    var naturalWidth: Double? = nil
    var wordSpacing: Double = 0
    var justificationLimited: Bool = false
    var hyphenated: Bool = false
    var logicalText: String { runs.map(\.logicalText).joined() }
    var spansColumns: Bool = false
    var baselineOffset: Double? = nil
    var top: Double { baseline - (baselineOffset ?? size) }
    var text: String { runs.map(\.text).joined() }
}

struct PageLayout: Codable {
    let width: Double
    let height: Double
    let left: Double
    let right: Double
    let top: Double
    let bottom: Double
    let columns: Int
    let columnGap: Double
    var bibliographyEntries: [PositionedBibliographyEntry] = []
    var equations: [PositionedEquation] = []
    var captions: [PositionedCaption] = []
    var paragraphSources: [ParagraphSource] = []
    var blankPages: [Int] = []
    var pageSequences: [PositionedPageSequence] = []
    var pageFrames: [PageFrame] = []
    var pageLabels: [String] = []
    var runningText: [PositionedRunningText] = []
    var lines: [PositionedLine]
    var verbatimFragments: [VerbatimFragment] = []
    var verbatimSources: [VerbatimSource] = []
    var images: [PositionedImage] = []
    var imageAssets: [ImageAssetRecord] = []
    var tableRows: [PositionedTableRow] = []
    var tableSources: [TableSource] = []
    var destinations: [PositionedDestination] = []
    var bookmarks: [PositionedBookmark] = []
    var links: [PositionedLink] = []
    var registeredObjects: [PositionedRegisteredObject] = []
    var generatedEntries: [PositionedGeneratedEntry] = []
    var generation: GenerationReport? = nil
    var footnotes: [PositionedFootnote] = []
    var footnoteSources: [FootnoteSource] = []
    var footnoteMaximumFraction: Double = 0.4
    var noteDestinations: [PositionedDestination] = []
    var notePlacement: NativePDFNotePlacement = .footnotes
    var noteSink: NativePDFNoteSink? = nil
    var pageFootnoteAreas: [PageFootnoteArea] = []
    var pageNotePasses: Int = 0
    var pageNoteBudgetRequests: [Int: Double] = [:]
    var endnotes: [PositionedEndnote] = []
    var endnoteSources: [EndnoteSource] = []
    var pageCount: Int { max(lines.map(\.page).max() ?? -1, images.map(\.page).max() ?? -1) + 1 }
    var contentWidth: Double { width - left - right }
    var columnWidth: Double { (contentWidth - Double(columns - 1) * columnGap) / Double(columns) }
    func pageLeft(_ page: Int) -> Double { pageFrames.first { $0.page == page }?.left ?? left }
    func pageRight(_ page: Int) -> Double { pageFrames.first { $0.page == page }?.right ?? right }
    func columnX(_ column: Int, page: Int = 0) -> Double { pageLeft(page) + Double(column) * (columnWidth + columnGap) }
}

enum SemanticFlow {
    static func blocks(from document: AdocDocument, style: NativePDFStyle = .init(), counters: CounterConfiguration? = nil) throws -> [FlowBlock] {
        let counters = try counters ?? CounterConfiguration.resolve(document)
        var result: [FlowBlock] = []
        let captionPolicies = try CaptionPolicies.resolve(document, base: style.captions)
        func policy(_ kind: String, _ attributes: [String: String]) throws -> NativePDFCaptionPolicy {
            try CaptionPolicies.overridden(captionPolicies[kind] ?? CaptionPolicies.defaults(kind), attributes: attributes)
        }
        var nextListID = 0
        let footnotes = FootnoteCollector()
        func append(_ kind: BlockKind, _ inlines: [AdocInline], path: [ListLevel] = [], itemID: Int? = nil) throws {
            if kind == .paragraph, inlines.contains(where: { if case .math(_, _, true, _) = $0 { return true }; return false }) {
                var pending: [AdocInline] = []
                func flush() throws {
                    if !pending.isEmpty {
                        let values = try runs(pending, style: .regular, footnotes: footnotes)
                        if values.contains(where: { $0.footnote != nil || !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                            result.append(.init(id: result.count, kind: .paragraph, runs: values,
                                listPath: path, listItemID: itemID, spacingAfter: path.isEmpty ? nil : style.listItemSpacing))
                        }
                    }
                    pending = []
                }
                for node in inlines {
                    if case .math(let syntax, let source, true, _) = node {
                        try flush()
                        let equation = try Equation(kind: syntax, source: source, display: true)
                        result.append(.init(id: result.count, kind: .equation,
                            runs: [.init(text: source, style: .math, equation: equation)], listPath: path, listItemID: itemID))
                    } else { pending.append(node) }
                }
                try flush(); return
            }
            result.append(FlowBlock(id: result.count, kind: kind,
                runs: try runs(inlines, style: kind == .paragraph ? .regular : kind == .caption ? .italic : .bold, footnotes: footnotes),
                listPath: path, listItemID: itemID, spacingAfter: path.isEmpty ? nil : style.listItemSpacing))
        }
        func register(_ block: AdocBlock, first: Int, depth: Int) throws {
            let kind: String
            let title: String
            let meta: AdocBlockMeta
            let canShowLabel: Bool
            switch block {
            case .section(let x): kind = "heading"; title = x.title.inlines.nativeLabelText; meta = x.meta; canShowLabel = true
            case .blockMacro(let x) where x.name == "image": kind = "figure"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = !title.isEmpty
            case .listing(let x): kind = "listing"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = !title.isEmpty
            case .literalBlock(let x): kind = "literal"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = !title.isEmpty
            case .math(let x): kind = "equation"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = !title.isEmpty
            case .table(let x): kind = "table"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = !title.isEmpty
            case .paragraph(let x): kind = "paragraph"; title = (x.title ?? x.meta.title ?? x.text).inlines.nativeLabelText; meta = x.meta; canShowLabel = true
            case .list(let x): kind = "list"; title = x.title?.inlines.nativeLabelText ?? ""; meta = x.meta; canShowLabel = false
            default: return
            }
            let collection = meta.attributes["collect"].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
            guard ["heading", "figure", "listing", "literal", "table", "equation"].contains(kind) || collection != nil || counters.mapping[kind] != nil else { return }
            let order: Double
            if let raw = meta.attributes["order"] {
                if let value = Double(raw), value.isFinite { order = value }
                else { order = 0; result[first].registryWarnings.append("Invalid registry order \(raw); using zero.") }
            } else { order = 0 }
            let id = "object-\(first)-\(result[first].objects.count)"
            result[first].objects.append(.init(id: id, blockID: result[first].id, kind: kind, title: title,
                level: kind == "heading" ? depth : 0, startsSection: kind == "heading" && depth == 1,
                collection: collection, order: order, canShowLabel: canShowLabel && (result[first].caption.map { $0.policy.position != .none } ?? true),
                referenceIDs: block.nativeReference.map { [$0.id] } ?? []))
        }
        func appendVerbatim(_ kind: BlockKind, text: String, title: AdocText?, meta: AdocBlockMeta,
                            path: [ListLevel], itemID: Int?) throws {
            let allowed: Set<String> = kind == .listing ? ["style", "1", "2", "language", "target", "source", "collect", "order", "captionpos", "captionalign"] : ["style", "1", "collect", "order", "captionpos", "captionalign"]
            guard Set(meta.attributes.keys).isSubset(of: allowed), meta.options.isEmpty else {
                throw NativePDFError.unsupported("Unsupported verbatim options; highlighting and line numbering are outside this renderer.")
            }
            let style = meta.attributes["style"] ?? meta.attributes["1"]
            let styles = kind == .listing ? ["source", "listing"] : ["literal"]
            if let style, !styles.contains(style) {
                throw NativePDFError.unsupported("Unsupported verbatim block style.")
            }
            let captionPolicy = try policy(kind.rawValue, meta.attributes)
            if let title, captionPolicy.position != .none {
                try append(.caption, title.inlines, path: path, itemID: itemID)
                result[result.count - 1].caption = .init(kind: kind.rawValue, bodyBlockID: result.count, policy: captionPolicy)
            }
            result.append(.init(id: result.count, kind: kind, runs: [.init(text: text, style: .code)],
                listPath: path, listItemID: itemID, language: meta.attributes["language"] ?? meta.attributes["2"] ?? meta.attributes["target"]))
            if title != nil, captionPolicy.position == .none {
                result[result.count - 1].caption = .init(kind: kind.rawValue, bodyBlockID: result.last!.id, policy: captionPolicy)
            }
        }
        func visitList(_ list: AdocList, path: [ListLevel], sectionDepth: Int) throws {
            if BibliographyFlow.isBibliography(list) {
                guard path.isEmpty else { throw NativePDFError.unsupported("Bibliographies inside list items are unsupported.") }
                result += try BibliographyFlow.blocks(list, startID: result.count, footnotes: footnotes, style: style)
                return
            }
            guard !list.items.isEmpty, list.title == nil, list.meta.options.isEmpty,
                  Set(list.meta.attributes.keys).isSubset(of: ["start", "style", "1", "collect", "order"]) else {
                throw NativePDFError.unsupported("List titles and custom list options are outside this renderer.")
            }
            let numberingStyle = list.meta.attributes["style"] ?? list.meta.attributes["1"]
            guard numberingStyle == nil || numberingStyle == "arabic" else {
                throw NativePDFError.unsupported("Only decimal numbering is supported for ordered lists.")
            }
            let markers: [String]
            switch list.kind {
            case .unordered:
                guard list.meta.attributes["start"] == nil, numberingStyle == nil else {
                    throw NativePDFError.unsupported("Unordered lists do not take a numbering style or start value.")
                }
                markers = Array(repeating: "•", count: list.items.count)
            case .ordered:
                let rawStart = list.meta.attributes["start"] ?? "1"
                guard let start = Int(rawStart), start >= 1, start <= Int.max - (list.items.count - 1) else {
                    throw NativePDFError.unsupported("List start must be a positive, representable integer.")
                }
                markers = list.items.indices.map { "\(start + $0)." }
            case .callout: throw NativePDFError.unsupported("Callout lists are outside this renderer.")
            }
            let level = ListLevel(id: nextListID, markers: markers)
            nextListID += 1
            let itemPath = path + [level]
            for (index, item) in list.items.enumerated() {
                guard !item.principal.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      item.title == nil else {
                    throw NativePDFError.unsupported("List items need a nonempty principal and no separate title.")
                }
                let itemID = result.count
                try append(.paragraph, item.principal.inlines, path: itemPath, itemID: itemID)
                if let id = item.id ?? item.meta.id {
                    result[itemID].references.append(.init(id: id, label: (item.reftext ?? item.meta.reftext)?.inlines.nativeLabelText ?? id,
                        explicitLabel: item.reftext != nil || item.meta.reftext != nil))
                }
                result[itemID].marker = markers[index]
                result[itemID].keepWithNext = !item.blocks.isEmpty
                result[itemID].spacingAfter = style.listPrincipalSpacing
                try visit(item.blocks, path: itemPath, itemID: itemID, sectionDepth: sectionDepth)
            }
            if let last = result.indices.last { result[last].spacingAfter = max(result[last].spacingAfter ?? style[result[last].kind].spaceAfter, style.listSpacingAfter) }
        }
        func visitLeaf(_ block: AdocBlock, path: [ListLevel], itemID: Int?) throws {
            switch block {
            case .paragraph(let paragraph): try append(.paragraph, paragraph.text.inlines, path: path, itemID: itemID)
            case .math(let math):
                guard math.meta.options.isEmpty,
                      Set(math.meta.attributes.keys).isSubset(of: ["style", "1", "collect", "order", "align", "captionpos", "captionalign"]) else {
                    throw NativePDFError.unsupported("Equations support alignment, captions, and collection options.")
                }
                let alignment = math.meta.attributes["align"].flatMap(NativePDFCaptionPolicy.Alignment.init(rawValue:))
                guard math.meta.attributes["align"] == nil || alignment != nil else {
                    throw NativePDFError.unsupported("Equation align must be left, center, or right.")
                }
                let captionPolicy = try policy("equation", math.meta.attributes)
                if let title = math.title, captionPolicy.position != .none {
                    try append(.caption, title.inlines, path: path, itemID: itemID)
                    result[result.count - 1].caption = .init(kind: "equation", bodyBlockID: result.count, policy: captionPolicy)
                }
                let equation = try Equation(kind: math.kind, source: math.body, display: true)
                result.append(.init(id: result.count, kind: .equation,
                    runs: [.init(text: math.body, style: .math, equation: equation)], listPath: path, listItemID: itemID,
                    equationAlignment: alignment))
                if math.title != nil, captionPolicy.position == .none {
                    result[result.count - 1].caption = .init(kind: "equation", bodyBlockID: result.last!.id, policy: captionPolicy)
                }
            case .listing(let listing):
                try appendVerbatim(.listing, text: listing.text.plain, title: listing.title, meta: listing.meta, path: path, itemID: itemID)
            case .literalBlock(let literal):
                try appendVerbatim(.literal, text: literal.text.plain, title: literal.title, meta: literal.meta, path: path, itemID: itemID)
            case .blockMacro(let macro) where macro.name == "toc" || macro.name == "listof":
                guard path.isEmpty else { throw NativePDFError.unsupported("Generated lists cannot be attached to a list item yet.") }
                result.append(.init(id: result.count, kind: .generatedList, runs: [], generatedList: try GeneratedListRequest(macro)))
            case .blockMacro(let macro) where macro.name == "image":
                let captionPolicy = try policy("figure", macro.meta.attributes.merging(macro.attributes, uniquingKeysWith: { _, value in value }))
                result.append(.init(id: result.count, kind: .image,
                    runs: try runs(captionPolicy.position == .none ? [] : macro.title?.inlines ?? [], style: .italic, footnotes: footnotes),
                    listPath: path, listItemID: itemID, image: try ImageRequest(macro)))
                result[result.count - 1].caption = .init(kind: "figure", bodyBlockID: result.last!.id, policy: captionPolicy)
            case .table(let table):
                let captionPolicy = try policy("table", table.meta.attributes)
                if let title = table.title, captionPolicy.position != .none {
                    try append(.caption, title.inlines, path: path, itemID: itemID)
                    result[result.count - 1].caption = .init(kind: "table", bodyBlockID: result.count, policy: captionPolicy)
                }
                let request = try TableRequest(table, footnotes: footnotes)
                result.append(.init(id: result.count, kind: .table, runs: [],
                    listPath: path, listItemID: itemID, table: request))
                if table.title != nil, captionPolicy.position == .none {
                    result[result.count - 1].caption = .init(kind: "table", bodyBlockID: result.last!.id, policy: captionPolicy)
                }
            case .blockMacro(let macro) where macro.name == "pagebreak" || macro.name == "columnbreak":
                guard macro.target?.isEmpty ?? true, macro.attributes.isEmpty, macro.meta.attributes.isEmpty else {
                    throw NativePDFError.unsupported("Break macros take no target or attributes.")
                }
                result.append(.init(id: result.count,
                    kind: macro.name == "pagebreak" ? .pageBreak : .columnBreak, runs: []))
            default: throw NativePDFError.unsupported("Unsupported block in the native PDF renderer.")
            }
        }
        func visit(_ blocks: [AdocBlock], path: [ListLevel] = [], itemID: Int? = nil, sectionDepth: Int = 1) throws {
            for block in blocks {
                let first = result.count
                switch block {
                case .section(let section):
                    try append(.heading, section.title.inlines, path: path, itemID: itemID)
                    result[first].bookmarkLevel = sectionDepth
                    try visit(section.blocks, path: path, itemID: itemID, sectionDepth: sectionDepth + 1)
                case .list(let list): try visitList(list, path: path, sectionDepth: sectionDepth)
                case .open(let open) where !path.isEmpty:
                    guard open.title == nil, open.meta.attributes.isEmpty, open.meta.options.isEmpty else {
                        throw NativePDFError.unsupported("Styled open blocks inside list items are outside this renderer.")
                    }
                    try visit(open.blocks, path: path, itemID: itemID, sectionDepth: sectionDepth)
                default: try visitLeaf(block, path: path, itemID: itemID)
                }
                if let reference = block.nativeReference {
                    guard first < result.count, !result[first].kind.isBreak else {
                        throw NativePDFError.unsupported("An anchored block has no rendered destination.")
                    }
                    result[first].references.append(reference)
                }
                try register(block, first: first, depth: sectionDepth)
            }
        }
        if let title = document.header?.title { try append(.title, title.inlines) }
        try visit(document.blocks)
        let noteNumbers = try counters.apply(to: &result)
        result = CaptionPolicies.relocate(result)
        let labels = try NavigationResolver.labels(result)
        for index in result.indices {
            result[index].runs = try NavigationResolver.resolve(result[index].runs, labels: labels)
            if let runs = result[index].bibliography?.labelRuns {
                let resolved = try BibliographyFlow.resolveLabel(runs,labels:labels)
                result[index].bibliography?.labelRuns = resolved.runs
                result[index].bibliography?.label = resolved.text
                result[index].marker = resolved.text
            }
        }
        let definitions = try footnotes.definitions(labels: labels)
        let numbered: [FootnoteDefinition]
        if noteNumbers.isEmpty { numbered = definitions }
        else {
            let source = Dictionary(uniqueKeysWithValues: definitions.map { ($0.id, $0) })
            numbered = try noteNumbers.map { assignment in
                guard let original = source[assignment.definitionID] else { throw NativePDFError.unsupported("Missing numbered note definition.") }
                return .init(id: assignment.id, number: assignment.number, runs: original.runs,
                    numberLabel: assignment.label, counter: assignment.counter, ordinal: assignment.ordinal)
            }
        }
        if !result.isEmpty { result[0].footnotes = numbered }
        return result
    }

    static func runs(_ nodes: [AdocInline], style: FontStyle, footnotes: FootnoteCollector? = nil, fontState: AdocInlineStyle.State? = nil) throws -> [StyledRun] {
        try resolvedRuns(AdocInlineDecoration.resolved(AdocInlineAlignment.resolved(nodes)),style:style,footnotes:footnotes,fontState:fontState)
    }
    private static func resolvedRuns(_ nodes: [AdocInline], style: FontStyle, footnotes: FootnoteCollector? = nil, fontState: AdocInlineStyle.State? = nil) throws -> [StyledRun] {
        var state = fontState ?? .init()
        if fontState == nil {
            state.bold = style == .bold || style == .boldItalic
            state.italic = style == .italic || style == .boldItalic || style == .lightItalic
            if style == .light || style == .lightItalic { state.weight = .light }
        }
        func face(_ next: AdocInlineStyle.State) -> FontStyle {
            if next.weight == .light { return next.italic ? .lightItalic : .light }
            return next.bold ? (next.italic ? .boldItalic : .bold) : (next.italic ? .italic : .regular)
        }
        func restyled(_ children: [AdocInline], as next: FontStyle) throws -> [StyledRun] {
            if next == .code || style == .code {
                guard state.slant != .oblique else { throw NativePDFError.unsupported("Oblique monospace combinations are unsupported.") }
                guard style == .regular || style == next else { throw NativePDFError.unsupported("Monospace cannot be combined with proportional font emphasis.") }
                return try resolvedRuns(children,style:next,footnotes:footnotes,fontState:state)
            }
            var inherited = state
            if next == .bold { inherited.bold = true }
            if next == .italic { inherited.italic = true }
            return try resolvedRuns(children,style:face(inherited),footnotes:footnotes,fontState:inherited)
        }
        return try nodes.flatMap { node -> [StyledRun] in
            switch node {
            case .text(let text, _): return [.init(text: text, style: style, smallCaps:state.smallCaps ? true : nil,oblique:state.slant == .oblique ? true : nil,underline:state.underline ? true : nil)]
            case .math(let kind, let source, let display, _):
                guard !display else { throw NativePDFError.unsupported("Display math needs its own paragraph or block, rather than a nested inline container.") }
                return [.init(text: source, style: .math, equation: try Equation(kind: kind, source: source, display: false),underline:state.underline ? true : nil)]
            case .footnote(let content, let ref, _, _):
                guard let footnotes else { throw NativePDFError.unsupported("Nested footnotes are unsupported.") }
                var run = try footnotes.reference(content: content, name: ref)
                run.underline = state.underline ? true : nil
                return [run]
            case .styled(let children, let change, _):
                let next = change.resolved(over:state)
                guard style != .code || (change.weight == nil && change.slant == nil && change.italic == nil && change.bold == nil && change.smallCaps == nil) else { throw NativePDFError.unsupported("Font overrides inside monospace text are unsupported.") }
                return try resolvedRuns(children,style:style == .code ? .code : face(next),footnotes:footnotes,fontState:next)
            case .strong(let children, _): return try restyled(children, as: .bold)
            case .emphasis(let children, _): return try restyled(children, as: .italic)
            case .mono(let children, _): return try restyled(children, as: .code)
            case .superscript(let children, _), .subscript(let children, _):
                let script: StyledRun.Script
                if case .superscript = node { script = .superscript } else { script = .subscript }
                return try resolvedRuns(children,style:style,footnotes:footnotes,fontState:state).map { run in
                    guard run.script == nil else { throw NativePDFError.unsupported("Nested superscript/subscript text is unsupported.") }
                    var run = run; run.script = script; return run
                }
            case .inlineMacro(let name, let target, let body, let span) where ["http", "https", "mailto"].contains(name):
                return try resolvedRuns([.link(target: name + ":" + (target ?? ""),
                    text: AdocText(plain: body).inlines, span: span)], style: style, footnotes: footnotes,fontState:state)
            case .link(let target, let text, _):
                let link = try LinkTarget.link(target)
                let values = text.isEmpty ? [StyledRun(text: target, style: style,smallCaps:state.smallCaps ? true : nil,oblique:state.slant == .oblique ? true : nil,underline:state.underline ? true : nil)] : try resolvedRuns(text, style: style, footnotes: footnotes,fontState:state)
                return try values.map { run in
                    guard run.link == nil else { throw NativePDFError.unsupported("Nested links are unsupported.") }
                    var run = run; run.link = link; return run
                }
            case .xref(let target, let text, _):
                let link = try LinkTarget.local(target.raw)
                let values = text.isEmpty ? [StyledRun(text: "", style: style,smallCaps:state.smallCaps ? true : nil,oblique:state.slant == .oblique ? true : nil,underline:state.underline ? true : nil)] : try resolvedRuns(text, style: style, footnotes: footnotes,fontState:state)
                return try values.map { run in
                    guard run.link == nil else { throw NativePDFError.unsupported("Nested links are unsupported.") }
                    var run = run; run.link = link; return run
                }
            default: throw NativePDFError.unsupported("Unsupported inline node in native PDF renderer: \(node)")
            }
        }
    }
}

struct Paginator {
    let fonts: FontCatalog
    var imageCatalog: ImageCatalog? = nil
    var style: NativePDFStyle = .init()
    var notePlacement: NativePDFNotePlacement = .footnotes
    var pageFootnotes: PageFootnoteConstraints? = nil
    var hyphenator: NativePDFHyphenator? = nil

    func layout(_ blocks: [FlowBlock], geometry: PageGeometry = .init()) throws -> PageLayout {
        try geometry.validate()
        try style.validate()
        func textStyle(_ block: FlowBlock) -> NativePDFTextStyle {
            var value = style[block.kind]
            if let presentation = block.bibliography?.presentation { value.leading *= presentation.lineSpacing }
            return value
        }
        func after(_ block: FlowBlock) -> Double { block.spacingAfter ?? textStyle(block).spaceAfter }
        var output = PageLayout(width: geometry.width, height: geometry.height,
            left: geometry.left, right: geometry.right, top: geometry.top, bottom: geometry.bottom,
            columns: geometry.columns, columnGap: geometry.columnGap, lines: [])
        output.notePlacement = notePlacement
        var endnoteGutters: [String: Double] = [:]
        for entry in blocks.compactMap(\.endnote) {
            let width = fonts[.regular].pdf.width(of: entry.label, size: style[.endnote as NativePDFTextRole].size)
            endnoteGutters[entry.scopeID] = max(endnoteGutters[entry.scopeID] ?? 0, width)
        }
        var bibliographyGutters: [Int: Double] = [:]
        let labeledBibliographies = Set(blocks.compactMap { block in block.bibliography.flatMap { $0.label != nil ? $0.groupID : nil } })
        for block in blocks {
            guard let item = block.bibliography else { continue }
            let width = item.labelRuns.map { fonts.width($0,size:style[.bibliography as NativePDFTextRole].size) } ?? item.label.map { fonts[.regular].pdf.width(of: $0, size: style[.bibliography as NativePDFTextRole].size) } ?? 0
            let minimum = item.presentation == nil || labeledBibliographies.contains(item.groupID) || item.presentation?.hangingIndent == true ? style.bibliographyMinimumLabelWidth : 0
            bibliographyGutters[item.groupID] = max(bibliographyGutters[item.groupID] ?? minimum, width)
        }
        let breaker = LineBreaker(fonts: fonts)
        var gutters: [Int: Double] = [:]
        for block in blocks {
            for level in block.listPath where gutters[level.id] == nil {
                let widest = level.markers.map { fonts[.regular].pdf.width(of: $0, size: style[.paragraph].size) }.max() ?? 0
                gutters[level.id] = max(style.listMinimumMarkerWidth, widest) + style.listMarkerGap
            }
        }
        let indents = blocks.map { block in
            block.listPath.reduce(0.0) { $0 + gutters[$1.id]! } + Double(block.generatedEntry?.depth ?? 0) * style.generatedListIndent + (block.endnote.map { endnoteGutters[$0.scopeID]! } ?? 0)
                + (block.bibliography.map { $0.indented ? 2 * style[.bibliography as NativePDFTextRole].size : $0.fullWidth || $0.presentation?.alignment == .margin ? 0 : bibliographyGutters[$0.groupID]! + (labeledBibliographies.contains($0.groupID) || $0.presentation == nil ? style.bibliographyLabelGap : 0) } ?? 0)
        }
        let prepared = try blocks.enumerated().map { index, block -> [PreparedLine] in
            if block.kind.isBreak || block.kind == .table { return [] }
            let padding = block.kind.isVerbatim ? style.verbatimPadding : 0
            let width = output.columnWidth - indents[index] - 2 * padding - (block.generatedEntry.map { $0.numberColumnWidth + style.generatedListPageGap } ?? 0)
            guard width >= 24 else { throw NativePDFError.unsupported("Block indentation and padding leave no usable text region.") }
            if block.kind.isVerbatim {
                let source = block.runs.map(\.text).joined()
                output.verbatimSources.append(.init(blockID: block.id, kind: block.kind,
                    language: block.language, source: source,
                    expandedLines: try VerbatimBreaker.expandedLines(source, tabWidth: style.verbatimTabWidth), tabWidth: style.verbatimTabWidth))
                return try VerbatimBreaker(fonts: fonts, style: style).wrap(source, size: textStyle(block).size, width: width)
            }
            if block.kind == .bibliography {
                var lines = try breaker.detailed(block.runs, size: textStyle(block).size, width: width, hyphenator: hyphenator)
                if let item = block.bibliography, !item.fullWidth, !item.indented, item.presentation?.alignment != .margin, item.presentation?.hangingIndent == true,
                   !labeledBibliographies.contains(item.groupID), block.id == item.id, !lines.isEmpty {
                    lines[0].extraIndent = -indents[index]
                }
                return lines
            }
            if block.kind == .paragraph {
                output.paragraphSources.append(.init(blockID: block.id, runs: block.runs))
                return try breaker.detailed(block.runs, size: textStyle(block).size, width: width, hyphenator: hyphenator)
            }
            let lines = try breaker.wrap(block.runs, size: textStyle(block).size, width: width)
            if let entry = block.endnote {
                output.endnoteSources.append(.init(blockID: block.id, noteID: entry.noteID, number: entry.number, runs: block.runs, numberLabel: entry.numberLabel, counter: entry.counter))
                let labelWidth = fonts[.regular].pdf.width(of: entry.label, size: textStyle(block).size)
                return lines.enumerated().map { index, runs in
                    guard index == 0 else { return PreparedLine(runs: runs) }
                    return PreparedLine(runs: [.init(text: entry.label, style: .regular,
                        link: .init(kind: .footnoteBacklink, value: entry.backlinkReferenceID))] + runs,
                        extraIndent: -labelWidth)
                }
            }
            return lines.map { PreparedLine(runs: $0) }
        }
        let rowMetrics = prepared.enumerated().map { index, lines in
            lines.enumerated().map { row, line in
                let marker = row == 0 ? blocks[index].bibliography?.labelRuns ?? [] : []
                return TextRowMetrics(line.runs+marker, size: textStyle(blocks[index]).size, leading: textStyle(blocks[index]).leading, fonts: fonts)
            }
        }
        let rowHeights = rowMetrics.map { rows in
            rows.reduce(into: [0.0]) { $0.append($0.last! + $1.height) }
        }
        func textHeight(_ index: Int, _ range: Range<Int>? = nil) -> Double {
            let values = rowHeights[index]
            let range = range ?? 0..<values.count-1
            return values[range.upperBound]-values[range.lowerBound]
        }
        let labels = try NavigationResolver.labels(blocks)
        let capacity = output.height - output.bottom - output.top
        var measuredTables: [Int: MeasuredTable] = [:]
        for index in blocks.indices where blocks[index].kind == .table {
            guard let request = blocks[index].table else { throw NativePDFError.unsupported("Missing table data.") }
            let table = try request.measure(fonts: fonts, width: output.columnWidth - indents[index], capacity: capacity, style: style, references: labels)
            measuredTables[index] = table
            output.tableSources.append(table.source(blockID: blocks[index].id))
        }
        let notes = try MeasuredFootnotes(blocks.flatMap(\.footnotes), fonts: fonts, width: pageFootnotes == nil ? output.columnWidth : output.contentWidth, style: style[.footnote as NativePDFTextRole])
        output.footnoteSources = notes.sources
        output.footnoteMaximumFraction = style.footnoteMaximumFraction
        let noteMaximum = capacity * style.footnoteMaximumFraction
        func references(_ runs: [StyledRun]) -> [FootnoteReference] { notePlacement == .footnotes ? runs.compactMap(\.footnote) : [] }
        func rowReferences(_ row: MeasuredTableRow) -> [FootnoteReference] { row.cells.flatMap { $0.lines.flatMap { references($0) } } }
        var measuredImages: [Int: MeasuredImage] = [:]
        for index in blocks.indices where blocks[index].kind == .image {
            guard let imageCatalog, let request = blocks[index].image else {
                throw NativePDFError.unsupported("Image layout requires a document source directory.")
            }
            // Reserve preceding heading/short-parent keeps before fitting a tall
            // image. The complete figure and caption can then move as one unit.
            var prefix: [Int] = []
            var previous = index - 1
            while previous >= 0 {
                let block = blocks[previous]
                guard !block.kind.isBreak, !prepared[previous].isEmpty,
                      block.keepsFollowing && (block.kind.isHeading || prepared[previous].count <= 2) else { break }
                prefix.append(previous)
                previous -= 1
            }
            var reserved = 0.0
            for (offset, prior) in prefix.reversed().enumerated() {
                reserved += textHeight(prior) + after(blocks[prior])
                if offset > 0 { reserved += style[blocks[prior].kind].spaceBefore }
            }
            if !prefix.isEmpty { reserved += style[blocks[index].kind].spaceBefore }
            let keepNotes = (prefix + [index]).flatMap { prepared[$0].flatMap { references($0.runs) } }
            let imageNoteMaximum = min(noteMaximum, max(0, capacity - reserved - textHeight(index)
                - (prepared[index].isEmpty ? 0 : style.imageCaptionGap) - 24))
            guard let notePlan = notes.plan(pending: [], references: keepNotes, maximumHeight: imageNoteMaximum, atomicHeight: imageNoteMaximum) else {
                throw NativePDFError.unsupported("Figure references need more space than the configured note area.")
            }
            measuredImages[index] = try imageCatalog.fit(request,
                width: output.columnWidth - indents[index], maximumHeight: capacity - reserved - notes.height(notePlan),
                captionHeight: textHeight(index), captionGap: style.imageCaptionGap)
        }
        let indicesByID = Dictionary(uniqueKeysWithValues: blocks.enumerated().map { ($0.element.id, $0.offset) })
        func trailingIndex(_ index: Int) -> Int? { blocks[index].trailingCaptionID.flatMap { indicesByID[$0] } }
        func trailingHeight(_ index: Int) -> Double {
            guard let next = trailingIndex(index) else { return 0 }
            return after(blocks[index]) + style[NativePDFTextRole.caption].spaceBefore + textHeight(next)
        }
        func trailingReferences(_ index: Int) -> [FootnoteReference] {
            trailingIndex(index).map { prepared[$0].flatMap { references($0.runs) } } ?? []
        }
        // Compute keeps backwards so a short parent can stay with the start of
        // a nested list or continuation, without keeping an entire long item.
        var minimumReferences = Array(repeating: [FootnoteReference](), count: blocks.count)
        var minimums = Array(repeating: 0.0, count: blocks.count)
        var nextContent: Int?
        for index in blocks.indices.reversed() {
            let block = blocks[index]
            if block.kind.isBreak { nextContent = nil; continue }
            if let table = measuredTables[index] {
                minimumReferences[index] = table.rows.prefix(table.headerRowCount + 1).flatMap { rowReferences($0) }
                minimums[index] = table.minimumHeight
                if table.rows.count <= table.headerRowCount + 1 {
                    minimums[index] += trailingHeight(index)
                    minimumReferences[index] += trailingReferences(index)
                }
                nextContent = index
                continue
            }
            if let image = measuredImages[index] {
                minimumReferences[index] = prepared[index].flatMap { references($0.runs) }
                minimums[index] = image.totalHeight
                nextContent = index
                continue
            }
            guard !prepared[index].isEmpty else { continue }
            let keep = block.keepsFollowing && (block.kind.isHeading || prepared[index].count <= 2)
            let count = keep || block.kind == .caption || block.kind == .generatedEntry || (block.kind == .endnote && prepared[index].count == 3) ? prepared[index].count : min(2, prepared[index].count)
            minimumReferences[index] = prepared[index].prefix(count).flatMap { references($0.runs) }
            minimums[index] = textHeight(index, 0..<count) + (block.kind.isVerbatim ? 2 * style.verbatimPadding : 0)
            if (block.kind.isVerbatim || block.kind == .equation), trailingIndex(index) != nil, prepared[index].count <= 3 {
                minimums[index] = textHeight(index) + (block.kind.isVerbatim ? 2 * style.verbatimPadding : 0) + trailingHeight(index)
                minimumReferences[index] += trailingReferences(index)
            }
            if keep, let next = nextContent {
                minimumReferences[index] += minimumReferences[next]
                minimums[index] += after(block) + style[blocks[next].kind].spaceBefore + minimums[next]
            }
            nextContent = index
        }
        var page = 0
        var column = 0
        var y = output.top
        var end: Double {
            guard let pageFootnotes else { return output.height - output.bottom }
            if pageFootnotes.noteOnly.contains(page) { return output.top }
            let limit = min(pageFootnotes.budgets[page] ?? capacity, output.pageNoteBudgetRequests[page] ?? capacity)
            return output.height - output.bottom - min(pageFootnotes.reservations[page] ?? 0, limit)
        }
        var regionReferences: [FootnoteReference] = []
        var pendingNotes: [MeasuredFootnotes.Request] = []
        var regionNoteMaximum = noteMaximum
        func combined(_ additional: [FootnoteReference]) -> [FootnoteReference] {
            var seen = Set(regionReferences.map(\.occurrenceID))
            return regionReferences + additional.filter { seen.insert($0.occurrenceID).inserted }
        }
        func floor(_ references: [FootnoteReference]) -> Int {
            references.map { pageFootnotes?.referenceFloors[$0.occurrenceID] ?? 0 }.max() ?? 0
        }
        func fits(_ height: Double, references additional: [FootnoteReference] = []) -> Bool {
            if pageFootnotes != nil { return floor(additional) <= page && y + height <= end + 0.00001 }
            guard let plan = notes.plan(pending: pendingNotes, references: combined(additional), maximumHeight: regionNoteMaximum, atomicHeight: regionNoteMaximum),
                  pendingNotes.isEmpty || !plan.fragments.isEmpty else { return false }
            return y + height + notes.height(plan) <= end + 0.00001
        }
        func admit(_ additional: [FootnoteReference]) { if pageFootnotes == nil { regionReferences = combined(additional) } }
        func finishRegion() throws {
            if pageFootnotes != nil { return }
            let maximum = y == output.top ? capacity : regionNoteMaximum
            guard let plan = notes.plan(pending: pendingNotes, references: regionReferences, maximumHeight: maximum, atomicHeight: regionNoteMaximum),
                  pendingNotes.isEmpty || !plan.fragments.isEmpty else {
                throw NativePDFError.unsupported("A continued footnote cannot make progress in this region; enlarge the region or reduce note leading.")
            }
            pendingNotes = notes.place(plan, page: page, column: column, layout: &output, fonts: fonts)
            regionReferences = []
        }
        func advanceRegion() throws {
            try finishRegion()
            column += 1
            if column == output.columns { column = 0; page += 1 }
            y = output.top
            regionNoteMaximum = noteMaximum
        }
        func advancePage(to target: Int? = nil) throws {
            try finishRegion()
            page = max(page + 1, target ?? (page + 1)); column = 0; y = output.top
            regionNoteMaximum = noteMaximum
        }
        func ensureRoom(_ height: Double, before: Double = 0, references: [FootnoteReference], message: String) throws {
            if let constraints = pageFootnotes {
                guard height <= capacity + 0.00001 else { throw NativePDFError.unsupported(message) }
                if floor(references) > page { try advancePage(to: floor(references)) }
                if y > output.top, !fits(before + height, references: references) { try advanceRegion() }
                while y == output.top {
                    if constraints.noteOnly.contains(page) { try advancePage(); continue }
                    if height > end - output.top + 0.00001, !references.isEmpty {
                        output.pageNoteBudgetRequests[page] = min(output.pageNoteBudgetRequests[page] ?? capacity, max(0, capacity - height))
                    }
                    if fits(height, references: references) { return }
                    try advanceRegion()
                }
                guard fits(before + height, references: references) else { throw NativePDFError.unsupported(message) }
                return
            }
            if y > output.top, !fits(before + height, references: references) { try advanceRegion() }
            // Older continuations have priority. If a body keep/new reference
            // cannot coexist with them, emit a note-only region and retry.
            if y == output.top { regionNoteMaximum = min(regionNoteMaximum, max(0, capacity - height)) }
            while y == output.top, !fits(height, references: references), !pendingNotes.isEmpty {
                try advanceRegion()
                regionNoteMaximum = min(regionNoteMaximum, max(0, capacity - height))
            }
            guard fits(height + (y > output.top ? before : 0), references: references) else { throw NativePDFError.unsupported(message) }
        }
        for (blockIndex, block) in blocks.enumerated() {
            if block.kind == .pageBreak {
                if y > output.top || column > 0 { try finishRegion(); page += 1; column = 0; y = output.top; regionNoteMaximum = noteMaximum }
                continue
            }
            if block.kind == .columnBreak {
                if y > output.top { try advanceRegion() }
                continue
            }
            if let table = measuredTables[blockIndex] {
                try ensureRoom(minimums[blockIndex], before: textStyle(block).spaceBefore, references: minimumReferences[blockIndex],
                    message: "A table row, headers, and initial footnote fragments cannot fit in a fresh column.")
                if y > output.top { y += textStyle(block).spaceBefore }
                func placeRow(_ index: Int, repeated: Bool = false) {
                    let row = table.rows[index]
                    admit(rowReferences(row))
                    let regionX = output.columnX(column) + indents[blockIndex]
                    var x = regionX
                    var cells: [PositionedTableCell] = []
                    for (cellIndex, cell) in row.cells.enumerated() {
                        let width = table.widths[cellIndex]
                        let contentHeight = cell.metrics.reduce(0) { $0 + $1.height }
                        let extraHeight = row.height - 2 * style.tablePadding - contentHeight
                        let verticalOffset: Double = switch cell.verticalAlignment {
                        case .top: 0
                        case .middle: extraHeight / 2
                        case .bottom: extraHeight
                        }
                        var lineIndices: [Int] = []
                        var cellY = y + style.tablePadding + verticalOffset
                        for (offset, runs) in cell.lines.enumerated() {
                            let textWidth = fonts.width(runs, size: style[.table].size)
                            let spare = width - 2 * style.tablePadding - textWidth
                            let shift: Double = switch cell.alignment {
                            case .left: 0
                            case .center: spare / 2
                            case .right: spare
                            }
                            let lineX = x + style.tablePadding + shift
                            let indent = lineX - output.columnX(column)
                            let available = width - 2 * style.tablePadding - shift
                            lineIndices.append(output.lines.count)
                            output.lines.append(.init(blockID: block.id, kind: .table, page: page, column: column,
                                x: lineX, baseline: cellY + cell.metrics[offset].baseline,
                                size: style[.table].size, leading: cell.metrics[offset].height, width: textWidth,
                                indent: indent, availableWidth: available, rightInset: output.columnWidth - indent - available,
                                sourceLine: nil, sourceFragment: nil, listID: block.listPath.last?.id,
                                listItemID: block.listItemID, listDepth: block.listPath.count, marker: nil, runs: runs,
                                baselineOffset: cell.metrics[offset].baseline == style[.table].size ? nil : cell.metrics[offset].baseline))
                            cellY += cell.metrics[offset].height
                        }
                        cells.append(.init(x: x, width: width, alignment: cell.alignment.rawValue,
                            verticalAlignment: cell.verticalAlignment.rawValue, lineIndices: lineIndices))
                        x += width
                    }
                    output.tableRows.append(.init(blockID: block.id, sourceRow: index, page: page, column: column,
                        x: regionX, top: y, width: table.widths.reduce(0, +), height: row.height,
                        isHeader: index < table.headerRowCount, repeatedHeader: repeated, cells: cells))
                    y += row.height
                }
                for index in 0..<table.headerRowCount { placeRow(index) }
                for index in table.headerRowCount..<table.rows.count {
                    let isLast = index == table.rows.count - 1
                    let suffix = isLast ? trailingHeight(blockIndex) : 0
                    let refs = rowReferences(table.rows[index]) + (isLast ? trailingReferences(blockIndex) : [])
                    if !fits(table.rows[index].height + suffix, references: refs) {
                        try advanceRegion()
                        let headers = table.rows.prefix(table.headerRowCount).reduce(0) { $0 + $1.height }
                        try ensureRoom(headers + table.rows[index].height + suffix, references: refs,
                            message: "A table row, headers, and initial footnote fragments cannot fit in a fresh column.")
                        for header in 0..<table.headerRowCount { placeRow(header, repeated: true) }
                    }
                    placeRow(index)
                }
                y += after(block)
                continue
            }
            if let image = measuredImages[blockIndex], let request = block.image {
                guard image.totalHeight <= capacity + 0.00001 else { throw NativePDFError.invalidPageGeometry }
                try ensureRoom(image.totalHeight, before: textStyle(block).spaceBefore, references: minimumReferences[blockIndex],
                    message: "A figure and initial footnote fragments cannot fit in a fresh column.")
                admit(minimumReferences[blockIndex])
                if y > output.top { y += textStyle(block).spaceBefore }
                let regionX = output.columnX(column) + indents[blockIndex]
                let regionWidth = output.columnWidth - indents[blockIndex]
                func alignedX(_ width: Double) -> Double {
                    switch request.alignment {
                    case .left: regionX
                    case .center: regionX + (regionWidth - width) / 2
                    case .right: regionX + regionWidth - width
                    }
                }
                let captionPolicy = block.caption?.policy ?? CaptionPolicies.defaults("figure")
                let captionAlignment = captionPolicy.alignment ?? NativePDFCaptionPolicy.Alignment(rawValue: request.alignment.rawValue)!
                let above = captionPolicy.position == .top && image.captionHeight > 0
                let imageTop = above ? y + image.captionHeight + style.imageCaptionGap : y
                let captionTop = image.captionHeight > 0 ? (above ? y : y + image.height + style.imageCaptionGap) : nil
                output.images.append(.init(blockID: block.id, assetKey: image.assetKey, page: page, column: column,
                    x: alignedX(image.width), top: imageTop, width: image.width, height: image.height,
                    regionX: regionX, regionWidth: regionWidth, captionTop: captionTop,
                    captionHeight: image.captionHeight, alignment: request.alignment, alt: request.alt,
                    listItemID: block.listItemID, listDepth: block.listPath.count,
                    captionPosition: captionPolicy.position, captionAlignment: captionAlignment))
                if let captionTop {
                    for (offset, line) in prepared[blockIndex].enumerated() {
                        let width = fonts.width(line.runs, size: textStyle(block).size)
                        let shift = captionAlignment == .center ? (regionWidth - width) / 2 : captionAlignment == .right ? regionWidth - width : 0
                        let x = regionX + shift
                        let indent = x - output.columnX(column)
                        output.lines.append(.init(blockID: block.id, kind: .image, page: page, column: column,
                            x: x, baseline: captionTop + textHeight(blockIndex, 0..<offset) + rowMetrics[blockIndex][offset].baseline,
                            size: textStyle(block).size, leading: rowMetrics[blockIndex][offset].height, width: width, indent: indent,
                            availableWidth: output.columnWidth - indent, rightInset: 0,
                            sourceLine: nil, sourceFragment: nil, listID: block.listPath.last?.id,
                            listItemID: block.listItemID, listDepth: block.listPath.count, marker: nil, runs: line.runs,
                            baselineOffset: rowMetrics[blockIndex][offset].baseline == textStyle(block).size ? nil : rowMetrics[blockIndex][offset].baseline))
                    }
                }
                y += image.totalHeight + after(block)
                continue
            }
            let lines = prepared[blockIndex]
            guard !lines.isEmpty else { continue }
            let minimum = minimums[blockIndex]
            if block.kind.isVerbatim, trailingIndex(blockIndex) != nil {
                let count = lines.count <= 3 ? lines.count : 2
                guard textHeight(blockIndex, 0..<count) + 2 * style.verbatimPadding + trailingHeight(blockIndex) <= capacity + 0.00001 else {
                    throw NativePDFError.unsupported("A final listing fragment and its caption cannot fit in a fresh column.")
                }
            }
            guard minimum <= capacity + 0.00001 else {
                throw NativePDFError.unsupported("Block keep group is taller than a column.")
            }
            repeat {
                try ensureRoom(minimum, before: textStyle(block).spaceBefore, references: minimumReferences[blockIndex],
                    message: "A block keep group and initial footnote fragments cannot fit in a fresh column.")
                // Note continuations can consume the first body column. A book
                // chapter must still open at the first column of a fresh page.
                if block.startsNewPage, column > 0 { try advancePage() }
                else { break }
            } while true
            if y > output.top { y += textStyle(block).spaceBefore }
            let firstLineIndex = output.lines.count
            var index = 0
            while index < lines.count {
                let padding = block.kind.isVerbatim ? style.verbatimPadding : 0
                if block.kind.isVerbatim, trailingIndex(blockIndex) != nil, lines.count - index <= 3, y == output.top {
                    let refs = lines[index...].flatMap { references($0.runs) } + trailingReferences(blockIndex)
                    try ensureRoom(textHeight(blockIndex, index..<lines.count) + 2 * padding + trailingHeight(blockIndex), references: refs,
                        message: "A final listing fragment and caption cannot fit above the notes.")
                }
                if pageFootnotes != nil {
                    let remaining = lines.count - index
                    let count = remaining <= 3 ? remaining : 2
                    let refs = lines[index..<(index + count)].flatMap { references($0.runs) }
                    if floor(refs) > page { try advancePage(to: floor(refs)) }
                    if y == output.top {
                        try ensureRoom(textHeight(blockIndex, index..<index+count) + 2 * padding, references: refs,
                            message: "A text fragment cannot fit above the page footnote area.")
                    }
                }
                let fragmentTop = y
                if y == output.top {
                    let remaining = lines.count - index
                    let minimumLines = remaining <= 3 ? remaining : 2
                    regionNoteMaximum = min(regionNoteMaximum, max(0, capacity - textHeight(blockIndex, index..<index+minimumLines) - 2 * padding))
                }
                var fit = 0
                var candidateReferences: [FootnoteReference] = []
                for candidate in index..<lines.count {
                    candidateReferences += references(lines[candidate].runs)
                    let isLast = candidate == lines.count - 1
                    let suffix = isLast ? trailingHeight(blockIndex) : 0
                    let refs = candidateReferences + (isLast ? trailingReferences(blockIndex) : [])
                    guard fits(textHeight(blockIndex, index..<candidate+1) + 2 * padding + suffix, references: refs) else { break }
                    fit += 1
                }
                if fit == 0 {
                    guard y > output.top || !pendingNotes.isEmpty else { throw NativePDFError.unsupported("A text row cannot fit in a fresh column.") }
                    try advanceRegion(); continue
                }
                let remaining = lines.count - index
                if (block.kind == .paragraph || block.kind == .bibliography || block.kind == .endnote || block.kind.isVerbatim), remaining > fit {
                    if fit < 2 || (remaining - fit == 1 && fit == 2) {
                        guard y > output.top || !pendingNotes.isEmpty else {
                            throw NativePDFError.unsupported("The block cannot fit a fresh column without a single-line fragment; reduce leading or padding, or enlarge the region.")
                        }
                        try advanceRegion(); continue
                    }
                    if remaining - fit == 1 { fit -= 1 }
                }
                let take = min(fit, remaining)
                admit(lines[index..<(index + take)].flatMap { references($0.runs) })
                if block.kind.isVerbatim {
                    output.verbatimFragments.append(.init(blockID: block.id, page: page, column: column,
                        x: output.columnX(column) + indents[blockIndex], top: fragmentTop,
                        width: output.columnWidth - indents[blockIndex],
                        height: 2 * padding + textHeight(blockIndex, index..<index+take),
                        continuesFromPrevious: index > 0, continuesOnNext: take < remaining))
                }
                y += padding
                for (offset, line) in lines[index..<(index + take)].enumerated() {
                    let naturalWidth = fonts.width(line.runs, size: textStyle(block).size)
                    let measure = output.columnWidth - indents[blockIndex]
                    let alignment = block.kind == .equation ? block.equationAlignment ?? style.equationAlignment : block.kind == .caption ? block.caption?.policy.alignment : nil
                    let shift = alignment == .center ? (measure - naturalWidth) / 2 : alignment == .right ? measure - naturalWidth : 0
                    let indent = indents[blockIndex] + padding + line.extraIndent + shift
                    let x = output.columnX(column) + indent
                    var marker: PositionedMarker?
                    if index == 0, offset == 0, let text = block.marker {
                        let labelRuns = block.bibliography?.labelRuns
                        let width = labelRuns.map { fonts.width($0,size:textStyle(block).size) } ?? fonts[.regular].pdf.width(of: text, size: textStyle(block).size)
                        let gap = block.bibliography == nil ? style.listMarkerGap : style.bibliographyLabelGap
                        marker = .init(text: text, x: x - gap - width, width: width,runs:labelRuns)
                    }
                    let available = output.columnWidth - indent - padding - (block.generatedEntry.map { $0.numberColumnWidth + style.generatedListPageGap } ?? 0)
                    let paragraph = block.kind == .paragraph ? ParagraphGeometry.resolve(line, width: available, size: textStyle(block).size, fonts: fonts, style: style) : nil
                    let metrics = rowMetrics[blockIndex][index+offset]
                    output.lines.append(PositionedLine(blockID: block.id, kind: block.kind, page: page, column: column,
                        x: x, baseline: y + metrics.baseline,
                        size: textStyle(block).size, leading: metrics.height,
                        width: paragraph?.width ?? fonts.width(line.runs, size: textStyle(block).size), indent: indent,
                        availableWidth: output.columnWidth - indent - padding - (block.generatedEntry.map { $0.numberColumnWidth + style.generatedListPageGap } ?? 0),
                        rightInset: padding + (block.generatedEntry.map { $0.numberColumnWidth + style.generatedListPageGap } ?? 0),
                        sourceLine: line.sourceLine, sourceFragment: line.sourceFragment,
                        listID: block.listPath.last?.id, listItemID: block.listItemID,
                        listDepth: block.listPath.count, marker: marker, runs: paragraph?.runs ?? line.runs,
                        naturalWidth: paragraph?.naturalWidth, wordSpacing: paragraph?.wordSpacing ?? 0,
                        justificationLimited: paragraph?.limited ?? false, hyphenated: line.hyphenated,
                        baselineOffset: metrics.baseline == textStyle(block).size ? nil : metrics.baseline))
                    y += metrics.height
                }
                y += padding
                index += take
                if index < lines.count { try advanceRegion() }
            }
            if let entry = block.endnote {
                let indices = Array(firstLineIndex..<output.lines.count)
                guard let first = indices.first else { throw NativePDFError.unsupported("An endnote has no rendered text.") }
                let line = output.lines[first]
                let ascent = line.runs.map { run in run.equation.map { fonts.equation($0, size: line.size).ascent } ?? fonts[run.style].pdf.ascent(forSize: line.size) }.max() ?? line.size
                for ref in entry.referenceIDs {
                    output.noteDestinations.append(.init(id: ref, label: entry.label, blockID: block.id,
                        page: line.page, column: line.column, x: line.x, top: max(0, line.baseline - ascent)))
                }
                output.endnotes.append(.init(entry: entry, blockID: block.id, lineIndices: indices))
            }
            if let entry = block.generatedEntry, let last = output.lines.last {
                let number = entry.targetLabel ?? String(entry.targetPage)
                let width = fonts[.regular].pdf.width(of: number, size: style[.contentsEntry].size)
                let indent = output.columnWidth - width
                let numberIndex = output.lines.count
                output.lines.append(.init(blockID: block.id, kind: .generatedPageNumber, page: last.page, column: last.column,
                    x: output.columnX(last.column) + indent, baseline: last.baseline, size: last.size, leading: last.leading,
                    width: width, indent: indent, availableWidth: width, rightInset: 0,
                    sourceLine: nil, sourceFragment: nil, listID: nil, listItemID: nil, listDepth: 0, marker: nil,
                    runs: [.init(text: number, style: .regular, link: .init(kind: .registryID, value: entry.objectID))]))
                output.generatedEntries.append(.init(listID: entry.listID, objectID: entry.objectID,
                    labelLineIndices: Array(firstLineIndex..<numberIndex), numberLineIndex: numberIndex,
                    displayedPage: entry.targetPage, displayedLabel: number, numberColumnWidth: entry.numberColumnWidth))
            }
            y += after(block)
        }
        try finishRegion()
        while !pendingNotes.isEmpty {
            column += 1
            if column == output.columns { column = 0; page += 1 }
            y = output.top
            try finishRegion()
        }
        guard !output.lines.isEmpty || !output.images.isEmpty else { throw NativePDFError.unsupported("Document has no renderable content.") }
        output.imageAssets = imageCatalog?.records ?? []
        for block in blocks {
            guard let caption = block.caption else { continue }
            let indices = caption.policy.position == .none ? [] : output.lines.indices.filter { output.lines[$0].blockID == block.id }
            let alignment = caption.policy.alignment ?? block.image.flatMap { NativePDFCaptionPolicy.Alignment(rawValue: $0.alignment.rawValue) } ?? .left
            output.captions.append(.init(kind: caption.kind, bodyBlockID: caption.bodyBlockID, captionBlockID: block.id,
                position: caption.policy.position, alignment: alignment, lineIndices: indices))
        }
        try NavigationResolver.position(blocks, layout: &output, fonts: fonts)
        return output
    }
}
