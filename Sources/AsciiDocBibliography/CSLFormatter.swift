// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// A host-supplied occurrence position when the host owns citation history.
public enum CSLCitationPosition: String, Sendable, Equatable {
    case first, subsequent, ibid
    case ibidWithLocator = "ibid-with-locator"

    var conditions: Set<String> {
        switch self {
        case .first: return ["first"]
        case .subsequent: return ["subsequent"]
        case .ibid: return ["subsequent","ibid"]
        case .ibidWithLocator: return ["subsequent","ibid","ibid-with-locator"]
        }
    }
}

public struct CSLCitationItem: Sendable, Equatable {
    public var id: String
    public var locator: String?
    public var label: String
    public var prefix: String
    public var suffix: String
    /// Optional host context; nil retains automatic ordered-batch classification.
    /// Overrides affect this occurrence, without rewriting the batch's history.
    public var position: CSLCitationPosition?
    public var nearNote: Bool?
    public var firstReferenceNoteNumber: Int?
    public init(id: String, locator: String? = nil, label: String = "page", prefix: String = "", suffix: String = "",
                position: CSLCitationPosition? = nil, nearNote: Bool? = nil, firstReferenceNoteNumber: Int? = nil) {
        self.id = id; self.locator = locator; self.label = label; self.prefix = prefix; self.suffix = suffix
        self.position = position; self.nearNote = nearNote; self.firstReferenceNoteNumber = firstReferenceNoteNumber
    }
}
public struct CSLCitation: Sendable, Equatable {
    public var items: [CSLCitationItem]
    /// Document footnote/endnote number; zero identifies a citation outside notes.
    public var noteIndex: Int
    // Registration-only entries retain selection/numbering without becoming cites.
    var recordsHistory = true
    // Preserve document-wide note ambiguity when contexts format separately.
    var noteHasMultipleCites = false
    public init(items: [CSLCitationItem], noteIndex: Int = 0) { self.items = items; self.noteIndex = noteIndex }
}
public struct CSLFormattedEntry: Sendable, Equatable {
    public let id: String
    public let label: [AdocInline]
    public let body: [AdocInline]
    public let citation: [AdocInline]
    public var parts: [AdocBibliographyPart] = []
    /// The style prints no entry in an unnumbered bibliography. The record is
    /// retained for inspection and inline bibitem lookup, but is not published.
    public var isOmitted = false
    public var diagnostic: CSLBibliographyDiagnostic? = nil
    var publicationForm: CSLFormattedEntry? {
        guard !isOmitted else { return nil }
        guard case .noPrintedForm(let number) = diagnostic else { return self }
        return .init(id:id,label:[],body:[.text("\(number). \(CSLDiagnosticRendering.noPrintedForm)",span:nil)],citation:citation,diagnostic:diagnostic)
    }
}
public struct CSLResult: Sendable, Equatable {
    public let citations: [[AdocInline]]
    public let bibliography: [CSLFormattedEntry]
    /// Aligned with raw citations; diagnostic text belongs to the publication view.
    public var citationDiagnostics: [CSLCitationDiagnostic?] { citations.map(CSLDiagnosticRendering.diagnostic) }
    public var visibleCitations: [[AdocInline]] { citations.map(CSLDiagnosticRendering.citation) }
    public var visibleBibliography: [CSLFormattedEntry] { bibliography.compactMap(\.publicationForm) }
}

extension CSLStyle {
    /// All citations in one category/context are processed together, in document
    /// order. Categories call this separately, so each has independent numbering.
    public func format(items: [CSLItem], citations: [CSLCitation], includeUncited: Bool = false,
                       includeBibliography: Bool = true, linkCitations: Bool = true,
                       destination: @escaping (String) -> String = { $0 }) throws -> CSLResult {
        try formatForSession(items:items,citations:citations,includeUncited:includeUncited,includeBibliography:includeBibliography,linkCitations:linkCitations,destination:destination).result
    }
    func formatForSession(items: [CSLItem], citations: [CSLCitation], includeUncited: Bool,
                          includeBibliography: Bool, linkCitations: Bool,
                          destination: @escaping (String) -> String) throws -> (result:CSLResult, dependencies:[String:[String]]) {
        let displayItems = try preparedItems(items)
        var formatter = CSLFormatter(style:self,items:displayItems,destination:destination,catalog:Dictionary(uniqueKeysWithValues:displayItems.map { ($0.id,$0) }))
        let result = try formatter.format(citations,includeUncited:includeUncited,includeBibliography:includeBibliography,linkCitations:linkCitations)
        var dependencies: [String:[String]] = [:]
        if inputOptions.contains(.historicalFormatting) {
            for id in formatter.numbers.keys {
                var values: [String] = []
                if citationUsesVariable("citation-number") { values.append("number:\(formatter.numbers[id]!)") }
                values += (formatter.expandedNameCounts[id] ?? [:]).map { "names:\($0.key):\($0.value)" }.sorted()
                values += (formatter.expandedGivenForms[id] ?? [:]).map { "given:\($0.key.role):\($0.key.index):\($0.value)" }.sorted()
                values.append("condition:\(formatter.disambiguationLevels[id,default:0])")
                dependencies[id] = values
            }
        }
        return (result,dependencies)
    }
    private func preparedItems(_ items: [CSLItem]) throws -> [CSLItem] {
        guard Set(items.map(\.id)).count == items.count else { throw CSLError("Duplicate CSL item IDs.") }
        let variables = nameParsing == .automatic ? nameVariables : []
        return try items.map { item in
            let annotated = inputOptions.contains(.noteFieldDirectives) ? try CSLNoteFields.project(item) : item
            let dated = try CSLRawDate.project(annotated)
            return variables.isEmpty ? dated : try CSLNameParts.project(dated,variables:variables)
        }
    }
    /// Registry order without rendering citation or bibliography bodies.
    func registrationOrder(items: [CSLItem]) throws -> [String] {
        let displayItems = try preparedItems(items)
        var formatter = CSLFormatter(style:self,items:displayItems,destination:{ $0 },catalog:Dictionary(uniqueKeysWithValues:displayItems.map { ($0.id,$0) }))
        return try formatter.registeredOrder(displayItems.map(\.id))
    }
}

private enum CSLBibliographyNameIdentity: Equatable {
    case names([[[String:CSLValue]]])
    case fallback([AdocInline])

    static func canonicalName(_ source: [String:CSLValue]) -> [String:CSLValue] {
        let parsed = CSLNameParts.parsed(source)
        if let literal = parsed["literal"]?.string { return ["literal":.string(literal)] }
        let parts: Set<String> = ["family","given","suffix","dropping-particle","non-dropping-particle"]
        var identity = parsed.filter { parts.contains($0.key) && $0.value != .string("") }
        if CSLInputFlag.isTrue(parsed["comma-suffix"]), !(parsed["suffix"]?.string ?? "").isEmpty {
            identity["comma-suffix"] = .bool(true)
        }
        if CSLNameParts.staticOrdering(parsed), !CSLNameParts.familyFirst(parsed),
           !(parsed["family"]?.string ?? "").isEmpty, !(parsed["given"]?.string ?? "").isEmpty {
            identity["static-ordering"] = .bool(true)
        }
        // Family-only names are also a common encoding of institutions. Match
        // that exact text against literal names without collapsing personal parts.
        if identity.count == 1, let family = identity["family"]?.string { return ["literal":.string(family)] }
        return identity
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs,rhs) {
        case (.names(let a),.names(let b)): return a.flatMap { $0 } == b.flatMap { $0 }
        case (.fallback(let a),.fallback(let b)): return a == b
        default: return false
        }
    }
}

/// The source and displayed year must both agree before a repeated year is hidden.
private struct CSLCitationYear: Equatable {
    let variable: String
    let value: Int
    let rendered: String
}

private struct CSLBibliographyPiece {
    var display: String?
    var value: CSLFragment
    // Later pieces of one child container do not take its parent's delimiter.
    var continuesContainer = false
}

/// Immutable shared state keeps fragment copies small in recursive rendering.
/// A metadata update installs a new value, never mutates a shared boundary.
private final class CSLQuoteBoundary: Sendable {
    let closing: String?
    let beforePunctuation: String?
    init(closing: String?, beforePunctuation: String?) {
        self.closing = closing; self.beforePunctuation = beforePunctuation
    }
    static func make(closing: String?, beforePunctuation: String?) -> CSLQuoteBoundary? {
        closing == nil && beforePunctuation == nil ? nil : .init(closing:closing,beforePunctuation:beforePunctuation)
    }
}

private struct CSLFragment {
    var nodes: [AdocInline] = []
    // Grapheme offsets protected by input nocase/sup/sub markup. Internal only;
    // output remains ordinary semantic inlines for every renderer.
    var protectedCase: Set<Int> = []
    // Only spaces produced by style affixes/delimiters participate in boundary
    // collision removal. Field text and per-occurrence affixes stay literal.
    var leadingStyleSpace = false
    var trailingStyleSpace = false
    var label: [AdocInline] = []
    // Margin projection retains its own grapheme offsets through outer scopes.
    var labelProtectedCase: Set<Int> = []
    var labelQuoteBoundary: CSLQuoteBoundary?
    var variable = false
    var present = false
    // A computed year-suffix call activates enclosing groups even before a
    // suffix is assigned. Preserve it through otherwise invisible containers.
    var yearSuffixCall = false
    var sortKey: [String]?
    var quoteBoundary: CSLQuoteBoundary?
    var closingQuote: String? {
        get { quoteBoundary?.closing }
        set { quoteBoundary = .make(closing:newValue,beforePunctuation:quoteBeforePunctuation) }
    }
    var quoteBeforePunctuation: String? {
        get { quoteBoundary?.beforePunctuation }
        set { quoteBoundary = .make(closing:closingQuote,beforePunctuation:newValue) }
    }
    // Grapheme offset of the first cased character in a leading term.
    var initialTerm: Int?
    var replacesCitationDelimiter = false
    var replacesFollowingDelimiterPunctuation = false
    // Provenance of visible values; role labels alone do not consume their data.
    var renderedVariables = Set<String>()
    var bibliographyNameIdentity: CSLBibliographyNameIdentity?
    // Visible output of the first names element, independent of occurrence affixes.
    var citationGroupName: String?
    var citationYear: CSLCitationYear?
    var renderedYearSuffix = false
    var citationNumberCalls = 0
    var numericCitationCalls = 0
    var plain: String { nodes.plainText() }
    var empty: Bool { nodes.isEmpty && label.isEmpty }
}

private struct CSLCitationHistory {
    var citedIDs = Set<String>()
    var previous: [CSLCitationItem] = []
    var noteIndex = 0
}

private struct CSLNameExpansion {
    let role: String
    var count: Int
}
private struct CSLGivenSlot: Hashable {
    let role: String
    let index: Int
}
private struct CSLGivenName {
    let slot: CSLGivenSlot
    let signature: String
    let full: String
    let next: Int?
}
private struct CSLAmbiguityItem {
    let conditions: Int
    let names: [CSLNameExpansion]
    var given: [CSLGivenName] = []
}
private typealias CSLAmbiguityGroup = [String:CSLAmbiguityItem]

private struct CSLFormatter {
    // Display planning decorates label/body pieces separately. Keep the
    // inherited inline attributes in one set so both paths retain the scope.
    private static let bibliographyInlineAttributes: Set<String> = ["font-style","font-weight","font-variant","text-decoration","vertical-align","strip-periods","text-case"]
    let style: CSLStyle
    let items: [CSLItem]
    let destination: (String) -> String
    var numbers: [String:Int] = [:]
    var steps = 0
    var quoteDepth = 0
    var sortingNames = false
    // Sort-key overrides outrank local name rules, only while evaluating that macro.
    var sortNameOptions: [String:String] = [:]
    // Per rendering occurrence/key; source lookups in conditions remain unchanged.
    var suppressedVariables = Set<String>()
    var substitutionDepth = 0
    var citationNumberOverride: String?
    var yearSuffixNumbers: [String:Int] = [:]
    var historicalCollapsedGroups = Set<String>()
    var explicitYearSuffix = false
    var yearSuffixConsumed = false
    var yearSuffixOverride: String?
    var probingAmbiguity = false
    var probingBibliographyNames = false
    var probingGlobalGivenNames = false
    var omitFirstCitationName = false
    var omittedFirstCitationName = false
    var firstCitationNameYearConsumed = false
    var firstCitationNameYearOmitted = false
    var omittedCitationYear: CSLCitationYear?
    var citationYearOmitted = false
    var collapsedCitationVariables = Set<String>()
    var includeExpandedBibliographyProbes = false
    // Per original person slot: 1 requires initials, 2 requires full given names.
    var expandedGivenForms: [String:[CSLGivenSlot:Int]] = [:]
    var givenNameCandidates: [String:[CSLGivenName]] = [:]
    var expandedNameCounts: [String:[String:Int]] = [:]
    var nameExpansionCandidates: [String:[CSLNameExpansion]] = [:]
    var probingSubsequentCitation = false
    var probingNoteReferences = false
    var ambiguityHasMainTextCitations = false
    var disambiguationLevels: [String:Int] = [:]
    var disambiguationConditionsSeen: [String:Int] = [:]
    var disambiguationConditionCursor = 0
    var renderingBibliography = false
    var ignoringBibliographyDisplay = false
    var bibliographyNameDepth = 0
    var sawBibliographyNames = false
    var plannedBibliographyNames = false
    var replacedBibliographyNames = false
    var previousBibliographyNames: CSLBibliographyNameIdentity?
    var currentBibliographyNames: CSLBibliographyNameIdentity?
    var bibliographyConsumedVariables = Set<String>()
    var textHistory = CSLCitationHistory()
    var noteHistory = CSLCitationHistory()
    var subsequentCitation = false
    var citationPositions: Set<String> = []
    var lastCitedNote: [String:Int] = [:]
    var citesPerNote: [Int:Int] = [:]
    var firstCitedNote: [String:Int] = [:]
    var firstReferenceNoteNumber: Int?
    var particleDemotion: String { style.root["demote-non-dropping-particle"] ?? "display-and-sort" }
    let catalog: [String:CSLItem]

    func nameDefaults(_ container: CSLNode) -> [String:String] {
        func canonical(_ attributes: [String:String]) -> [String:String] {
            var result = attributes
            if let value = result.removeValue(forKey:"name-form") { result["form"] = value }
            if let value = result.removeValue(forKey:"name-delimiter") { result["delimiter"] = value }
            return result
        }
        return canonical(style.root.attributes.filter { CSLStyle.inheritedNameOptions.contains($0.key) })
            .merging(canonical(container.attributes),uniquingKeysWith: { _,new in new })
    }
    mutating func format(_ citations: [CSLCitation], includeUncited: Bool, includeBibliography: Bool, linkCitations: Bool) throws -> CSLResult {
        guard Set(items.map(\.id)).count == items.count else { throw CSLError("Duplicate CSL item IDs.") }
        // Use a derived occurrence view so locator output, conditions and
        // history agree without rewriting caller-owned citation metadata.
        let citations = citations.map { citation in
            var normalized = citation
            normalized.items = citation.items.map { item in
                var normalized = item
                if item.label == "sub verbo" { normalized.label = "sub-verbo" }
                if let raw = item.locator {
                    let locator = raw.trimmingCharacters(in:.whitespacesAndNewlines)
                    normalized.locator = locator.isEmpty ? nil : locator
                }
                return normalized
            }
            return normalized
        }
        ambiguityHasMainTextCitations = citations.contains { $0.recordsHistory && $0.noteIndex == 0 }
        let lookup = catalog
        explicitYearSuffix = style.explicitlyRendersYearSuffix(in:style.citation) || style.explicitlyRendersYearSuffix(in:style.bibliography)
        var order: [String] = [], seen = Set<String>()
        for citation in citations {
            guard citation.noteIndex >= 0 else { throw CSLError("CSL noteIndex must be nonnegative.") }
            guard !citation.items.isEmpty else { throw CSLError("Empty CSL citation cluster.") }
            if citation.recordsHistory, citation.noteIndex > 0 {
                citesPerNote[citation.noteIndex,default:0] += citation.items.count
                if citation.noteHasMultipleCites { citesPerNote[citation.noteIndex] = max(2,citesPerNote[citation.noteIndex]!) }
            }
            for item in citation.items {
                guard lookup[item.id] != nil else { throw CSLError("Unknown CSL reference \(item.id).") }
                if let number = item.firstReferenceNoteNumber, number <= 0 {
                    throw CSLError("CSL firstReferenceNoteNumber must be positive.")
                }
                if item.position == .first, item.nearNote == true {
                    throw CSLError("CSL first position cannot also be near-note.")
                }
                if seen.insert(item.id).inserted { order.append(item.id) }
                if citation.recordsHistory, citation.noteIndex > 0 {
                    firstCitedNote[item.id] = min(firstCitedNote[item.id] ?? citation.noteIndex,citation.noteIndex)
                }
            }
        }
        if includeUncited { order += items.map(\.id).filter { seen.insert($0).inserted } }
        order = try registeredOrder(order)
        try disambiguate(order)
        var rendered: [[AdocInline]] = []
        for citation in citations { rendered.append(publication(try renderCitation(citation.items,linked:includeBibliography && linkCitations && style.hasBibliography,recordHistory:citation.recordsHistory,noteIndex:citation.noteIndex))) }
        guard includeBibliography, let bibliography = style.bibliography else { return .init(citations:rendered,bibliography:[]) }
        let layout = bibliography.child("layout")!
        var entries: [CSLFormattedEntry] = []
        let blockNodes = try style.bibliographyBlockNodes()
        let numbered = style.rendersCitationNumbers()
        for id in order {
            disambiguationConditionCursor = 0
            yearSuffixConsumed = false
            renderingBibliography = bibliography["subsequent-author-substitute"] != nil
            sawBibliographyNames = false; plannedBibliographyNames = false
            replacedBibliographyNames = false; currentBibliographyNames = nil
            bibliographyConsumedVariables = []
            suppressedVariables = []; substitutionDepth = 0
            let item = CSLCitationItem(id:id)
            var value: CSLFragment
            var parts: [AdocBibliographyPart] = []
            if let nodes = blockNodes {
                parts = try bibliographyParts(nodes,layout:layout,item:item,options:nameDefaults(bibliography))
                value = .init(nodes:parts.enumerated().flatMap { index, part in
                    (index == 0 ? [] : [AdocInline.text("\n",span:nil)]) + part.label +
                    (part.label.isEmpty ? [] : [.text(" ",span:nil)]) + part.body
                })
            } else if bibliography["second-field-align"] != nil {
                guard let first = layout.children.first else { throw CSLError("CSL second-field-align needs a first field.") }
                let label = try render(first,item:item,options:nameDefaults(bibliography)).nodes
                value = try children(Array(layout.children.dropFirst()),item:item,options:nameDefaults(bibliography))
                value.label = label
                value = try decorated(value,node:layout,item:item)
            } else { value = try render(layout,item:item,options:nameDefaults(bibliography)) }
            let empty = value.plain.isEmpty && value.label.plainText().isEmpty
            let omitted = !numbered && empty
            if style.inputOptions.contains(.historicalFormatting), bibliography["second-field-align"] != nil {
                let end = value.plain.count
                let trimmed = value.plain.reversed().prefix(while:{ $0 == " " }).count
                if trimmed > 0 { splice((end-trimmed)..<end,with:"",in:&value) }
            }
            previousBibliographyNames = currentBibliographyNames
            renderingBibliography = false
            for index in parts.indices {
                parts[index].label = publication(parts[index].label)
                parts[index].body = publication(parts[index].body)
            }
            entries.append(.init(id:id,label:publication(value.label),body:publication(value.nodes),citation:publication(try renderCitation([item],linked:false)),parts:parts,isOmitted:omitted,diagnostic:numbered && empty ? .noPrintedForm(citationNumber:numbers[id]!) : nil))
        }
        let omittedTargets: Set<String> = linkCitations ? Set(entries.filter(\.isOmitted).map { destination($0.id) }) : []
        if !omittedTargets.isEmpty {
            let walk = CSLDocumentWalk(inline: { _,_,_,_ in nil },macro: { _ in nil },reference: { target,children,_ in
                omittedTargets.contains(target.raw) ? children : nil
            })
            rendered = try rendered.map { try walk.nodes($0) }
        }
        return .init(citations:rendered,bibliography:entries)
    }
    func publication(_ nodes: [AdocInline]) -> [AdocInline] {
        CSLUnicodeSuperscripts.publication(nodes,historical:style.inputOptions.contains(.historicalFormatting))
    }
    mutating func registeredOrder(_ ids: [String]) throws -> [String] {
        numbers = Dictionary(uniqueKeysWithValues:ids.enumerated().map { ($0.element,$0.offset+1) })
        let order = try sorted(ids.map { .init(id:$0) },by:style.bibliography?.child("sort"),options:style.bibliography.map(nameDefaults) ?? [:]).map(\.id)
        numbers = Dictionary(uniqueKeysWithValues:order.enumerated().map { ($0.element,$0.offset+1) })
        return order
    }

    /// Keep block boundaries outside recursive inline rendering. Each displayed
    /// field still uses the normal formatter and repeated-name state exactly once.
    mutating func bibliographyParts(_ nodes: [CSLBibliographyLayoutNode], layout: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> [AdocBibliographyPart] {
        let depth = quoteDepth
        defer { quoteDepth = depth }
        if layout["quotes"] == "true" { quoteDepth += 1 }
        var parts: [AdocBibliographyPart] = [], values: [CSLFragment] = [], pending = CSLFragment()
        var pendingExplicitDisplay = false
        var pendingAlignedRow = false
        var awaitingAlignedBody = style.bibliography?["second-field-align"] != nil
        func flush() {
            if !pending.nodes.isEmpty || !pending.label.isEmpty {
                let labelOnly = pending.nodes.isEmpty
                parts.append(.init(label:labelOnly ? [] : pending.label,
                                   body:labelOnly ? pending.label : pending.nodes,
                                   fullWidth:labelOnly || pending.label.isEmpty,
                                   display:pendingAlignedRow ? .row : !pendingExplicitDisplay && pending.label.isEmpty ? .flow : nil))
                values.append(labelOnly ? bibliographyLabel(pending) : pending)
                awaitingAlignedBody = false
            }
            pending = .init()
            pendingExplicitDisplay = false
            pendingAlignedRow = false
        }
        for piece in try bibliographyPieces(nodes,item:item,options:options) {
            var value = piece.value
            if awaitingAlignedBody, piece.display == "block", pending.plain.isEmpty {
                // A displayed first body is the second field, rather than a
                // new full-width paragraph that strands its automatic label.
                if !value.plain.isEmpty {
                    pending = join([pending,value],delimiter:"")
                    pendingExplicitDisplay = true
                    pendingAlignedRow = true
                    flush()
                }
                continue
            }
            if piece.display == "block" || piece.display == "indent" { flush() }
            if piece.display == "left-margin", parts.isEmpty, pending.empty,
               value.leadingStyleSpace, value.label.plainText().first == " " {
                // An omitted heading leaves this row at the entry boundary.
                // Remove only the tracked style space, never source whitespace.
                value.label = CSLInlineBoundary.slice(1..<value.label.plainText().count,in:value.label)
                value.labelProtectedCase = Set(value.labelProtectedCase.filter { $0 > 0 }.map { $0-1 })
                value.leadingStyleSpace = false
            }
            if piece.display == "block" || piece.display == "indent" {
                if !value.empty { parts.append(.init(body:value.nodes,fullWidth:true,indented:piece.display == "indent")); values.append(value) }
            } else {
                if piece.display != nil, !value.plain.isEmpty || !value.label.plainText().isEmpty { pendingExplicitDisplay = true }
                pending = join([pending,value],delimiter:piece.continuesContainer ? "" : layout["delimiter"] ?? "")
                if !pending.plain.isEmpty {
                    if awaitingAlignedBody { pendingAlignedRow = true }
                    awaitingAlignedBody = false
                }
                if piece.display == "right-inline" { flush() }
            }
        }
        quoteDepth = depth
        flush()
        let wordForm = layout["text-case"].flatMap(CSLWordCase.Form.init(rawValue:))
        if let wordForm, !values.isEmpty {
            if let prefix = layout["prefix"] { prependBibliographyBoundary(prefix,to:&values[0]) }
            if let suffix = layout["suffix"] { appendBibliographyBoundary(suffix,to:&values[values.count-1]) }
            let pieces = values.indices.map { CSLBibliographyPiece(display:parts[$0].fullWidth ? "block" : "right-inline",value:values[$0]) }
            values = bibliographyWordCase(pieces,form:wordForm,stripPeriods:layout["strip-periods"] == "true",item:item).map(\.value)
            for index in parts.indices { parts[index].label = values[index].label }
        }
        for index in parts.indices {
            var attributes = layout.attributes
            attributes.removeValue(forKey:"delimiter")
            attributes.removeValue(forKey:"quotes")
            if wordForm != nil {
                for key in ["text-case","strip-periods","prefix","suffix"] { attributes.removeValue(forKey:key) }
            }
            if index != parts.startIndex { attributes.removeValue(forKey:"prefix") }
            if index != parts.index(before:parts.endIndex) { attributes.removeValue(forKey:"suffix") }
            var labelStyles = attributes.filter { Self.bibliographyInlineAttributes.contains($0.key) }
            if !parts[index].label.isEmpty, let prefix = attributes.removeValue(forKey:"prefix") {
                // A margin label is the entry's first visible text.
                // Layout affixes participate in its font and period scope.
                labelStyles["prefix"] = prefix
            }
            var decoratedBody = try decorated(values[index],node:.init(name:"layout",attributes:attributes),item:item)
            parts[index].body = decoratedBody.nodes
            if !parts[index].label.isEmpty {
                let label = try decorated(bibliographyLabel(values[index]),node:.init(name:"layout",attributes:labelStyles),item:item)
                storeBibliographyLabel(label,in:&decoratedBody)
                parts[index].label = label.nodes
            }
            if layout["strip-periods"] == "true" {
                if parts[index].body.plainText().isEmpty { parts[index].body = [] }
                if parts[index].label.plainText().isEmpty { parts[index].label = [] }
                if parts[index].body.isEmpty {
                    parts[index].body = parts[index].label
                    parts[index].label = []
                    decoratedBody = bibliographyLabel(decoratedBody)
                }
                if parts[index].label.isEmpty { parts[index].fullWidth = true }
            }
            decoratedBody.nodes = parts[index].body
            decoratedBody.label = parts[index].label
            values[index] = decoratedBody
        }
        if layout["quotes"] == "true" {
            var pieces = values.map { CSLBibliographyPiece(value:$0) }
            try bibliographyQuote(&pieces,depth:depth)
            for index in parts.indices {
                parts[index].body = pieces[index].value.nodes
                parts[index].label = pieces[index].value.label
            }
        }
        if layout["strip-periods"] == "true" { parts.removeAll { $0.body.isEmpty && $0.label.isEmpty } }
        return parts
    }
    /// Evaluate only selected branches, finishing each scope after its children.
    /// Explicit tasks avoid accumulating renderer frames for deep macro chains.
    mutating func bibliographyPieces(_ plans: [CSLBibliographyLayoutNode], item: CSLCitationItem, options: [String:String]) throws -> [CSLBibliographyPiece] {
        let previousDepth = quoteDepth
        defer { quoteDepth = previousDepth }
        enum Task {
            case visit(CSLBibliographyLayoutNode)
            case finish(CSLNode, Set<String>, Int, Int)
        }
        var tasks = plans.reversed().map { Task.visit($0) }
        var result: [CSLBibliographyPiece] = []
        while let task = tasks.popLast() {
            switch task {
            case .visit(.field(let node)):
                result.append(.init(display:node["display"],value:try render(node,item:item,options:options)))
            case .visit(.conditional(let node,let branches)):
                steps += 1
                guard steps < 1_000_000 else { throw CSLError("CSL formatting evaluation limit exceeded.") }
                tasks.append(.finish(node,suppressedVariables,result.count,quoteDepth))
                if node["quotes"] == "true" { quoteDepth += 1 }
                for (branch,children) in branches {
                    if branch.name == "else" || matches(branch,item:item) {
                        tasks += children.reversed().map { .visit($0) }
                        break
                    }
                }
            case .visit(.container(let node,let children)):
                steps += 1
                guard steps < 1_000_000 else { throw CSLError("CSL formatting evaluation limit exceeded.") }
                tasks.append(.finish(node,suppressedVariables,result.count,quoteDepth))
                if node["quotes"] == "true" { quoteDepth += 1 }
                tasks += children.reversed().map { .visit($0) }
            case .finish(let node,let previousSuppression,let start,let depth):
                quoteDepth = depth
                let pieces = try bibliographyContainer(Array(result[start...]),node:node,item:item,previousSuppression:previousSuppression)
                result.replaceSubrange(start...,with:pieces)
            }
        }
        return result
    }
    mutating func bibliographyContainer(_ input: [CSLBibliographyPiece], node: CSLNode, item: CSLCitationItem, previousSuppression: Set<String>) throws -> [CSLBibliographyPiece] {
        var pieces = input
        var summary = join(pieces.map(\.value),delimiter:"")
        if node.name == "group" || node.name == "macro" {
            let visible = !summary.empty
            if (summary.variable && !summary.present) || !visible {
                summary = .init(variable:summary.variable,present:summary.yearSuffixCall,yearSuffixCall:summary.yearSuffixCall)
            } else { summary.variable = true; summary.present = true }
        }
        // Use normal scope cleanup without decorating the aggregate a
        // second time or losing the individual display boundaries.
        let scope = CSLNode(name:node.name,attributes:[:])
        summary = try finishRender(summary,node:scope,depth:quoteDepth,item:item,previousSuppression:previousSuppression)
        guard !summary.empty else {
            return [.init(value:summary)]
        }
        var visible = pieces.indices.filter { !pieces[$0].value.empty }
        if let delimiter = node["delimiter"], !delimiter.isEmpty {
            // A child container is one output unit for its parent's
            // delimiter. Internal boundaries already have their scope.
            var previous: Int?
            for index in visible {
                if !pieces[index].continuesContainer, let previous {
                    appendBibliographyBoundary(delimiter,to:&pieces[previous].value)
                }
                previous = index
            }
        }
        var attributes = node.attributes.filter { Self.bibliographyInlineAttributes.contains($0.key) }
        if let wordForm = node["text-case"].flatMap(CSLWordCase.Form.init(rawValue:)) {
            pieces = bibliographyWordCase(pieces,form:wordForm,stripPeriods:node["strip-periods"] == "true",item:item)
            attributes.removeValue(forKey:"text-case")
            attributes.removeValue(forKey:"strip-periods")
        }
        for index in visible {
            if !pieces[index].value.plain.isEmpty {
                pieces[index].value = try decorated(pieces[index].value,node:.init(name:"group",attributes:attributes),item:item)
            }
            if !pieces[index].value.label.isEmpty {
                let label = try decorated(bibliographyLabel(pieces[index].value),node:.init(name:"group",attributes:attributes),item:item)
                storeBibliographyLabel(label,in:&pieces[index].value)
            }
        }
        if node["strip-periods"] == "true" {
            // Stripping can erase a field entirely. Keep its presence flags,
            // but discard invisible spans and move affixes to visible fields.
            for index in visible {
                if pieces[index].value.plain.isEmpty {
                    pieces[index].value.nodes = []
                    pieces[index].value.protectedCase = []
                }
                if pieces[index].value.label.plainText().isEmpty { storeBibliographyLabel(.init(),in:&pieces[index].value) }
            }
            visible = pieces.indices.filter { !pieces[$0].value.empty }
            if visible.isEmpty {
                summary.nodes = []; summary.protectedCase = []; storeBibliographyLabel(.init(),in:&summary)
                summary = try finishRender(summary,node:scope,depth:quoteDepth,item:item,previousSuppression:previousSuppression)
                return [.init(value:summary)]
            }
        }
        if node["quotes"] == "true" { try bibliographyQuote(&pieces,depth:quoteDepth) }
        if let first = visible.first {
            if let prefix = node["prefix"], !prefix.isEmpty { prependBibliographyBoundary(prefix,to:&pieces[first].value) }
            pieces[first].value.variable = summary.variable
            pieces[first].value.present = summary.present
            pieces[first].value.yearSuffixCall = summary.yearSuffixCall
        }
        if let last = visible.last, let suffix = node["suffix"], !suffix.isEmpty {
            appendBibliographyBoundary(suffix,to:&pieces[last].value)
        }
        for index in pieces.indices { pieces[index].continuesContainer = index != visible.first }
        return pieces
    }
    func bibliographyLabel(_ value: CSLFragment) -> CSLFragment {
        .init(nodes:value.label,protectedCase:value.labelProtectedCase,
              leadingStyleSpace:value.nodes.isEmpty && value.leadingStyleSpace,
              trailingStyleSpace:value.nodes.isEmpty && value.trailingStyleSpace,
              quoteBoundary:value.labelQuoteBoundary)
    }
    func storeBibliographyLabel(_ label: CSLFragment, in value: inout CSLFragment) {
        value.label = label.nodes
        value.labelProtectedCase = label.protectedCase
        value.labelQuoteBoundary = label.quoteBoundary
        if value.nodes.isEmpty {
            value.leadingStyleSpace = label.leadingStyleSpace
            value.trailingStyleSpace = label.trailingStyleSpace
        }
    }
    func bibliographyQuote(_ pieces: inout [CSLBibliographyPiece], depth: Int) throws {
        let visible = pieces.indices.filter { !pieces[$0].value.plain.isEmpty || !pieces[$0].value.label.plainText().isEmpty }
        guard let first = visible.first, let last = visible.last else { return }
        let inner = depth % 2 == 1
        let open = try term(inner ? "open-inner-quote" : "open-quote")
        let close = try term(inner ? "close-inner-quote" : "close-quote")
        if !pieces[first].value.label.plainText().isEmpty {
            var label = bibliographyLabel(pieces[first].value)
            prependQuote(open,to:&label)
            storeBibliographyLabel(label,in:&pieces[first].value)
        } else { prependQuote(open,to:&pieces[first].value) }
        if pieces[last].value.plain.isEmpty {
            var label = bibliographyLabel(pieces[last].value)
            appendQuote(close,to:&label)
            storeBibliographyLabel(label,in:&pieces[last].value)
        } else { appendQuote(close,to:&pieces[last].value) }
    }
    /// Word decisions span the enclosing scope; display boundaries separate
    /// words without inserting any text into the published semantic regions.
    func bibliographyWordCase(_ input: [CSLBibliographyPiece], form: CSLWordCase.Form, stripPeriods: Bool, item: CSLCitationItem) -> [CSLBibliographyPiece] {
        var regions: [CSLCaseRegion] = [], locations: [(Int,Bool)] = []
        var boundary = false, labelPending = false
        for (index,piece) in input.enumerated() {
            if piece.display == "block" || piece.display == "indent" { boundary = true; labelPending = false }
            if !piece.value.label.plainText().isEmpty {
                regions.append(.init(nodes:piece.value.label,protectedCase:piece.value.labelProtectedCase,separator:boundary ? "\n" : ""))
                locations.append((index,true))
                boundary = false; labelPending = true
            }
            if !piece.value.plain.isEmpty {
                regions.append(.init(nodes:piece.value.nodes,protectedCase:piece.value.protectedCase,separator:boundary ? "\n" : labelPending ? " " : ""))
                locations.append((index,false))
                boundary = false; labelPending = false
            }
            if piece.display == "block" || piece.display == "indent" || piece.display == "right-inline" { boundary = true; labelPending = false }
        }
        let language = catalog[item.id]?["language"]?.string
        let enabled = form != .title || CSLWordCase.isEnglish(language:language,defaultLocale:style.root["default-locale"])
        let locale = Locale(identifier:language.flatMap { $0.isEmpty ? nil : $0 } ?? style.locale)
        let converted = CSLDisplayCase.apply(regions,form:enabled ? form : nil,stripPeriods:stripPeriods,locale:locale)
        var result = input
        for (region,location) in zip(converted,locations) {
            let (index,label) = location
            if label {
                result[index].value.label = region.nodes
                result[index].value.labelProtectedCase = region.protectedCase
            } else {
                result[index].value.nodes = region.nodes
                result[index].value.protectedCase = region.protectedCase
            }
            result[index].value.initialTerm = nil
        }
        return result
    }
    func prependBibliographyBoundary(_ prefix: String, to value: inout CSLFragment) {
        if !value.label.isEmpty {
            var label = bibliographyLabel(value)
            prependStyleAffix(prefix,to:&label)
            storeBibliographyLabel(label,in:&value)
        } else { prependStyleAffix(prefix,to:&value) }
    }
    func appendBibliographyBoundary(_ suffix: String, to value: inout CSLFragment) {
        if value.plain.isEmpty && !value.label.isEmpty {
            var label = bibliographyLabel(value)
            append(suffix,to:&label)
            storeBibliographyLabel(label,in:&value)
        } else { append(suffix,to:&value) }
    }
    // Probe first and generic subsequent forms without occurrence affixes,
    // locators or history changes. Note probes retain real first-note references.
    // Name lists use their most restrictive first/subsequent et-al settings;
    // a shorter later list can require suffixes on the first cite as well.
    // All probes remain suffix-free, including uncited bibliography entries.
    mutating func disambiguate(_ order: [String]) throws {
        let conditional = style.citationUsesDisambiguation()
        let suffixes = style.citation["disambiguate-add-year-suffix"] == "true"
        let addNames = style.citation["disambiguate-add-names"] == "true"
        let addGiven = style.citation["disambiguate-add-givenname"] == "true"
        guard (conditional || suffixes || addNames || addGiven), !order.isEmpty else { return }
        probingAmbiguity = true
        defer { probingAmbiguity = false }
        var groups = try ambiguityGroups(order)
        if addGiven { groups = try expandGivenNames(order,groups:groups) }
        if addNames { groups = try expandNames(order,groups:groups) }
        if (!expandedNameCounts.isEmpty || !expandedGivenForms.isEmpty), style.bibliography != nil {
            includeExpandedBibliographyProbes = true
            groups = try ambiguityGroups(order)
            if addGiven { groups = try expandGivenNames(order,groups:groups) }
            if addNames { _ = try expandNames(order,groups:groups) }
            includeExpandedBibliographyProbes = false
            groups = try ambiguityGroups(order)
        }
        if conditional {
            // Activate one more encountered condition for each still-ambiguous
            // item. Resolved items retain their minimal expansion. Re-probe the
            // whole selection because added text can collide with another cite.
            while true {
                var changed = false
                var advancing = Set<String>()
                for group in groups {
                    for (id,probe) in group where disambiguationLevels[id,default:0] < probe.conditions {
                        advancing.insert(id)
                    }
                }
                for id in advancing {
                    disambiguationLevels[id,default:0] += 1
                    changed = true
                }
                guard changed else { break }
                groups = try ambiguityGroups(order)
                if style.inputOptions.contains(.historicalFormatting) {
                    // The historical processor retries higher-priority name
                    // disambiguation after a conditional exposes new names.
                    // Those speculative additions decide whether another
                    // condition is necessary, but do not alter printed names.
                    let names = expandedNameCounts, given = expandedGivenForms
                    if addGiven { groups = try expandGivenNames(order,groups:groups) }
                    if addNames { groups = try expandNames(order,groups:groups) }
                    expandedNameCounts = names; expandedGivenForms = given
                }
            }
        }
        if suffixes { assignYearSuffixes(order,groups:groups) }
    }
    func citationProbeModes(includingSubsequentNames: Bool = false) -> [(subsequent: Bool, notes: Bool)] {
        var modes = [(subsequent:false,notes:false)]
        if style.citationUsesPosition() || (includingSubsequentNames && style.citationUsesSubsequentNames()) {
            modes.append((subsequent:true,notes:style.citationClass == .note))
            // Main-text citations in note styles have no note back-reference.
            if style.citationClass == .note && ambiguityHasMainTextCitations {
                modes.append((subsequent:true,notes:false))
            }
        }
        return modes
    }
    mutating func ambiguityGroups(_ order: [String]) throws -> [CSLAmbiguityGroup] {
        let previousSubsequent = probingSubsequentCitation, previousNotes = probingNoteReferences
        defer { probingSubsequentCitation = previousSubsequent; probingNoteReferences = previousNotes }
        var result: [CSLAmbiguityGroup] = []
        for mode in citationProbeModes() {
            probingSubsequentCitation = mode.subsequent; probingNoteReferences = mode.notes
            disambiguationConditionsSeen = [:]
            nameExpansionCandidates = [:]; givenNameCandidates = [:]
            var groups: [String:CSLAmbiguityGroup] = [:]
            for id in order {
                let key = try renderCitation([.init(id:id)],linked:false).plainText()
                if !key.isEmpty { groups[key,default:[:]][id] = .init(conditions:disambiguationConditionsSeen[id,default:0],names:nameExpansionCandidates[id] ?? [],given:givenNameCandidates[id] ?? []) }
            }
            result += groups.values.filter { $0.count > 1 }
        }
        if includeExpandedBibliographyProbes, let bibliography = style.bibliography {
            var groups: [String:CSLAmbiguityGroup] = [:]
            for id in order {
                // A value copy isolates bibliography state and repeat markers
                // from citation probes; the evaluation budget still accumulates.
                var probe = self
                probe.probingBibliographyNames = true
                probe.renderingBibliography = false
                probe.subsequentCitation = false; probe.citationPositions = []
                probe.firstReferenceNoteNumber = nil; probe.disambiguationConditionCursor = 0
                probe.suppressedVariables = []; probe.substitutionDepth = 0
                probe.nameExpansionCandidates = [:]; probe.givenNameCandidates = [:]
                let value = try probe.render(bibliography.child("layout")!,item:.init(id:id),options:nameDefaults(bibliography))
                steps = probe.steps
                let key = value.label.plainText()+value.plain
                if !key.isEmpty { groups[key,default:[:]][id] = .init(conditions:0,names:probe.nameExpansionCandidates[id] ?? [],given:probe.givenNameCandidates[id] ?? []) }
            }
            result += groups.values.filter { $0.count > 1 && $0.keys.contains { expandedNameCounts[$0] != nil || expandedGivenForms[$0] != nil } }
        }
        return result
    }
    func distinguished(_ before: [CSLAmbiguityGroup], _ after: [CSLAmbiguityGroup]) -> Set<String> {
        let afterMembers = after.map { Set($0.keys) }
        var memberships: [String:[Int]] = [:]
        for (index,members) in afterMembers.enumerated() {
            for id in members { memberships[id,default:[]].append(index) }
        }
        var result = Set<String>()
        for group in before {
            let members = Set(group.keys)
            // Items with the same post-probe memberships lose exactly the
            // same peers from this group. Cache that decision rather than
            // materializing a quadratic table of item-to-item peers.
            var changed: [[Int]:Bool] = [:]
            for id in members {
                let signature = memberships[id] ?? []
                if changed[signature] == nil {
                    let covered = signature.reduce(into:Set<String>()) { $0.formUnion(afterMembers[$1]) }
                    changed[signature] = !members.isSubset(of:covered)
                }
                if changed[signature] == true { result.insert(id) }
            }
        }
        return result
    }

    mutating func expandGivenNames(_ order: [String], groups initial: [CSLAmbiguityGroup]) throws -> [CSLAmbiguityGroup] {
        var initial = initial
        if (style.citation["givenname-disambiguation-rule"] ?? "by-cite") != "by-cite" {
            try expandGlobalGivenNames(order)
            initial = try ambiguityGroups(order)
            // Bibliography entry collisions can require extra detail beyond
            // the globally distinguishing forms used in citations.
            if !includeExpandedBibliographyProbes { return initial }
        }
        var groups = initial, committed = expandedGivenForms
        while true {
            var advancing: [String:CSLGivenName] = [:]
            for group in groups {
                for (id,probe) in group where advancing[id] == nil {
                    advancing[id] = probe.given.first { candidate in
                        candidate.next != nil && group.contains { otherID,other in
                            otherID != id && other.given.contains {
                                $0.signature == candidate.signature && $0.full != candidate.full
                            }
                        }
                    }
                }
            }
            guard !advancing.isEmpty else { break }
            let before = groups
            for (id,candidate) in advancing { expandedGivenForms[id,default:[:]][candidate.slot] = candidate.next! }
            groups = try ambiguityGroups(order)
            for id in distinguished(before,groups) { committed[id] = expandedGivenForms[id] }
        }
        expandedGivenForms = committed
        return try ambiguityGroups(order)
    }
    /// Global rules compare individual names even when the complete cites differ.
    /// Keep encounter order stable across trials so repeated roles/macros and
    /// first/subsequent forms remain separate occurrences of the same source slot.
    mutating func globalGivenNames(_ order: [String]) throws -> [(id: String, name: CSLGivenName)] {
        let previousSubsequent = probingSubsequentCitation, previousNotes = probingNoteReferences
        let previousGlobal = probingGlobalGivenNames
        probingGlobalGivenNames = true
        defer { probingSubsequentCitation = previousSubsequent; probingNoteReferences = previousNotes; probingGlobalGivenNames = previousGlobal }
        let primary = style.citation["givenname-disambiguation-rule"]?.hasPrefix("primary-name") == true
        var result: [(id: String, name: CSLGivenName)] = []
        for mode in citationProbeModes(includingSubsequentNames:true) {
            probingSubsequentCitation = mode.subsequent; probingNoteReferences = mode.notes
            for id in order {
                givenNameCandidates = [:]
                _ = try renderCitation([.init(id:id)],linked:false)
                let names = givenNameCandidates[id] ?? []
                result += (primary ? Array(names.prefix(1)) : names).map { (id:id,name:$0) }
            }
        }
        return result
    }
    mutating func expandGlobalGivenNames(_ order: [String]) throws {
        var probes = try globalGivenNames(order), committed = expandedGivenForms
        while true {
            let groups = Dictionary(grouping:probes.indices,by:{ probes[$0].name.signature })
            let ambiguous = groups.values.filter { Set($0.map { probes[$0].name.full }).count > 1 }
            var advancing = false
            for group in ambiguous {
                for index in group {
                    let probe = probes[index]
                    if let next = probe.name.next {
                        let current = expandedGivenForms[probe.id]?[probe.name.slot] ?? 0
                        expandedGivenForms[probe.id,default:[:]][probe.name.slot] = max(current,next)
                        advancing = true
                    }
                }
            }
            guard advancing else { break }
            let after = try globalGivenNames(order)
            // Expansion changes name detail, never the number of rendered people.
            // Retain trials that separate at least one distinct source identity;
            // entirely unsuccessful trials return to the original abbreviation.
            for group in ambiguous {
                let identities = Set(group.map { probes[$0].name.full })
                let afterGroups = Dictionary(grouping:group,by:{ after[$0].name.signature })
                for members in afterGroups.values where Set(members.map { after[$0].name.full }) != identities {
                    for index in members {
                        let probe = after[index]
                        if let level = expandedGivenForms[probe.id]?[probe.name.slot] {
                            committed[probe.id,default:[:]][probe.name.slot] = level
                        }
                    }
                }
            }
            probes = after
        }
        expandedGivenForms = committed
    }
    mutating func expandNames(_ order: [String], groups initial: [CSLAmbiguityGroup]) throws -> [CSLAmbiguityGroup] {
        var groups = initial, committed = expandedNameCounts
        var attemptedRoles = Set<String>()
        while true {
            var role: String?
            for id in order {
                for group in groups {
                    if let candidate = group[id]?.names.first(where:{ !attemptedRoles.contains($0.role) }) {
                        role = candidate.role; break
                    }
                }
                if role != nil { break }
            }
            guard let role else { break }
            attemptedRoles.insert(role)
            while true {
                var advancing: [String:CSLNameExpansion] = [:]
                for group in groups {
                    for (id,probe) in group where advancing[id] == nil {
                        if let candidate = probe.names.first(where:{ $0.role == role }) { advancing[id] = candidate }
                    }
                }
                guard !advancing.isEmpty else { break }
                let before = groups
                for (id,candidate) in advancing { expandedNameCounts[id,default:[:]][role] = candidate.count }
                groups = try ambiguityGroups(order)
                if style.citation["disambiguate-add-givenname"] == "true" { groups = try expandGivenNames(order,groups:groups) }
                for id in distinguished(before,groups) { committed[id] = expandedNameCounts[id] }
            }
            // Discard unsuccessful additions before trying another role, or
            // falling through to conditional text and year suffixes.
            expandedNameCounts = committed
            groups = try ambiguityGroups(order)
        }
        return groups
    }
    mutating func assignYearSuffixes(_ order: [String], groups: [CSLAmbiguityGroup]) {
        guard !groups.isEmpty else { return }
        // Overlapping groups across positions must share one suffix sequence:
        // a/b may collide in the first form while b/c collide subsequently.
        var parents = Dictionary(uniqueKeysWithValues:order.map { ($0,$0) })
        func root(_ id: String) -> String {
            var current = id, path: [String] = []
            while let next = parents[current], next != current { path.append(current); current = next }
            for member in path { parents[member] = current }
            return current
        }
        for group in groups {
            guard let first = group.keys.first else { continue }
            let representative = root(first)
            for id in group.keys {
                let member = root(id)
                parents[member] = representative
            }
        }
        var components: [String:[String]] = [:]
        for id in order { components[root(id),default:[]].append(id) }
        for component in components.values where component.count > 1 {
            for (index,id) in component.enumerated() { yearSuffixNumbers[id] = index }
        }
    }
    func yearSuffix(_ id: String) -> String { yearSuffixNumbers[id].map { yearSuffixOverride ?? CSLYearSuffix.label($0) } ?? "" }
    func citationLabelSortKey(_ id: String) -> [String] {
        [CSLInputMarkup.plain(CSLCitationLabel.base(catalog[id]!)),yearSuffixNumbers[id].map { String($0+1) } ?? ""]
    }
    mutating func appendImplicitYearSuffix(to value: inout CSLFragment, item: CSLCitationItem) {
        guard !sortingNames, !explicitYearSuffix, !yearSuffixConsumed,
              !value.plain.isEmpty, yearSuffixNumbers[item.id] != nil else { return }
        value.nodes += [.text(yearSuffix(item.id),span:nil)]
        value.renderedYearSuffix = true
        yearSuffixConsumed = true
    }
    mutating func sorted(_ items: [CSLCitationItem], by sort: CSLNode?, options: [String:String] = [:]) throws -> [CSLCitationItem] {
        try sortedIndices(items,by:sort,options:options).map { items[$0] }
    }
    mutating func sortedIndices(_ items: [CSLCitationItem], by sort: CSLNode?, options: [String:String], firstReferenceNotes: [Int?]? = nil) throws -> [Int] {
        guard let sort else { return Array(items.indices) }
        let previous = firstReferenceNoteNumber
        defer { firstReferenceNoteNumber = previous }
        var keys: [[[String]]] = []
        for (index,item) in items.enumerated() {
            firstReferenceNoteNumber = firstReferenceNotes?[index]
            var values: [[String]] = []
            for key in sort.children {
                if let variable = key["variable"] {
                    if variable == "year-suffix" {
                        values.append([yearSuffixNumbers[item.id].map { String($0+1) } ?? ""])
                    } else if variable == "citation-label" {
                        values.append(citationLabelSortKey(item.id))
                    } else if variable == "first-reference-note-number" {
                        values.append([value(variable,item:item,short:false)])
                    } else if let names = catalog[item.id]?[variable]?.array {
                        values.append(names.compactMap(\.object).flatMap { CSLNameParts.sortKey($0,demotion:particleDemotion) })
                    } else if let dates = catalog[item.id]?[variable]?.object?["date-parts"]?.array {
                        guard dates.count <= 2 else { throw CSLError("Invalid CSL date-parts in \(item.id).") }
                        let endpoints = try dates.map { endpoint -> [Int] in
                            guard let parts = CSLDateContent.components(endpoint) else { throw CSLError("Invalid CSL date-parts in \(item.id).") }
                            return parts.compactMap { $0.scalar.flatMap(Int.init) }
                        }
                        values.append(CSLDateSort.key(endpoints))
                    } else {
                        let text = CSLInputMarkup.plain(value(variable,item:item,short:false))
                        values.append([CSLTextTypography.proseVariables.contains(variable) ? CSLTextTypography.comparisonText(text) : text])
                    }
                } else if let macro = key["macro"], let node = style.macros[macro] {
                    values.append(try macroSortKey(node,item:item,options:options,key:key))
                } else { throw CSLError("A CSL sort key needs variable or macro.") }
            }
            keys.append(values)
        }
        return items.indices.sorted { a,b in
            for i in sort.children.indices {
                let left = keys[a][i], right = keys[b][i]
                let leftEmpty = left.allSatisfy(\.isEmpty), rightEmpty = right.allSatisfy(\.isEmpty)
                // Missing whole keys sort last in either direction. Empty parts
                // of a populated name/date key retain their normal comparison.
                if leftEmpty != rightEmpty { return !leftEmpty }
                if leftEmpty { continue }
                for part in 0..<max(left.count,right.count) {
                    let result = (part < left.count ? left[part] : "").compare(part < right.count ? right[part] : "",options:[.numeric,.caseInsensitive],locale:Locale(identifier:style.locale))
                    if result != .orderedSame { return sort.children[i]["sort"] == "descending" ? result == .orderedDescending : result == .orderedAscending }
                }
            }
            return a < b
        }
    }
    mutating func macroSortKey(_ node: CSLNode, item: CSLCitationItem, options: [String:String], key: CSLNode) throws -> [String] {
        let previous = sortingNames, previousOptions = sortNameOptions
        let previousSuppression = suppressedVariables, previousDepth = substitutionDepth
        suppressedVariables = []; substitutionDepth = 0
        sortingNames = true
        sortNameOptions = [:]
        for (source,target) in [("names-min","et-al-min"),("names-use-first","et-al-use-first"),("names-use-last","et-al-use-last")] {
            sortNameOptions[target] = key[source]
        }
        defer {
            sortingNames = previous; sortNameOptions = previousOptions
            suppressedVariables = previousSuppression; substitutionDepth = previousDepth
        }
        let result = try render(node,item:item,options:options)
        return result.sortKey ?? [result.plain]
    }
    mutating func renderCitation(_ items: [CSLCitationItem], linked: Bool, recordHistory: Bool = false, noteIndex: Int = 0) throws -> [AdocInline] {
        let previousDisplay = ignoringBibliographyDisplay
        ignoringBibliographyDisplay = true
        defer { ignoringBibliographyDisplay = previousDisplay }
        let previous = subsequentCitation
        let previousConditionCursor = disambiguationConditionCursor
        let previousYearSuffixConsumed = yearSuffixConsumed
        let previousSuppression = suppressedVariables, previousDepth = substitutionDepth
        let previousPositions = citationPositions
        let previousNoteNumber = firstReferenceNoteNumber
        subsequentCitation = false
        citationPositions = []
        firstReferenceNoteNumber = nil
        defer {
            disambiguationConditionCursor = previousConditionCursor
            subsequentCitation = previous; citationPositions = previousPositions; firstReferenceNoteNumber = previousNoteNumber
            yearSuffixConsumed = previousYearSuffixConsumed
            suppressedVariables = previousSuppression; substitutionDepth = previousDepth
        }
        // Classify occurrences before sorting so presentation order cannot change
        // which occurrence was first, including repeated IDs in one cluster.
        var history = noteIndex == 0 ? textHistory : noteHistory
        var seen = history.citedIDs
        let previousCitation = history.previous
        var noteDistances = lastCitedNote
        let distance = Int(style.citation["near-note-distance"] ?? "5")!
        let positions = items.enumerated().map { index, item -> Set<String> in
            guard recordHistory else { return probingAmbiguity ? (probingSubsequentCitation ? ["subsequent"] : ["first"]) : [] }
            var result: Set<String> = [seen.insert(item.id).inserted ? "first" : "subsequent"]
            if noteIndex > 0 {
                if let last = noteDistances[item.id], noteIndex >= last, noteIndex - last <= distance {
                    result.insert("near-note")
                }
                noteDistances[item.id] = max(noteDistances[item.id] ?? 0,noteIndex)
            }
            let preceding: CSLCitationItem?
            if index > 0 {
                preceding = items[index-1]
            } else if noteIndex == 0 {
                preceding = previousCitation.count == 1 ? previousCitation.first : nil
            } else if history.noteIndex == noteIndex {
                preceding = previousCitation.last
            } else if history.noteIndex == noteIndex-1, citesPerNote[history.noteIndex] == 1 {
                preceding = previousCitation.first
            } else {
                preceding = nil
            }
            if let preceding, preceding.id == item.id,
               preceding.locator == nil || item.locator != nil {
                result.insert("ibid")
                if item.locator != preceding.locator || (item.locator != nil && item.label != preceding.label) {
                    result.insert("ibid-with-locator")
                }
            }
            if let position = item.position {
                let near = result.contains("near-note") && position != .first
                result = position.conditions
                if near { result.insert("near-note") }
            }
            if let near = item.nearNote {
                if near {
                    result.remove("first"); result.formUnion(["subsequent","near-note"])
                } else { result.remove("near-note") }
            }
            return result
        }
        // The entire ordered batch is available, including forward named note
        // definitions. Automatic numbers are visible only from a strictly later
        // note; explicit host context can describe history outside this batch.
        let firstNotes = items.map { item -> Int? in
            if probingAmbiguity { return probingNoteReferences ? firstCitedNote[item.id] : nil }
            if recordHistory, let number = item.firstReferenceNoteNumber { return number }
            guard recordHistory, style.citationClass == .note || style.inputOptions.contains(.historicalFormatting), noteIndex > 0,
                  let first = firstCitedNote[item.id], first < noteIndex else { return nil }
            return first
        }
        let order = try sortedIndices(items,by:style.citation.child("sort"),options:nameDefaults(style.citation),firstReferenceNotes:firstNotes)
        let layout = style.citation.child("layout")!
        var fragments: [CSLFragment] = [], signatures: [[AdocInline]?] = []
        for index in order {
            disambiguationConditionCursor = 0
            yearSuffixConsumed = false
            suppressedVariables = []; substitutionDepth = 0
            let item = items[index]
            firstReferenceNoteNumber = firstNotes[index]
            citationPositions = positions[index]
            subsequentCitation = citationPositions.contains("subsequent")
            let value = try children(layout.children,item:item,options:nameDefaults(style.citation))
            if probingAmbiguity { disambiguationConditionsSeen[item.id] = disambiguationConditionCursor }
            if order.count >= 3, style.citation["collapse"] == "citation-number", value.renderedVariables == ["citation-number"],
               value.citationNumberCalls == 1, value.numericCitationCalls == 1,
               !value.plain.isEmpty, value.label.isEmpty,
               item.locator == nil, item.prefix.isEmpty, item.suffix.isEmpty {
                signatures.append(try citationShape(layout,item:item))
            } else { signatures.append(nil) }
            fragments.append(try citationOccurrence(value,item:item,layout:layout,linked:linked))
        }
        let grouping = citationGroups(fragments)
        var separators = grouping.separators
        if groupingCitations, ["year","year-suffix","year-suffix-ranged"].contains(style.citation["collapse"] ?? "") {
            (fragments,separators) = try collapseYearGroups(fragments,grouping:grouping,items:items,order:order,
                                                          positions:positions,firstNotes:firstNotes,layout:layout,linked:linked)
        }
        var joined = collapseCitations(grouping.order.map { fragments[$0] },signatures:grouping.order.map { signatures[$0] },
                                       numbers:grouping.order.map { numbers[items[order[$0]].id]! },delimiter:layout["delimiter"] ?? "",separators:separators)
        if style.citationClass == .note, layout["text-case"] == nil { capitalizeInitialTerm(&joined) }
        let result = try decorated(joined,node:layout).nodes
        if recordHistory {
            history.citedIDs = seen; history.previous = items; history.noteIndex = noteIndex
            if noteIndex == 0 { textHistory = history } else { self.noteHistory = history }
            lastCitedNote = noteDistances
        }
        return result
    }
    func citationOccurrence(_ input: CSLFragment, item: CSLCitationItem, layout: CSLNode, linked: Bool) throws -> CSLFragment {
        var value = input
        if !value.empty {
            if !item.prefix.isEmpty {
                let prefix = try citationAffix(item.prefix)
                if !prefix.empty {
                    if style.citationClass == .note, layout["text-case"] == nil, CSLCitationPrefix.allowsInitialCapital(prefix.plain) {
                        capitalizeInitialTerm(&value)
                    }
                    value.replacesCitationDelimiter = CSLCitationPrefix.replacesDelimiter(prefix.plain)
                    value.protectedCase = Set(value.protectedCase.map { $0 + prefix.plain.count }).union(prefix.protectedCase)
                    value.nodes.insert(contentsOf:prefix.nodes,at:0)
                    value.initialTerm = nil
                    value.leadingStyleSpace = false
                }
            }
            if !item.suffix.isEmpty {
                let suffix = try citationAffix(item.suffix)
                append(suffix.plain,to:&value,styleSpace:false,source:suffix)
                value.replacesFollowingDelimiterPunctuation = CSLCitationSuffix.replacesDelimiterPunctuation(suffix.plain)
            }
            if linked { value.nodes = [.xref(target:.init(raw:destination(item.id)),text:value.nodes,span:nil)] }
        }
        return value
    }
    /// A value copy isolates suppression, history and renderer cursors, while
    /// every re-render still charges the transaction's shared evaluation budget.
    mutating func yearCollapsedBody(_ layout: CSLNode, item: CSLCitationItem, positions: Set<String>, firstNote: Int?, omittingYear: CSLCitationYear? = nil, normalizedSuffix: Bool = false) throws -> (body: CSLFragment, yearOmitted: Bool) {
        var probe = self
        probe.omittedCitationYear = omittingYear; probe.citationYearOmitted = false
        probe.yearSuffixOverride = normalizedSuffix ? "ab" : nil
        probe.omitFirstCitationName = true; probe.omittedFirstCitationName = false
        probe.collapsedCitationVariables = []
        probe.renderingBibliography = false; probe.bibliographyNameDepth = 0
        probe.disambiguationConditionCursor = 0; probe.yearSuffixConsumed = false
        probe.suppressedVariables = []; probe.substitutionDepth = 0
        probe.citationPositions = positions; probe.subsequentCitation = positions.contains("subsequent")
        probe.firstReferenceNoteNumber = firstNote
        let result = try probe.children(layout.children,item:item,options:nameDefaults(style.citation))
        steps = probe.steps
        return (result,probe.citationYearOmitted)
    }
    mutating func collapseYearGroups(_ input: [CSLFragment], grouping: (order: [Int], separators: [Int:String]), items: [CSLCitationItem], order: [Int], positions: [Set<String>], firstNotes: [Int?], layout: CSLNode, linked: Bool) throws -> ([CSLFragment],[Int:String]) {
        var fragments = input, separators = grouping.separators, collapsed = false
        let suffixMode = ["year-suffix","year-suffix-ranged"].contains(style.citation["collapse"] ?? "") && style.citation["disambiguate-add-year-suffix"] == "true"
        let ranged = suffixMode && style.citation["collapse"] == "year-suffix-ranged"
        var shapes = [CSLFragment?](repeating:nil,count:input.count)
        var omittedYears = [Bool](repeating:false,count:input.count)
        var previousYear: CSLCitationYear?
        var previousHadSuffix = false
        for (position,index) in grouping.order.enumerated() {
            if grouping.separators[position] != nil {
                if position > 0, input[grouping.order[position-1]].renderedVariables.contains("locator"),
                   let after = style.citation["after-collapse-delimiter"] { separators[position] = after }
                let source = order[index], item = items[source]
                let sameYear = suffixMode && previousHadSuffix && item.locator == nil &&
                    input[index].renderedYearSuffix && previousYear != nil && previousYear == input[index].citationYear
                let body = try yearCollapsedBody(layout,item:item,positions:positions[source],firstNote:firstNotes[source],
                                                 omittingYear:sameYear ? previousYear : nil)
                omittedYears[index] = body.yearOmitted
                if body.yearOmitted { separators[position] = style.citation["year-suffix-delimiter"] ?? style.citation["cite-group-delimiter"] ?? layout["delimiter"] ?? "" }
                var value = try citationOccurrence(body.body,item:item,layout:layout,linked:linked)
                value.citationGroupName = input[index].citationGroupName
                fragments[index] = value
                collapsed = true
            } else {
                if collapsed, let after = style.citation["after-collapse-delimiter"] { separators[position] = after }
                collapsed = style.inputOptions.contains(.historicalFormatting) && !probingAmbiguity && input[index].citationGroupName.map(historicalCollapsedGroups.contains) == true
            }
            if collapsed, style.inputOptions.contains(.historicalFormatting), !probingAmbiguity, let name = input[index].citationGroupName {
                historicalCollapsedGroups.insert(name)
            }
            previousYear = input[index].citationYear
            let source = items[order[index]]
            previousHadSuffix = source.locator == nil && input[index].renderedYearSuffix
            if ranged, previousHadSuffix, let year = previousYear,
               source.prefix.isEmpty, source.suffix.isEmpty {
                let normalized = try yearCollapsedBody(layout,item:source,positions:positions[order[index]],firstNote:firstNotes[order[index]],
                                                       omittingYear:year,normalizedSuffix:true)
                // Only a single suffix may disappear inside a range. Formatting
                // and case are compared structurally, without editing user text.
                if normalized.yearOmitted, normalized.body.renderedYearSuffix,
                   normalized.body.label.isEmpty, ["ab","AB","Ab"].contains(normalized.body.plain) {
                    shapes[index] = normalized.body
                }
            }
        }
        if ranged {
            collapseYearSuffixRanges(&fragments,order:grouping.order,shapes:shapes,omittedYears:omittedYears,
                                     years:input.map(\.citationYear),suffixes:order.map { yearSuffixNumbers[items[$0].id] })
        }
        return (fragments,separators)
    }
    /// Only consecutive generated suffixes with equivalent suffix-only bodies
    /// can hide intermediate cites. Endpoint links and source history remain intact.
    func collapseYearSuffixRanges(_ fragments: inout [CSLFragment], order: [Int], shapes: [CSLFragment?], omittedYears: [Bool], years: [CSLCitationYear?], suffixes: [Int?]) {
        var cursor = 0
        while cursor < order.count {
            let start = order[cursor]
            var end = cursor+1
            if let shape = shapes[start] {
                while end < order.count {
                    let index = order[end], previous = order[end-1]
                    guard omittedYears[index], years[index] == years[start],
                          let suffix = suffixes[index], let preceding = suffixes[previous], suffix == preceding+1,
                          let next = shapes[index], next.nodes == shape.nodes, next.protectedCase == shape.protectedCase else { break }
                    end += 1
                }
            }
            if end-cursor >= 3 {
                fragments[start] = join([fragments[start],fragments[order[end-1]]],delimiter:"–")
                for position in (cursor+1)..<end { fragments[order[position]] = .init() }
            }
            cursor = end
        }
    }
    /// Compare the actual rendered structure with just the cite number normalized.
    /// No replacement is made in user text, affixes or link destinations.
    mutating func citationShape(_ layout: CSLNode, item: CSLCitationItem) throws -> [AdocInline] {
        let previousSuppression = suppressedVariables, previousDepth = substitutionDepth
        let previousOverride = citationNumberOverride
        suppressedVariables = []; substitutionDepth = 0; citationNumberOverride = "0"
        defer {
            suppressedVariables = previousSuppression; substitutionDepth = previousDepth
            citationNumberOverride = previousOverride
        }
        return try children(layout.children,item:item,options:nameDefaults(style.citation)).nodes
    }
    var groupingCitations: Bool {
        style.citation["cite-group-delimiter"] != nil || style.citation["collapse"] != nil
    }
    /// In-text groups use stable name buckets; note groups keep adjacent runs.
    /// Unnamed cites stay independent. History was classified in source order.
    func citationGroups(_ fragments: [CSLFragment]) -> (order: [Int], separators: [Int:String]) {
        guard groupingCitations else { return (Array(fragments.indices),[:]) }
        enum Identity: Hashable { case names(String), dateOnly }
        var groups: [[Int]] = [], locations: [Identity:Int] = [:]
        func groupName(_ fragment: CSLFragment) -> Identity? {
            if let name = fragment.citationGroupName, !name.isEmpty { return .names(name) }
            return ["year-suffix","year-suffix-ranged"].contains(style.citation["collapse"] ?? "") && style.citation["disambiguate-add-year-suffix"] == "true" &&
                fragment.renderedYearSuffix && fragment.citationYear != nil ? .dateOnly : nil
        }
        for index in fragments.indices {
            if style.citationClass == .note || (style.inputOptions.contains(.historicalFormatting) && style.citation.child("sort") == nil) {
                if index > 0, let name = groupName(fragments[index]),
                   name == groupName(fragments[index-1]) { groups[groups.count-1].append(index) }
                else { groups.append([index]) }
            } else if let name = groupName(fragments[index]) {
                if let group = locations[name] { groups[group].append(index) }
                else { locations[name] = groups.count; groups.append([index]) }
            } else { groups.append([index]) }
        }
        var order: [Int] = [], separators: [Int:String] = [:]
        let delimiter = style.citation["cite-group-delimiter"] ??
            (style.citationClass == .note ? style.citation.child("layout")?["delimiter"] : nil) ?? ", "
        for group in groups {
            for (offset,index) in group.enumerated() {
                if offset > 0 { separators[order.count] = delimiter }
                order.append(index)
            }
        }
        return (order,separators)
    }
    func collapseCitations(_ fragments: [CSLFragment], signatures: [[AdocInline]?], numbers: [Int], delimiter: String, separators: [Int:String] = [:]) -> CSLFragment {
        var output: [CSLFragment] = [], delimiters: [Int:String] = [:]
        var cursor = 0, afterRange = false
        func append(_ fragment: CSLFragment, collapsed: Bool, at index: Int) {
            if let separator = separators[index] { delimiters[output.count] = separator }
            if afterRange, !fragment.plain.isEmpty {
                delimiters[output.count] = style.citation["after-collapse-delimiter"] ?? separators[index] ?? delimiter
            }
            output.append(fragment)
            if !fragment.plain.isEmpty { afterRange = collapsed }
        }
        while cursor < fragments.count {
            var end = cursor+1
            if let signature = signatures[cursor] {
                while end < fragments.count, numbers[end] == numbers[end-1]+1,
                      signatures[end] == signature { end += 1 }
            }
            if end-cursor >= 3 {
                append(join([fragments[cursor],fragments[end-1]],delimiter:"–"),collapsed:true,at:cursor)
            } else {
                for i in cursor..<end { append(fragments[i],collapsed:false,at:i) }
            }
            cursor = end
        }
        return join(output,delimiter:delimiter,delimiters:delimiters)
    }
    /// Render bounded markup and localize quotes within one citation-item affix. Internal commas,
    /// periods and whitespace remain literal; callers handle the cite boundary.
    func citationAffix(_ text: String) throws -> CSLFragment {
        let input = try richLiteral(text)
        var cursor = 0
        func take(_ count: Int) -> CSLFragment {
            let range = cursor..<(cursor+count)
            cursor += count
            return .init(nodes:CSLInlineBoundary.slice(range,in:input.nodes),
                         protectedCase:Set(input.protectedCase.filter { range.contains($0) }.map { $0-range.lowerBound }))
        }
        func renderParts(_ parts: [CSLInputQuotes.Part], depth: Int) throws -> CSLFragment {
            try join(parts.map { part in
                switch part {
                case .text(let text): return take(text.count)
                case .quote(let children,let open,_):
                    var opening = take(1)
                    let straight = open == "\"" || open == "'"
                    let nextDepth = straight ? depth+1 : ("‘‹".contains(open) ? 0 : 1)
                    if straight { splice(0..<1,with:try term(depth % 2 == 1 ? "open-inner-quote" : "open-quote"),in:&opening) }
                    let body = try renderParts(children,depth:nextDepth)
                    var closing = take(1)
                    if straight { splice(0..<1,with:try term(depth % 2 == 1 ? "close-inner-quote" : "close-quote"),in:&closing) }
                    // These are literal occurrence quotes: internal punctuation
                    // stays where supplied, rather than acquiring style quote state.
                    return join([opening,body,closing],delimiter:"")
                }
            },delimiter:"")
        }
        var result = try renderParts(CSLInputQuotes.parse(input.plain),depth:0)
        result.nodes = CSLInlineBoundary.coalesced(result.nodes)
        return result
    }
    func capitalizeInitialTerm(_ value: inout CSLFragment) {
        guard let index = value.initialTerm else { return }
        let character = Array(value.plain)[index]
        splice(index..<(index+1),with:String(character).uppercased(),in:&value)
    }
    func value(_ variable: String, item: CSLCitationItem, short: Bool) -> String {
        if variable == "year-suffix" { return yearSuffix(item.id) }
        if variable == "first-reference-note-number" { return firstReferenceNoteNumber.map(String.init) ?? "" }
        if variable == "citation-number" { return citationNumberOverride ?? numbers[item.id].map(String.init) ?? "" }
        if variable == "locator" { return item.locator ?? "" }
        let record = catalog[item.id]!
        if variable == "citation-label" { return CSLCitationLabel.base(record) + yearSuffix(item.id) }
        if variable == "page-first", let page = record["page"]?.scalar,
           !CSLInputMarkup.plain(page).trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            return CSLInputMarkup.literalSource(CSLPageFields.first(page,conjunction:termValue("and",form:"long",plural:false)))
        }
        func fieldValue(_ field: String) -> String? {
            let candidates: [String]
            switch field {
            case "title-short": candidates = [field,"shortTitle"]
            case "container-title-short": candidates = [field,"journalAbbreviation"]
            default: candidates = [field]
            }
            // Resolve aliases at use time so the imported source stays intact.
            // An empty short form is unavailable, rather than a blank override.
            return candidates.lazy.compactMap { record[$0]?.scalar }.first { !$0.isEmpty }
        }
        if short, let value = fieldValue(variable+"-short") { return value }
        return fieldValue(variable) ?? ""
    }
    func termValue(_ name: String, form: String, plural: Bool) -> String? {
        let forms: [String]
        switch form {
        case "verb-short": forms = ["verb-short","verb","long"]
        case "symbol": forms = ["symbol","short","long"]
        case "short", "verb": forms = [form,"long"]
        default: forms = [form]
        }
        for form in forms {
            if let value = style.terms[name+":"+form+(plural ? ":plural" : "")] ?? style.terms[name+":"+form] { return value }
        }
        return nil
    }
    func term(_ name: String, form: String = "long", plural: Bool = false) throws -> String {
        guard let value = termValue(name,form:form,plural:plural) else { throw CSLError("Missing CSL locale term \(name) (\(form)).") }
        return value
    }
    func labelPlural(_ node: CSLNode, contextual: Bool) -> Bool {
        switch node["plural"] ?? "contextual" {
        case "always", "true": return true
        case "never", "false": return false
        default: return contextual
        }
    }
    func join(_ values: [CSLFragment], delimiter: String, delimiters: [Int:String] = [:]) -> CSLFragment {
        var result = CSLFragment()
        var sortParts: [String] = [], hasSortParts = false
        for (index,value) in values.enumerated() {
            let originalSeparator = delimiters[index] ?? delimiter
            let separator = result.replacesFollowingDelimiterPunctuation ? CSLCitationSuffix.followingDelimiter(originalSeparator) : originalSeparator
            sortParts += value.sortKey ?? (value.plain.isEmpty ? [] : [value.plain])
            hasSortParts = hasSortParts || value.sortKey != nil
            if result.bibliographyNameIdentity == nil { result.bibliographyNameIdentity = value.bibliographyNameIdentity }
            if result.citationGroupName == nil { result.citationGroupName = value.citationGroupName }
            if result.citationYear == nil { result.citationYear = value.citationYear }
            result.renderedYearSuffix = result.renderedYearSuffix || value.renderedYearSuffix
            result.renderedVariables.formUnion(value.renderedVariables)
            result.citationNumberCalls += value.citationNumberCalls
            result.numericCitationCalls += value.numericCitationCalls
            result.variable = result.variable || value.variable
            result.present = result.present || value.present
            result.yearSuffixCall = result.yearSuffixCall || value.yearSuffixCall
            let labelOffset = result.label.plainText().count
            result.labelProtectedCase.formUnion(value.labelProtectedCase.map { $0+labelOffset })
            result.label += value.label
            if !value.label.plainText().isEmpty {
                result.labelQuoteBoundary = value.labelQuoteBoundary
            }
            if !value.nodes.isEmpty && !value.plain.isEmpty {
                var value = value
                result.replacesFollowingDelimiterPunctuation = value.replacesFollowingDelimiterPunctuation
                if result.nodes.isEmpty {
                    result.initialTerm = value.initialTerm
                    result.leadingStyleSpace = value.leadingStyleSpace
                }
                if !result.nodes.isEmpty && !separator.isEmpty && !value.replacesCitationDelimiter { append(separator,to:&result) }
                if result.trailingStyleSpace && value.leadingStyleSpace,
                   result.plain.last == " ", value.plain.first == " " {
                    splice(0..<1,with:"",in:&value)
                }
                var nodes = value.nodes
                var dropped = 0
                if !value.replacesCitationDelimiter, let first = nodes.first, case .text(let text,let span) = first, let punctuation = text.first, ".,;:!?".contains(punctuation), !result.nodes.isEmpty {
                    append(String(punctuation),to:&result)
                    nodes[0] = .text(String(text.dropFirst()),span:span)
                    dropped = 1
                }
                let offset = result.plain.count
                result.protectedCase.formUnion(value.protectedCase.filter { $0 >= dropped }.map { $0 - dropped + offset })
                result.nodes += nodes
                if !nodes.plainText().isEmpty {
                    result.closingQuote = value.closingQuote; result.quoteBeforePunctuation = value.quoteBeforePunctuation
                    result.trailingStyleSpace = value.trailingStyleSpace
                }
            }
        }
        if hasSortParts { result.sortKey = sortParts }
        return result
    }
    func splice(_ range: Range<Int>, with replacement: String, in value: inout CSLFragment) {
        let delta = replacement.count - range.count
        let protectReplacement = value.protectedCase.contains(range.lowerBound) && !range.isEmpty
        value.protectedCase = Set(value.protectedCase.compactMap { index in
            if index < range.lowerBound { return index }
            if index >= range.upperBound { return index + delta }
            return nil
        })
        if protectReplacement { value.protectedCase.formUnion(range.lowerBound..<(range.lowerBound+replacement.count)) }
        CSLInlineBoundary.splice(range,with:replacement,in:&value.nodes)
    }
    /// Normalize adjoining style spaces/punctuation and place terminal punctuation around
    /// CSL-generated quotes. Literal quote characters are never reinterpreted.
    /// A rich occurrence source supplies fonts/protection for the surviving suffix.
    func append(_ affix: String, to value: inout CSLFragment, styleSpace: Bool = true, source: CSLFragment? = nil) {
        var affix = affix
        if styleSpace, value.trailingStyleSpace, value.plain.last == " ", affix.first == " " { affix.removeFirst() }
        if let quote = value.quoteBeforePunctuation, let first = affix.first, "!?".contains(first),
           let last = value.nodes.plainText().last, ":;".contains(last) {
            let end = value.nodes.plainText().count
            splice((end-1)..<end,with:"",in:&value)
            value.closingQuote = quote
            value.quoteBeforePunctuation = nil
        }
        if let first = affix.first {
            let plain = value.nodes.plainText()
            let quote = value.closingQuote ?? ""
            let inside = !quote.isEmpty && style.localeRules.punctuationInQuote && ".,!?".contains(first)
            let position = plain.count - quote.count
            let preceding = Array(plain.prefix(position)).last
            if let preceding {
                let duplicate = preceding == first && ".,;:!?".contains(first)
                let suppress = duplicate || (first == "." && ":;!?".contains(preceding)) || (first == ":" && ";!?".contains(preceding))
                let replace = "!?".contains(first) && ":;".contains(preceding)
                if suppress { affix.removeFirst() }
                else if inside {
                    insertAffixPunctuation(String(first),from:source,offset:(source?.plain.count ?? affix.count)-affix.count,
                                           replacing:(replace ? position-1 : position)..<position,in:&value)
                    affix.removeFirst()
                } else if replace {
                    splice((position-1)..<position,with:"",in:&value)
                }
            } else if inside {
                insertAffixPunctuation(String(first),from:source,offset:(source?.plain.count ?? affix.count)-affix.count,
                                       replacing:position..<position,in:&value)
                affix.removeFirst()
            }
        }
        if !affix.isEmpty {
            value.quoteBeforePunctuation = style.localeRules.punctuationInQuote && [":",";"].contains(affix) ? value.closingQuote : nil
            if value.plain.isEmpty { value.leadingStyleSpace = styleSpace && affix.first == " " }
            let tail = boundary(affix,after:value.nodes)
            if let source {
                let offset = source.plain.count-tail.count, start = value.plain.count
                value.nodes += CSLInlineBoundary.slice(offset..<source.plain.count,in:source.nodes)
                value.protectedCase.formUnion(source.protectedCase.filter { $0 >= offset }.map { start+$0-offset })
            } else { value.nodes.append(.text(tail,span:nil)) }
            value.trailingStyleSpace = styleSpace && affix.last == " "
            value.closingQuote = nil
        }
    }
    /// Explicit punctuation fonts in a rich suffix survive movement inside a
    /// style-generated closing quote. Plain suffixes keep their inherited font.
    func insertAffixPunctuation(_ text: String, from source: CSLFragment?, offset: Int, replacing range: Range<Int>, in value: inout CSLFragment) {
        guard let source else { splice(range,with:text,in:&value); return }
        let glyph = CSLInlineBoundary.slice(offset..<(offset+1),in:source.nodes)
        let plain = glyph.allSatisfy { if case .text = $0 { return true }; return false }
        if plain { splice(range,with:text,in:&value) }
        else {
            let length = value.plain.count, delta = text.count-range.count
            value.nodes = CSLInlineBoundary.slice(0..<range.lowerBound,in:value.nodes)+glyph+CSLInlineBoundary.slice(range.upperBound..<length,in:value.nodes)
            value.protectedCase = Set(value.protectedCase.compactMap {
                $0 < range.lowerBound ? $0 : ($0 >= range.upperBound ? $0+delta : nil)
            })
        }
        if source.protectedCase.contains(offset) { value.protectedCase.formUnion(range.lowerBound..<(range.lowerBound+text.count)) }
    }
    func prependStyleAffix(_ prefix: String, to value: inout CSLFragment) {
        var prefix = prefix
        if value.leadingStyleSpace, value.plain.first == " ", prefix.last == " " { prefix.removeLast() }
        guard !prefix.isEmpty else { return }
        value.protectedCase = Set(value.protectedCase.map { $0 + prefix.count })
        value.nodes.insert(.text(prefix,span:nil),at:0)
        value.initialTerm = value.initialTerm.map { $0 + prefix.count }
        value.leadingStyleSpace = prefix.first == " "
    }
    func boundary(_ affix: String, after nodes: [AdocInline]) -> String {
        guard let first = affix.first, let last = nodes.plainText().last else { return affix }
        if first == last && ".,;:".contains(first) { return String(affix.dropFirst()) }
        if first == "." && "!?".contains(last) { return String(affix.dropFirst()) }
        return affix
    }
    mutating func children(_ nodes: [CSLNode], item: CSLCitationItem, options: [String:String], delimiter: String = "") throws -> CSLFragment {
        var values: [CSLFragment] = []
        for node in nodes { values.append(try render(node,item:item,options:options)) }
        return join(values,delimiter:delimiter)
    }
    func wrapQuote(_ input: CSLFragment, depth: Int) throws -> CSLFragment {
        var value = input
        let inner = depth % 2 == 1
        let close = try term(inner ? "close-inner-quote" : "close-quote")
        let open = try term(inner ? "open-inner-quote" : "open-quote")
        prependQuote(open,to:&value)
        appendQuote(close,to:&value)
        return value
    }
    func prependQuote(_ open: String, to value: inout CSLFragment) {
        value.protectedCase = Set(value.protectedCase.map { $0 + open.count })
        value.nodes = [.text(open,span:nil)]+value.nodes
        value.initialTerm = value.initialTerm.map { $0 + open.count }
        if !open.isEmpty { value.leadingStyleSpace = false }
    }
    func appendQuote(_ close: String, to value: inout CSLFragment) {
        let chain = value.closingQuote ?? ""
        value.nodes.append(.text(close,span:nil))
        if !close.isEmpty { value.trailingStyleSpace = false }
        value.closingQuote = close.isEmpty ? nil : chain+close
        value.quoteBeforePunctuation = nil
    }
    func literal(_ text: String) throws -> CSLFragment {
        guard quoteDepth > 0 else { return .init(nodes:text.isEmpty ? [] : [.text(text,span:nil)]) }
        func renderParts(_ parts: [CSLInputQuotes.Part], depth: Int) throws -> CSLFragment {
            try join(parts.map { part in
                switch part {
                case .text(let text): return .init(nodes:text.isEmpty ? [] : [.text(text,span:nil)])
                case .quote(let children,_,_): return try wrapQuote(renderParts(children,depth:depth+1),depth:depth)
                }
            },delimiter:"")
        }
        return try renderParts(CSLInputQuotes.parse(text),depth:quoteDepth)
    }
    func richLiteral(_ text: String, proseTypography: Bool = false, personalName: Bool = false) throws -> CSLFragment {
        func renderParts(_ parts: [CSLInputMarkup.Part]) throws -> CSLFragment {
            try join(parts.map { part in
                switch part {
                case .text(let text): return .init(nodes:text.isEmpty ? [] : [.text(text,span:nil)])
                case .formatted(let kind,let children):
                    var value = try renderParts(children)
                    switch kind {
                    case .italic: value.nodes = [.styled(value.nodes,style:.init(italic:.toggle),span:nil)]
                    case .bold: value.nodes = [.styled(value.nodes,style:.init(bold:.toggle),span:nil)]
                    case .superscript: value.nodes = [.superscript(value.nodes,span:nil)]
                    case .subscript: value.nodes = [.subscript(value.nodes,span:nil)]
                    case .smallCaps: value.nodes = [.styled(value.nodes,style:.init(smallCaps:.toggle),span:nil)]
                    case .nodecor: value.nodes = [.styled(value.nodes,style:.init(italic:.off,bold:.off,smallCaps:.off),span:nil)]
                    case .nocase: break
                    }
                    switch kind {
                    case .nocase, .superscript, .subscript, .smallCaps: value.protectedCase.formUnion(0..<value.plain.count)
                    case .nodecor:
                        if style.inputOptions.contains(.nodecorProtectsCase) { value.protectedCase.formUnion(0..<value.plain.count) }
                    default: break
                    }
                    return value
                }
            },delimiter:"")
        }
        var value = try renderParts(CSLInputMarkup.parse(text))
        if personalName {
            value.nodes = CSLWordCase.rewrite(value.nodes,edits:CSLNameParts.apostropheEdits(value.plain),protectedCase:&value.protectedCase)
        }
        if proseTypography {
            value.nodes = CSLTextTypography.apostrophes(value.nodes)
            if style.inputOptions.contains(.historicalFormatting) {
                let chars = Array(value.plain)
                for index in chars.indices.reversed() where chars[index] == " " {
                    if (index > 0 && chars[index-1] == "«") || (index+1 < chars.count && chars[index+1] == "»") {
                        splice(index..<(index+1),with:" ",in:&value)
                    }
                }
            }
        }
        return quoteDepth > 0 || proseTypography ? try quotedInput(value,depth:quoteDepth) : value
    }
    /// Match quote pairs over the visible field, not over individual rich-text
    /// leaves. Source delimiter styling and nocase positions survive slicing.
    func quotedInput(_ input: CSLFragment, depth: Int) throws -> CSLFragment {
        var cursor = 0
        func take(_ count: Int) -> CSLFragment {
            let range = cursor..<(cursor+count)
            cursor += count
            return .init(nodes:CSLInlineBoundary.slice(range,in:input.nodes),
                         protectedCase:Set(input.protectedCase.filter { range.contains($0) }.map { $0-range.lowerBound }))
        }
        func renderParts(_ parts: [CSLInputQuotes.Part], depth: Int) throws -> CSLFragment {
            try join(parts.map { part in
                switch part {
                case .text(let text):
                    var value = take(text.count)
                    if style.inputOptions.contains(.curveUnmatchedApostrophes) {
                        value.nodes = CSLWordCase.rewrite(value.nodes,edits:CSLTextTypography.unmatchedApostropheEdits(text),protectedCase:&value.protectedCase)
                    }
                    return value
                case .quote(let children,_,_):
                    let inner = depth % 2 == 1
                    let open = try term(inner ? "open-inner-quote" : "open-quote")
                    let close = try term(inner ? "close-inner-quote" : "close-quote")
                    var opening = take(1)
                    splice(0..<1,with:open,in:&opening)
                    let body = try renderParts(children,depth:depth+1)
                    var closing = take(1)
                    splice(0..<1,with:close,in:&closing)
                    var value = join([opening,body,closing],delimiter:"")
                    value.closingQuote = close.isEmpty ? nil : (body.closingQuote ?? "")+close
                    value.quoteBeforePunctuation = nil
                    return value
                }
            },delimiter:"")
        }
        let parts = CSLInputQuotes.parse(input.plain)
        guard style.inputOptions.contains(.curveUnmatchedApostrophes) || parts.contains(where:{ if case .quote = $0 { return true }; return false }) else { return input }
        var result = try renderParts(parts,depth:depth)
        result.nodes = CSLInlineBoundary.coalesced(result.nodes)
        return result
    }
    // Keep leaf formatting temporaries off every recursive container/macro frame.
    mutating func variableFragment(_ variable: String, node: CSLNode, item: CSLCitationItem) throws -> CSLFragment {
        var result = CSLFragment()
        let variables = variable.split(separator:" ").map(String.init)
        let selected = variables.first { !suppressedVariables.contains($0) && !value($0,item:item,short:node["form"] == "short").isEmpty }
        var text = selected.map { value($0,item:item,short:node["form"] == "short") } ?? ""
        if node.name == "number", style.inputOptions.contains(.historicalFormatting),
           let selected, let composite = CSLCompoundNumber.formatted(text,form:node["form"] ?? "numeric",variable:selected,locale:style.localeRules,terms:style.terms) {
            return .init(nodes:[.text(composite,span:nil)],variable:true,present:true,renderedVariables:[selected])
        }
        let numericInput = node.name == "number" && CSLNumber(CSLInputMarkup.plain(text)) != nil
        // Interpret source markup before number formatting, so generated
        // locale terms stay literal and source digit/separator fonts survive.
        let deferredNumberForm = numericInput && !sortingNames ? node["form"] ?? "numeric" : nil
        if node.name == "number", let selected, deferredNumberForm == nil {
            let noun = selected == "locator" ? item.label : selected
            let form = sortingNames ? "numeric" : node["form"] ?? "numeric"
            let numberVariable = selected == "locator" && form == "numeric" ? "page" : selected
            text = CSLNumber(text)?.formatted(form:form,variable:numberVariable,gender:style.localeRules.genders[noun],locale:style.localeRules) ?? text
        }
        if node.name == "number", style.inputOptions.contains(.literalNumberMarkup) {
            let decoded = CSLInputMarkup.decode(text)
            result = .init(nodes:decoded.isEmpty ? [] : [.text(decoded,span:nil)])
        } else {
            result = try richLiteral(text,proseTypography: !sortingNames && node.name == "text" && selected.map(CSLTextTypography.proseVariables.contains) == true)
        }
        result.renderedYearSuffix = selected == "year-suffix" && !text.isEmpty
        if selected == "citation-label", !text.isEmpty, style.inputOptions.contains(.historicalFormatting) {
            yearSuffixConsumed = true
        }
        if selected == "locator", quoteDepth == 0 { result = try quotedInput(result,depth:0) }
        if let selected, !sortingNames {
            let plain = result.plain
            var edits: [CSLPageRanges.Edit] = []
            if ["page","page-first","locator"].contains(selected) {
                let format = (selected == "page" || (selected == "locator" && item.label == "page")) ? style.root["page-range-format"].flatMap(CSLPageRanges.Format.init(rawValue:)) : nil
                let normalize = selected == "locator" || (selected == "page" && (format != nil || style.pageRangeNormalization == .always))
                edits = CSLPageRanges.edits(plain,format:format,delimiter:try term("page-range-delimiter"),normalize:normalize)
            }
            if style.inputOptions.contains(.historicalFormatting), !["page","page-first","locator"].contains(selected), CSLNumber(plain) != nil {
                edits = CSLPageRanges.edits(plain,format:nil,delimiter:try term("page-range-delimiter"),normalize:true)
            }
            if plain.contains("&"), node.name == "number" || ["page","locator"].contains(selected) {
                let numeric = node.name == "number" && numericInput
                // Escapes protect literal hyphens, not neighboring list
                // symbols; remove them only for this eligibility check.
                let pageInput = plain.replacingOccurrences(of:"\\-",with:"-")
                let pages = ["page","locator"].contains(selected) && CSLPageFields.components(pageInput,conjunction:termValue("and",form:"long",plural:false)) != nil
                // Only numeric lists are separators. Literal titles,
                // labels and arbitrary prose keep their ampersands.
                if numeric || pages {
                    edits += CSLNumericConjunction.edits(plain,symbol:try term("and",form:"symbol"))
                }
            }
            if let form = deferredNumberForm, let number = CSLNumber(plain) {
                let noun = selected == "locator" ? item.label : selected
                edits = number.rangeFormattedEdits(in:plain,edits:edits,form:form,gender:style.localeRules.genders[noun],locale:style.localeRules,
                                                  preserveRangeHyphens:selected == "page")
            }
            // Compute both edits from the source: a locale range term
            // may itself contain an ampersand, and must stay literal.
            for edit in edits.sorted(by:{ $0.range.lowerBound > $1.range.lowerBound }) {
                splice(edit.range,with:edit.replacement,in:&result)
            }
        }
        if sortingNames, node.name == "text", let selected, CSLTextTypography.proseVariables.contains(selected) {
            result.sortKey = [CSLTextTypography.comparisonText(result.plain)]
        }
        result.yearSuffixCall = variables.contains("year-suffix") && !suppressedVariables.contains("year-suffix")
        result.variable = true; result.present = result.yearSuffixCall || !result.plain.isEmpty
        if let selected, result.present {
            result.renderedVariables.insert(selected)
            if sortingNames, selected == "year-suffix" {
                result.sortKey = [yearSuffixNumbers[item.id].map { String($0+1) } ?? ""]
            }
            if sortingNames, selected == "citation-label" { result.sortKey = citationLabelSortKey(item.id) }
            if selected == "citation-number" {
                result.citationNumberCalls = 1
                result.numericCitationCalls = node.name == "text" || (node["form"] ?? "numeric") == "numeric" ? 1 : 0
            }
        }
        return result
    }
    mutating func textFragment(_ node: CSLNode, item: CSLCitationItem) throws -> CSLFragment {
        if let variable = node["variable"] { return try variableFragment(variable,node:node,item:item) }
        if let name = node["term"] {
            let text = try term(name,form:node["form"] ?? "long",plural:["true","always"].contains(node["plural"] ?? "false"))
            var result = CSLFragment(nodes:text.isEmpty ? [] : [.text(text,span:nil)])
            result.initialTerm = Array(text).firstIndex { String($0).uppercased() != String($0).lowercased() }
            return result
        }
        if let text = node["value"], !text.isEmpty {
            if style.inputOptions.contains(.richStyleLiterals) { return try richLiteral(text,proseTypography:true) }
            return try literal(text)
        }
        return .init()
    }
    mutating func dateOrLabelFragment(_ node: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> CSLFragment {
        var result = CSLFragment()
        switch node.name {
        case "date":
            let variable = node["variable"]!
            // Access dates are descriptive metadata, not distinguishing cite
            // content. Omit only their display while probing ambiguity; source
            // conditions, sort keys and final output still use the real date.
            if suppressedVariables.contains(variable) || (probingAmbiguity && !sortingNames && variable == "accessed") {
                result = .init(variable:true)
            } else {
                result = try date(node,item:item,options:options)
                if !result.plain.isEmpty { result.renderedVariables.insert(variable) }
            }
        case "label":
            let variable = node["variable"]!
            let raw = suppressedVariables.contains(variable) ? "" : value(variable,item:item,short:false)
            if style.inputOptions.contains(.historicalFormatting), variable == "locator",
               CSLCompoundNumber.hasExplicitLabel(raw) { return .init(variable:true) }
            if !raw.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                let plural = labelPlural(node,contextual:CSLPageFields.isPlural(raw,variable:variable,conjunction:termValue("and",form:"long",plural:false)))
                let label = try term(variable == "locator" ? item.label : variable,form:node["form"] ?? "long",plural:plural)
                result = .init(nodes:label.isEmpty ? [] : [.text(label,span:nil)],variable:true,present:true)
            } else { result.variable = true }
        default: preconditionFailure("Expected a date or label rendering element.")
        }
        return result
    }
    mutating func render(_ node: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> CSLFragment {
        let previousSuppression = suppressedVariables
        let depth = quoteDepth
        if !sortingNames, node["quotes"] == "true" { quoteDepth += 1 }
        defer { quoteDepth = depth }
        steps += 1
        guard steps < 1_000_000 else { throw CSLError("CSL formatting evaluation limit exceeded.") }
        var result = CSLFragment()
        switch node.name {
        case "text", "number":
            if let macro = node["macro"] { result = try render(style.macros[macro]!,item:item,options:options) }
            else { result = try textFragment(node,item:item) }
        case "group", "layout", "macro", "if", "else-if", "else":
            result = try children(node.children,item:item,options:options,delimiter:node["delimiter"] ?? "")
            if node.name == "group" || node.name == "macro" {
                let visible = !result.plain.isEmpty || !result.label.plainText().isEmpty
                if (result.variable && !result.present) || !visible {
                    // Keep the variable call for enclosing suppression, while
                    // discarding hidden text, affixes and sort/quote metadata.
                    result = .init(variable:result.variable,present:result.yearSuffixCall,yearSuffixCall:result.yearSuffixCall)
                } else {
                    // A nonempty nested group or macro acts as a populated
                    // variable, even when its own output is entirely literal.
                    result.variable = true; result.present = true
                }
            }
        case "choose":
            for branch in node.children {
                if branch.name == "else" || matches(branch,item:item) { result = try render(branch,item:item,options:options); break }
            }
        case "names": result = try renderedNames(node,item:item,options:options)
        case "date", "label": result = try dateOrLabelFragment(node,item:item,options:options)
        default: throw CSLError("CSL \(node.name) cannot be rendered here.")
        }
        return try finishRender(result,node:node,depth:depth,item:item,previousSuppression:previousSuppression)
    }
    mutating func finishRender(_ input: CSLFragment, node: CSLNode, depth: Int, item: CSLCitationItem, previousSuppression: Set<String>) throws -> CSLFragment {
        var result = input
        result = try decorated(result,node:node,depth:depth,item:item)
        if node.name == "names", groupingCitations, !sortingNames {
            let shown = result.label.plainText()+result.plain
            result.citationGroupName = shown.isEmpty ? nil : shown
            if !shown.isEmpty, omitFirstCitationName, !omittedFirstCitationName, bibliographyNameDepth == 0 {
                omittedFirstCitationName = true
                yearSuffixConsumed = firstCitationNameYearConsumed
                citationYearOmitted = firstCitationNameYearOmitted
                collapsedCitationVariables.formUnion(suppressedVariables)
                // Keep successful substitute consumption, but omit the whole names
                // element and let surrounding groups suppress their own prose.
                return .init(variable:true)
            }
        }
        if result.plain.isEmpty && result.label.plainText().isEmpty {
            // Invisible or discarded candidates must not consume source fields.
            suppressedVariables = previousSuppression.union(renderingBibliography ? bibliographyConsumedVariables : []).union(collapsedCitationVariables)
            result.renderedVariables = []; result.citationNumberCalls = 0; result.numericCitationCalls = 0
            result.citationYear = nil; result.renderedYearSuffix = false
        } else if substitutionDepth > 0 {
            suppressedVariables.formUnion(result.renderedVariables)
        }
        return result
    }
    mutating func matches(_ node: CSLNode, item: CSLCitationItem) -> Bool {
        var tests: [Bool] = []
        if node["disambiguate"] != nil {
            if sortingNames { tests.append(false) }
            else {
                disambiguationConditionCursor += 1
                tests.append(disambiguationConditionCursor <= disambiguationLevels[item.id,default:0])
            }
        }
        for (attribute,raw) in node.attributes {
            let values = raw.split(whereSeparator: \.isWhitespace).map(String.init)
            if attribute == "position" { tests += values.map { !sortingNames && citationPositions.contains($0) } }
            if attribute == "type" { tests += values.map { catalog[item.id]!.type == $0 } }
            if attribute == "variable" {
                tests += values.map { variable in
                    let present = !value(variable,item:item,short:false).isEmpty
                    if ["first-reference-note-number","page-first","year-suffix"].contains(variable) { return present }
                    if present { return true }
                    switch catalog[item.id]?[variable] {
                    case .array(let values): return !values.isEmpty
                    case .object(let values):
                        if CSLDateContent.variables.contains(variable) { return !CSLDateContent.onlyEmptyRepresentations(values) }
                        return !values.isEmpty
                    default: return false
                    }
                }
            }
            if attribute == "is-numeric" { tests += values.map { CSLNumber(CSLInputMarkup.plain(value($0,item:item,short:false))) != nil } }
            if attribute == "is-uncertain-date" {
                tests += values.map { CSLDateUncertainty.isUncertain(catalog[item.id]?[$0]) }
            }
            if attribute == "locator" { tests += values.map { item.locator != nil && item.label == $0 } }
        }
        switch node["match"] ?? "all" { case "any": return tests.contains(true); case "none": return !tests.contains(true); default: return !tests.isEmpty && tests.allSatisfy { $0 } }
    }
    // Keep bibliography matching out of the large recursive render frame.
    mutating func renderedNames(_ node: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> CSLFragment {
        let firstNames = bibliographyNameDepth == 0
        if firstNames, omitFirstCitationName, !omittedFirstCitationName {
            firstCitationNameYearConsumed = yearSuffixConsumed
            firstCitationNameYearOmitted = citationYearOmitted
        }
        bibliographyNameDepth += 1
        defer { bibliographyNameDepth -= 1 }
        var result = try names(node,item:item,options:options)
        if firstNames, renderingBibliography, !sortingNames, !sawBibliographyNames,
           !result.plain.isEmpty || !result.label.plainText().isEmpty || (plannedBibliographyNames && currentBibliographyNames != nil) {
            sawBibliographyNames = true
            let identity = result.bibliographyNameIdentity ?? currentBibliographyNames ?? .fallback(result.nodes)
            result.bibliographyNameIdentity = identity
            currentBibliographyNames = identity
            // Successful fallback consumption survives an empty repeat marker.
            bibliographyConsumedVariables.formUnion(suppressedVariables)
            let rule = style.bibliography?["subsequent-author-substitute-rule"] ?? "complete-all"
            let wholeFallback: Bool
            if case .fallback = identity { wholeFallback = true } else { wholeFallback = false }
            if identity == previousBibliographyNames && (rule == "complete-all" || wholeFallback) && (!style.inputOptions.contains(.historicalFormatting) || wholeFallback) {
                let marker = style.bibliography!["subsequent-author-substitute"]!
                result.nodes = [.text(marker,span:nil)]; result.protectedCase = []; storeBibliographyLabel(.init(),in:&result)
                result.initialTerm = nil; result.closingQuote = nil; result.quoteBeforePunctuation = nil
                result.sortKey = nil; result.citationNumberCalls = 0; result.numericCitationCalls = 0
            }
        }
        return result
    }
    func bibliographyNameReplacements(_ identity: CSLBibliographyNameIdentity?) -> [Set<Int>] {
        guard let identity, let previousIdentity = previousBibliographyNames,
              case .names(let current) = identity, case .names(let previous) = previousIdentity else { return [] }
        let rule = style.bibliography?["subsequent-author-substitute-rule"] ?? "complete-all"
        if rule == "complete-each" || (rule == "complete-all" && style.inputOptions.contains(.historicalFormatting)) {
            return identity == previousIdentity ? current.map { Set($0.indices) } : []
        }
        guard rule == "partial-each" || rule == "partial-first" else { return [] }
        let prior = previous.flatMap { $0 }
        var result = current.map { _ in Set<Int>() }, offset = 0
        for list in current.indices {
            for name in current[list].indices {
                guard offset < prior.count, current[list][name] == prior[offset] else { return result }
                result[list].insert(name); offset += 1
                if rule == "partial-first" { return result }
            }
        }
        return result
    }
    mutating func names(_ node: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> CSLFragment {
        let variables = node["variable"]!.split(whereSeparator: \.isWhitespace).map(String.init)
        var lists = variables.compactMap { variable -> (role: String, values: [[String:CSLValue]], variables: [String])? in
            let values: [[String:CSLValue]] = suppressedVariables.contains(variable) ? [] : catalog[item.id]?[variable]?.array?.compactMap(\.object) ?? []
            return values.isEmpty ? nil : (variable,values,[variable])
        }
        if lists.isEmpty {
            for substitute in node.child("substitute")?.children ?? [] {
                var substitute = substitute
                // A shorthand substitute inherits the original name/label rules,
                // but uses its own variable to select the role term and plurality.
                if substitute.name == "names", substitute.children.isEmpty {
                    substitute.children = node.children.filter { ["name","label","et-al"].contains($0.name) }
                }
                var inherited = options.merging(node.attributes.filter { CSLStyle.nameOptions.contains($0.key) && $0.key != "delimiter" },uniquingKeysWith: { _,new in new })
                if let delimiter = node["delimiter"] { inherited["names-delimiter"] = delimiter }
                let previousSuppression = suppressedVariables, previousDepth = substitutionDepth
                let previousPlan = plannedBibliographyNames, previousIdentity = currentBibliographyNames
                let previousReplacement = replacedBibliographyNames
                substitutionDepth += 1
                let result: CSLFragment
                do { result = try render(substitute,item:item,options:inherited) }
                catch {
                    suppressedVariables = previousSuppression; substitutionDepth = previousDepth
                    plannedBibliographyNames = previousPlan; currentBibliographyNames = previousIdentity
                    replacedBibliographyNames = previousReplacement
                    throw error
                }
                substitutionDepth = previousDepth
                // A direct term is an explicit choice even when its locale text
                // is blank. Empty repeated-name markers also remain successful.
                let explicitTerm = substitute.name == "text" && substitute["term"] != nil
                if explicitTerm || !result.empty || (!previousReplacement && replacedBibliographyNames) { return result }
                suppressedVariables = previousSuppression
                plannedBibliographyNames = previousPlan; currentBibliographyNames = previousIdentity
                replacedBibliographyNames = previousReplacement
            }
            return .init(variable:true)
        }
        let name = node.child("name") ?? CSLNode(name:"name",attributes:[:])
        let opts = options.merging(node.attributes.filter { $0.key != "delimiter" },uniquingKeysWith: { _,new in new }).merging(name.attributes,uniquingKeysWith: { _,new in new })
            .merging(sortingNames ? sortNameOptions : [:],uniquingKeysWith: { _,new in new })
        // Collapse only an exact editor/translator selection with identical
        // complete input lists, before any abbreviation or display conversion.
        if variables.count == 2, Set(variables) == ["editor","translator"],
           lists.count == 2, lists[0].values == lists[1].values,
           !style.inputOptions.contains(.historicalFormatting) || !(termValue("editortranslator",form:node.child("label")?["form"] ?? "long",plural:false) ?? "").isEmpty {
            lists = [("editortranslator",lists[0].values,["editor","translator"])]
        }
        if probingAmbiguity && !sortingNames {
            for list in lists {
                let visible = abbreviatedNames(list.values,options:opts,itemID:item.id,role:list.role)
                if visible.abbreviated, visible.values.count > (opts["et-al-use-last"] == "true" ? 1 : 0) {
                    let leading = visible.values.count - (opts["et-al-use-last"] == "true" ? 1 : 0)
                    let candidate = CSLNameExpansion(role:list.role,count:leading+1)
                    var candidates = nameExpansionCandidates[item.id] ?? []
                    if let index = candidates.firstIndex(where:{ $0.role == list.role }) {
                        candidates[index].count = min(candidates[index].count,candidate.count)
                    } else { candidates.append(candidate) }
                    nameExpansionCandidates[item.id] = candidates
                }
            }
        }
        let identity: CSLBibliographyNameIdentity? = renderingBibliography && !sortingNames ? .names(lists.map { list in
            abbreviatedNames(list.values,options:opts,itemID:item.id,role:list.role).values.map(CSLBibliographyNameIdentity.canonicalName)
        }) : nil
        let firstEligible = renderingBibliography && !sortingNames && !sawBibliographyNames && !plannedBibliographyNames
        let replacements = firstEligible ? bibliographyNameReplacements(identity) : []
        let hasReplacements = replacements.contains { !$0.isEmpty }
        if opts["form"] == "count" {
            if firstEligible { plannedBibliographyNames = true; currentBibliographyNames = identity }
            let count = String(lists.reduce(0) { $0 + abbreviatedNames($1.values,options:opts,itemID:item.id,role:$1.role).values.count })
            var result = CSLFragment(nodes:[.text(count,span:nil)],variable:true,present:true,sortKey:sortingNames ? [count] : nil)
            result.renderedVariables = Set(lists.flatMap(\.variables))
            result.bibliographyNameIdentity = identity
            return sortingNames ? result : try decorated(result,node:name,item:item)
        }
        var fragments: [CSLFragment] = []
        for (index,list) in lists.enumerated() {
            let replacing = index < replacements.count ? replacements[index] : []
            var fragment = try nameList(list.values,role:list.role,node:node,item:item,options:opts,replacing:replacing)
            if !fragment.plain.isEmpty {
                fragment.renderedVariables = Set(list.variables)
            }
            fragments.append(fragment)
        }
        var result = join(fragments,delimiter:node["delimiter"] ?? options["names-delimiter"] ?? "")
        result.bibliographyNameIdentity = identity
        if firstEligible, !result.plain.isEmpty || !result.label.plainText().isEmpty || hasReplacements {
            plannedBibliographyNames = true; currentBibliographyNames = identity
            replacedBibliographyNames = hasReplacements
            if hasReplacements && substitutionDepth > 0 {
                let variables = Set(lists.flatMap(\.variables))
                suppressedVariables.formUnion(variables); bibliographyConsumedVariables.formUnion(variables)
            }
        }
        return result
    }
    func abbreviatedNames(_ values: [[String:CSLValue]], options: [String:String], itemID: String, role: String) -> (values: [[String:CSLValue]], abbreviated: Bool) {
        let first = abbreviatedNames(values,options:options,subsequent:false,itemID:itemID,role:role)
        guard !sortingNames && !probingBibliographyNames else { return first }
        let later = abbreviatedNames(values,options:options,subsequent:true,itemID:itemID,role:role)
        if probingAmbiguity && !probingGlobalGivenNames { return later.values.count < first.values.count ? later : first }
        return subsequentCitation ? later : first
    }
    func abbreviatedNames(_ values: [[String:CSLValue]], options: [String:String], subsequent: Bool, itemID: String, role: String) -> (values: [[String:CSLValue]], abbreviated: Bool) {
        // Abbreviation requires both resolved settings. A threshold alone must
        // not invent a one-name truncation, including in bibliography probes.
        let minimumValue = (subsequent ? options["et-al-subsequent-min"] : nil) ?? options["et-al-min"]
        let firstValue = (subsequent ? options["et-al-subsequent-use-first"] : nil) ?? options["et-al-use-first"]
        guard let minimum = minimumValue.flatMap(Int.init), let requested = firstValue.flatMap(Int.init) else { return (values,false) }
        // An explicit zero suppresses leading names even if another names
        // element for this role requests disambiguation expansion.
        let firstCount = requested == 0 ? 0 : max(requested,sortingNames ? 0 : expandedNameCounts[itemID]?[role] ?? 0)
        let useLast = options["et-al-use-last"] == "true"
        let abbreviate = minimum > 0 && values.count >= minimum && values.count > firstCount && (!useLast || values.count >= firstCount+2)
        guard abbreviate else { return (values,false) }
        return (Array(values.prefix(firstCount)) + (useLast ? [values.last!] : []),true)
    }
    mutating func nameList(_ input: [[String:CSLValue]], role: String, node: CSLNode, item: CSLCitationItem, options opts: [String:String], replacing: Set<Int> = []) throws -> CSLFragment {
        let name = node.child("name") ?? CSLNode(name:"name",attributes:[:])
        let nameCount = input.count
        let (values,abbreviate) = abbreviatedNames(input,options:opts,itemID:item.id,role:role)
        guard !values.isEmpty else { return .init(variable:true) }
        let useLast = opts["et-al-use-last"] == "true"
        if sortingNames {
            // Macro keys retain the macro's initialization rules, unlike direct
            // variable keys, which compare the complete long-form given names.
            let key = values.flatMap {
                CSLNameParts.sortKey($0,demotion:particleDemotion,short:opts["form"] == "short",
                    initializeWith:opts["initialize-with"],initialize:opts["initialize"] != "false",
                    hyphenate:style.root["initialize-with-hyphen"] != "false")
            }
            return .init(nodes:[.text(CSLNameParts.joined(key),span:nil)],variable:true,present:true,sortKey:key)
        }
        let delimiter = opts["delimiter"] ?? ", "
        var rendered: [CSLFragment] = [], inverted: [Bool] = []
        func plainName(_ text: String) -> CSLFragment { .init(nodes:[.text(text,span:nil)],variable:true,present:!text.isEmpty) }
        for (index,source) in values.enumerated() {
            let value = CSLNameParts.parsed(source)
            let sourceIndex = abbreviate && useLast && index == values.count-1 ? input.count-1 : index
            let slot = CSLGivenSlot(role:role,index:sourceIndex)
            let options = givenOptions(opts,minimum:expandedGivenForms[item.id]?[slot] ?? 0)
            let invert = invertedName(value,options:options,index:index)
            var formatted = try formattedNameParts(value,name:name,options:options,inverted:invert,item:item)
            if probingAmbiguity && style.citation["disambiguate-add-givenname"] == "true" {
                try recordGivenName(value,name:name,options:opts,slot:slot,index:index,item:item,current:formatted)
            }
            formatted.variable = true; formatted.present = !formatted.empty
            rendered.append(formatted); inverted.append(invert)
        }
        if style.inputOptions.contains(.historicalFormatting), replacing.count == rendered.count, !replacing.isEmpty,
           (style.bibliography?["subsequent-author-substitute-rule"] ?? "complete-all") == "complete-all" {
            rendered = [.init(nodes:[.text(style.bibliography!["subsequent-author-substitute"]!,span:nil)],variable:true,present:true)]
            inverted = [false]
        } else if !replacing.isEmpty, let marker = style.bibliography?["subsequent-author-substitute"] {
            for index in replacing where rendered.indices.contains(index) {
                rendered[index] = .init(nodes:[.text(marker,span:nil)],variable:true,present:true)
            }
        }
        var list: CSLFragment
        var etAl: CSLFragment?
        var etAlSeparator = ""
        func needsDelimiter(_ rule: String, count: Int, inverted: Bool) -> Bool {
            rule == "always" || (rule == "contextual" && count > 1) || (rule == "after-inverted-name" && inverted)
        }
        let replacedWholeList = style.inputOptions.contains(.historicalFormatting) && !replacing.isEmpty && replacing.count == values.count &&
            (style.bibliography?["subsequent-author-substitute-rule"] ?? "complete-all") == "complete-all"
        if abbreviate && useLast && !replacedWholeList {
            let last = rendered.removeLast()
            list = rendered.isEmpty ? last : join([join(rendered,delimiter:delimiter),plainName(delimiter+"… "),last],delimiter:"")
        } else if abbreviate && !replacedWholeList {
            list = join(rendered,delimiter:delimiter)
            let rule = node.child("et-al") ?? CSLNode(name:"et-al",attributes:[:])
            let termText = try term(rule["term"] ?? "et-al")
            if !termText.isEmpty {
                etAl = try decorated(.init(nodes:[.text(termText,span:nil)]),node:rule,item:item)
                etAlSeparator = needsDelimiter(opts["delimiter-precedes-et-al"] ?? "contextual",count:rendered.count,inverted:inverted.last ?? false) ? delimiter : CSLNameParts.etAlSpace(termText)
            }
        } else if rendered.count > 1, let and = opts["and"] {
            let last = rendered.removeLast()
            let termText = try term("and",form:and == "symbol" ? "symbol" : "long")
            let space = CSLNameParts.conjunctionSpace(termText)
            let separator = needsDelimiter(opts["delimiter-precedes-last"] ?? "contextual",count:rendered.count,inverted:inverted.dropLast().last ?? false) ? delimiter : space
            let conjunction = separator+termText+space
            list = join([join(rendered,delimiter:delimiter),plainName(conjunction),last],delimiter:"")
        } else { list = join(rendered,delimiter:delimiter) }
        var result: CSLFragment
        if let etAl {
            var attributes = name.attributes
            let prefix = attributes.removeValue(forKey:"prefix"), suffix = attributes.removeValue(forKey:"suffix")
            result = try decorated(list,node:.init(name:"name",attributes:attributes),item:item)
            result.protectedCase.formUnion(etAl.protectedCase.map { $0 + result.plain.count + etAlSeparator.count })
            result.nodes += [.text(etAlSeparator,span:nil)] + etAl.nodes
            var affixes: [String:String] = [:]
            affixes["prefix"] = prefix; affixes["suffix"] = suffix
            result = try decorated(result,node:.init(name:"name",attributes:affixes),item:item)
        } else { result = try decorated(list,node:name,item:item) }
        if let label = node.child("label") {
            let text = termValue(role,form:label["form"] ?? "long",plural:labelPlural(label,contextual:nameCount > 1)) ?? ""
            let fragment = try decorated(.init(nodes:text.isEmpty ? [] : [.text(text,span:nil)]),node:label,item:item)
            let labelIndex = node.children.firstIndex { $0.name == "label" }!
            let nameIndex = node.children.firstIndex { $0.name == "name" }
            if let nameIndex, labelIndex < nameIndex { result = join([fragment,result],delimiter:"") }
            else { result = join([result,fragment],delimiter:"") }
        }
        return result
    }
    func givenOptions(_ options: [String:String], minimum: Int) -> [String:String] {
        guard minimum > 0 else { return options }
        var result = options
        result["form"] = "long"
        if minimum >= 2 { result["initialize"] = "false" }
        return result
    }
    func invertedName(_ value: [String:CSLValue], options: [String:String], index: Int) -> Bool {
        options["form"] != "short" && !CSLNameParts.familyFirst(value) && !CSLNameParts.staticOrdering(value) && value["literal"]?.string == nil && !(value["family"]?.string ?? "").isEmpty &&
            (options["name-as-sort-order"] == "all" || (index == 0 && options["name-as-sort-order"] == "first"))
    }
    mutating func recordGivenName(_ value: [String:CSLValue], name: CSLNode, options: [String:String], slot: CSLGivenSlot, index: Int, item: CSLCitationItem, current: CSLFragment) throws {
        if style.citation["givenname-disambiguation-rule"]?.hasPrefix("primary-name") == true,
           !(givenNameCandidates[item.id] ?? []).isEmpty { return }
        let scope = CSLNode(name:"name",attributes:name.attributes.filter { !["prefix","suffix"].contains($0.key) })
        func signature(_ fragment: CSLFragment) throws -> String {
            try decorated(fragment,node:scope,item:item).plain.lowercased()
        }
        let currentSignature = try signature(current)
        guard value["literal"]?.string == nil, !(value["given"]?.string ?? "").isEmpty else {
            givenNameCandidates[item.id,default:[]].append(.init(slot:slot,signature:currentSignature,full:currentSignature,next:nil))
            return
        }
        let fullOptions = givenOptions(options,minimum:2)
        let full = try formattedNameParts(value,name:name,options:fullOptions,inverted:invertedName(value,options:fullOptions,index:index),item:item)
        let fullIdentity = CSLNameParts.sortKey(value,demotion:particleDemotion).joined(separator:"\u{1f}").lowercased()
        let canInitialize = !(value["family"]?.string ?? "").isEmpty && options["initialize-with"] != nil && options["initialize"] != "false"
        let baseline = options["form"] == "short" ? 0 : canInitialize ? 1 : 2
        let level = max(baseline,expandedGivenForms[item.id]?[slot] ?? 0)
        var next: Int?
        let initialsOnly = style.citation["givenname-disambiguation-rule"]?.hasSuffix("-with-initials") == true
        if level < 2 && (!initialsOnly || (level == 0 && canInitialize)) {
            let candidate = level == 0 && canInitialize ? 1 : 2
            let nextOptions = givenOptions(options,minimum:candidate)
            let nextValue = candidate == 2 ? full : try formattedNameParts(value,name:name,options:nextOptions,inverted:invertedName(value,options:nextOptions,index:index),item:item)
            if try signature(nextValue) != currentSignature { next = candidate }
        }
        givenNameCandidates[item.id,default:[]].append(.init(slot:slot,signature:currentSignature,full:fullIdentity,next:next))
    }
    /// Font/case scope and affix scope differ for particles and suffixes.
    mutating func formattedNameParts(_ value: [String:CSLValue], name: CSLNode, options: [String:String], inverted: Bool, item: CSLCitationItem) throws -> CSLFragment {
        let givenRule = name.children.first { $0["name"] == "given" }
        let familyRule = name.children.first { $0["name"] == "family" }
        func attributes(_ rule: CSLNode?, affixes: Bool) -> [String:String] {
            rule?.attributes.filter { affixes ? ["prefix","suffix"].contains($0.key) : !["name","prefix","suffix"].contains($0.key) } ?? [:]
        }
        func combine(_ parts: [CSLFragment]) -> CSLFragment {
            parts.filter { !$0.empty }.reduce(CSLFragment()) { result,part in
                let last = result.plain.last
                let tight = last == nil || last!.isWhitespace || "-'’".contains(last!)
                return join([result,part],delimiter:tight ? "" : " ")
            }
        }
        func affixed(_ value: CSLFragment, _ rule: CSLNode?) throws -> CSLFragment {
            try decorated(value,node:.init(name:"name-part",attributes:attributes(rule,affixes:true)),item:item)
        }
        func part(_ text: String, _ rule: CSLNode?) throws -> CSLFragment {
            guard !text.isEmpty else { return .init() }
            let input = try richLiteral(text,personalName:value["literal"]?.string == nil)
            return try decorated(input,node:.init(name:"name-part",attributes:attributes(rule,affixes:false)),item:item)
        }
        if let literal = value["literal"]?.string { return try part(literal,familyRule) }
        guard value["family"]?.string != nil || value["given"]?.string != nil else { throw CSLError("CSL name in \(item.id) needs family, given or literal.") }
        let family = value["family"]?.string ?? ""
        let given = value["given"]?.string ?? ""
        let particle = value["non-dropping-particle"]?.string ?? ""
        let dropping = value["dropping-particle"]?.string ?? ""
        let suffix = value["suffix"]?.string ?? ""
        let familyPart = try part(family,familyRule), particlePart = try part(particle,familyRule)
        if CSLNameParts.familyFirst(value) {
            let surname = try affixed(familyPart,familyRule)
            if options["form"] == "short" { return surname }
            return try join([surname,affixed(part(given,givenRule),givenRule)],delimiter:"")
        }
        if options["form"] == "short" { return try affixed(combine([particlePart,familyPart]),familyRule) }
        var givenPart = try richLiteral(given,personalName:true)
        if !family.isEmpty, let terminator = options["initialize-with"] {
            givenPart.nodes = CSLNameInitialization.apply(givenPart.nodes,protectedCase:&givenPart.protectedCase,with:terminator,initialize:options["initialize"] != "false",hyphenate:style.root["initialize-with-hyphen"] != "false")
        }
        givenPart = try decorated(givenPart,node:.init(name:"name-part",attributes:attributes(givenRule,affixes:false)),item:item)
        let droppingPart = try part(dropping,givenRule)
        let suffixPart = try part(suffix,nil)
        if CSLNameParts.staticOrdering(value) {
            let surname = try affixed(combine([particlePart,familyPart]),familyRule)
            let personal = try affixed(combine([givenPart,droppingPart]),givenRule)
            var result = combine([surname,personal])
            if !suffix.isEmpty {
                result = join([result,suffixPart],delimiter:CSLInputFlag.isTrue(value["comma-suffix"]) ? ", " : " ")
            }
            return result
        }
        if inverted {
            let demote = particleDemotion == "display-and-sort"
            let surname = try affixed(combine(demote ? [familyPart] : [particlePart,familyPart]),familyRule)
            let first = try affixed(combine([givenPart,droppingPart]+(demote ? [particlePart] : [])),givenRule)
            let separator = options["sort-separator"] ?? ", "
            return join([surname,first,suffixPart],delimiter:separator)
        }
        var surname = combine([droppingPart,particlePart,familyPart])
        if !suffix.isEmpty {
            surname = join([surname,suffixPart],delimiter:CSLInputFlag.isTrue(value["comma-suffix"]) ? ", " : " ")
        }
        return try combine([affixed(givenPart,givenRule),affixed(surname,familyRule)])
    }

    mutating func date(_ node: CSLNode, item: CSLCitationItem, options: [String:String]) throws -> CSLFragment {
        guard let date = catalog[item.id]?[node["variable"]!]?.object else { return .init(variable:true) }
        if let literal = CSLDateContent.literalForRendering(date) {
            return literal.isEmpty ? .init(variable:true) : .init(nodes:[.text(literal,span:nil)],variable:true,present:true)
        }
        if CSLDateContent.emptyForRendering(date) { return .init(variable:true) }
        var rules = node.children
        var delimiter = node["delimiter"] ?? ""
        var template: CSLNode?
        if let form = node["form"] {
            guard let format = style.dateFormats[form] else { throw CSLError("Missing CSL locale date format \(form).") }
            template = format
            let selected = Set((node["date-parts"] ?? "year-month-day").split(separator:"-").map(String.init))
            rules = format.children.filter { selected.contains($0["name"] ?? "") }.map { rule in
                let override = node.children.first { $0["name"] == rule["name"] }
                return CSLNode(name:"date-part",attributes:rule.attributes.merging(override?.attributes ?? [:],uniquingKeysWith: { _,new in new }))
            }
            delimiter = format["delimiter"] ?? ""
        }
        guard let ranges = date["date-parts"]?.array, (1...2).contains(ranges.count), !rules.isEmpty else {
            throw CSLError("CSL dates currently require date-parts and explicit date-part rules (\(item.id)).")
        }
        var endpoints: [[CSLFragment]] = []
        var dateValues: [[Int]] = []
        for range in ranges {
            guard var parts = CSLDateContent.components(range) else { throw CSLError("Invalid CSL date-parts in \(item.id).") }
            let suppliedValues = parts.compactMap { $0.scalar.flatMap(Int.init) }
            if CSLDateSort.isOpen(suppliedValues,endpointCount:ranges.count) {
                dateValues.append([0])
                endpoints.append(rules.map { _ in .init() })
                continue
            }
            var literalSeason: String?
            if parts.count == 1, let value = date["season"] {
                if let season = value.scalar.flatMap(Int.init) {
                    guard (1...4).contains(season) else { throw CSLError("Invalid CSL season in \(item.id).") }
                    parts.append(.string(String(20+season)))
                } else if let label = value.string, !label.isEmpty {
                    // A named season is explicit input text, not a calendar
                    // month or a locale term. Keep the sort precision at year.
                    literalSeason = label
                } else { throw CSLError("Invalid CSL season in \(item.id).") }
            }
            var values = parts.compactMap { $0.scalar.flatMap(Int.init) }
            if values.count > 1, let season = CSLSeasons.index(values[1],historical:style.inputOptions.contains(.historicalFormatting)) { values[1] = 20+season }
            dateValues.append(values)
            var fragments: [CSLFragment] = []
            for rule in rules {
                guard let index = ["year":0,"month":1,"day":2][rule["name"] ?? ""] else { throw CSLError("Invalid CSL date rule.") }
                if index == 1, let label = literalSeason {
                    fragments.append(.init(nodes:[.text(label,span:nil)],variable:true,present:true))
                    continue
                }
                guard index < parts.count, let raw = parts[index].scalar, let number = Int(raw) else { fragments.append(.init()); continue }
                var text = raw
                let season = index == 1 ? CSLSeasons.index(number,historical:style.inputOptions.contains(.historicalFormatting)) : nil
                let form = rule["form"] ?? (index == 2 ? "numeric" : "long")
                if index == 0 {
                    if form == "short" {
                        let digits = String(number.magnitude % 100)
                        text = digits.count < 2 ? "0"+digits : digits
                    } else if number < 0 { text = String(number.magnitude) }
                    if !sortingNames {
                        if number < 0 { text += try term("bc") }
                        else if (1...999).contains(number) { text += try term("ad") }
                    }
                }
                if index == 1 {
                    if let season {
                        text = try term(String(format:"season-%02d",season),form:form == "short" ? "short" : "long")
                    } else {
                        guard (1...12).contains(number) else {
                            if style.inputOptions.contains(.historicalFormatting) { fragments.append(.init()); continue }
                            throw CSLError("Invalid CSL month in \(item.id).")
                        }
                        if form == "long" || form == "short" { text = try term(String(format:"month-%02d",number),form:form) }
                    }
                }
                if index == 2 && !(1...31).contains(number) {
                    if style.inputOptions.contains(.historicalFormatting) { fragments.append(.init()); continue }
                    throw CSLError("Invalid CSL day in \(item.id).")
                }
                if index == 2 && form == "ordinal" {
                    let month = parts.count > 1 ? parts[1].scalar.flatMap(Int.init) : nil
                    text = style.localeRules.day(number,month:month)
                }
                if form == "numeric-leading-zeros", season == nil { text = String(format:"%02d",number) }
                fragments.append(.init(nodes:text.isEmpty ? [] : [.text(text,span:nil)],variable:true,present:!text.isEmpty))
            }
            endpoints.append(fragments)
        }
        if sortingNames {
            guard endpoints.contains(where:{ $0.contains(where:{ $0.present }) }) else { return .init(variable:true) }
            let selected = Set(rules.compactMap { ["year":0,"month":1,"day":2][$0["name"] ?? ""] })
            let key = CSLDateSort.key(dateValues,selected:selected)
            return .init(nodes:[.text(key.joined(separator:" "),span:nil)],variable:true,present:!key.isEmpty,sortKey:key)
        }
        // Keep the source year separate from visible strings, including short
        // year forms and era labels. Ranged dates are not suffix-only candidates.
        var yearKey: CSLCitationYear?
        if endpoints.count == 1, let year = dateValues[0].first {
            let rendered = rules.indices.filter { rules[$0]["name"] == "year" }.map { endpoints[0][$0].plain }.joined(separator:"|")
            if !rendered.isEmpty { yearKey = .init(variable:node["variable"]!,value:year,rendered:rendered) }
        }
        func segment(_ endpoint: Int, _ indices: [Int], trimPrefix: Bool = false, trimSuffix: Bool = false) throws -> CSLFragment {
            let visible = indices.filter { !endpoints[endpoint][$0].empty }
            return join(try visible.map { index in
                var attrs = rules[index].attributes
                if trimPrefix && index == visible.first { attrs.removeValue(forKey:"prefix") }
                if trimSuffix && index == visible.last { attrs.removeValue(forKey:"suffix") }
                var part = endpoints[endpoint][index]
                if rules[index]["name"] == "year" {
                    let omit = !citationYearOmitted && yearKey != nil && yearKey == omittedCitationYear
                    if omit {
                        part.nodes = []
                        // Implicit suffixes occupy the year's semantic slot and
                        // retain its date-part formatting. Explicit calls render separately.
                        if !explicitYearSuffix, !yearSuffixConsumed, yearSuffixNumbers[item.id] != nil {
                            part.nodes = [.text(yearSuffix(item.id),span:nil)]
                            part.renderedYearSuffix = true
                            yearSuffixConsumed = true
                        }
                        citationYearOmitted = true
                    } else { appendImplicitYearSuffix(to:&part,item:item) }
                }
                return try decorated(part,node:.init(name:"date-part",attributes:attrs),item:item)
            },delimiter:delimiter)
        }
        let indices = Array(rules.indices)
        var result: CSLFragment
        if endpoints.count == 1 { result = try segment(0,indices) }
        else if dateValues.contains(where:{ CSLDateSort.isOpen($0,endpointCount:dateValues.count) }) {
            let openStart = CSLDateSort.isOpen(dateValues[0],endpointCount:dateValues.count)
            let openEnd = CSLDateSort.isOpen(dateValues[1],endpointCount:dateValues.count)
            let concrete = openStart ? 1 : 0
            result = try segment(concrete,indices,trimPrefix:openStart,trimSuffix:openEnd)
            if !result.empty {
                let ranks = ["year":0,"month":1,"day":2]
                let largest = indices.filter { !endpoints[concrete][$0].empty }.min { ranks[rules[$0]["name"]!]! < ranks[rules[$1]["name"]!]! }
                let rangeDelimiter = largest.flatMap { rules[$0]["range-delimiter"] } ?? "–"
                if openStart { result = join([.init(nodes:[.text(rangeDelimiter,span:nil)]),result],delimiter:"") }
                else { append(rangeDelimiter,to:&result) }
            }
        }
        else {
            let ranks = rules.map { ["year":0,"month":1,"day":2][$0["name"] ?? ""]! }
            let differing = ranks.filter { rank in
                let a = rank < dateValues[0].count ? dateValues[0][rank] : nil
                let b = rank < dateValues[1].count ? dateValues[1][rank] : nil
                return a != b
            }.min()
            let rangeDelimiter = differing.flatMap { rank in
                rules.first { $0["name"] == ["year","month","day"][rank] }?["range-delimiter"]
            } ?? "–"
            let unequalPrecision = ranks.contains { rank in
                dateValues[0].indices.contains(rank) != dateValues[1].indices.contains(rank)
            }
            if differing != nil, unequalPrecision {
                // Preserve both endpoints when a selected part is missing.
                // Omitted source parts must not prevent ordinary compaction.
                result = join([try segment(0,indices),try segment(1,indices)],delimiter:rangeDelimiter)
            } else if let differing {
                let varying = indices.filter { ranks[$0] >= differing }
                let first = varying.min()!, last = varying.max()!
                let middle = join([try segment(0,Array(first...last),trimSuffix:true),
                                   try segment(1,Array(first...last),trimPrefix:true)],delimiter:rangeDelimiter)
                result = join([try segment(0,Array(0..<first)),middle,
                               try segment(1,Array((last+1)..<rules.count))],delimiter:delimiter)
            } else { result = try segment(0,indices) }
        }
        // A date call remains a variable even when its selected parts produce
        // nothing, so enclosing groups suppress their descriptive text/affixes.
        result.variable = true
        result.present = !result.empty
        if !result.empty { result.citationYear = yearKey }
        return try template.map { try decorated(result,node:$0,item:item) } ?? result
    }
    func decorated(_ value: CSLFragment, node: CSLNode, depth: Int? = nil, item: CSLCitationItem? = nil) throws -> CSLFragment {
        guard !value.empty else { return value }
        var value = value
        func affixes(_ value: inout CSLFragment) {
            guard !value.nodes.isEmpty else { return }
            if let prefix = node["prefix"], !prefix.isEmpty {
                prependStyleAffix(prefix,to:&value)
            }
            if let suffix = node["suffix"], !suffix.isEmpty { append(suffix,to:&value) }
        }
        // Unlike other rendering elements, layout affixes are within its styles.
        if node.name == "layout" { affixes(&value) }
        if node["text-case"] != nil { value.initialTerm = nil }
        if node["strip-periods"] == "true", let index = value.initialTerm {
            value.initialTerm = index - value.plain.prefix(index).filter { $0 == "." }.count
        }
        let language = item.flatMap { catalog[$0.id]?["language"]?.string }
        let caseLocale = Locale(identifier:language.flatMap { $0.isEmpty ? nil : $0 } ?? style.locale)
        let wordForm = node["text-case"].flatMap(CSLWordCase.Form.init(rawValue:))
        if wordForm == nil && (node["text-case"] != nil || node["strip-periods"] == "true") {
            var sourceOffset = 0, outputOffset = 0
            var protection = Set<Int>()
            func transform(_ nodes: [AdocInline]) -> [AdocInline] {
                nodes.map { inline in
                    switch inline {
                    case .text(let text,let span):
                        let chars = Array(text)
                        var result = "", start = 0
                        while start < chars.count {
                            let protected = value.protectedCase.contains(sourceOffset+start)
                            var end = start+1
                            while end < chars.count && value.protectedCase.contains(sourceOffset+end) == protected { end += 1 }
                            var part = String(chars[start..<end])
                            if node["strip-periods"] == "true" { part = part.replacingOccurrences(of:".",with:"") }
                            if !protected {
                                switch node["text-case"] {
                                case "uppercase": part = part.uppercased(with:caseLocale)
                                case "lowercase": part = part.lowercased(with:caseLocale)
                                default: break
                                }
                            }
                            if protected { protection.formUnion(outputOffset..<(outputOffset+part.count)) }
                            result += part; outputOffset += part.count; start = end
                        }
                        sourceOffset += chars.count
                        return .text(result,span:span)
                    case .strong(let xs,let span): return .strong(transform(xs),span:span)
                    case .styled(let xs,let style,let span): return .styled(transform(xs),style:style,span:span)
                    case .emphasis(let xs,let span): return .emphasis(transform(xs),span:span)
                    case .superscript(let xs,let span): return .superscript(transform(xs),span:span)
                    case .subscript(let xs,let span): return .subscript(transform(xs),span:span)
                    case .link(let target,let xs,let span): return .link(target:target,text:transform(xs),span:span)
                    case .xref(let target,let xs,let span): return .xref(target:target,text:transform(xs),span:span)
                    default:
                        let count = [inline].plainText().count
                        for n in 0..<count where value.protectedCase.contains(sourceOffset+n) { protection.insert(outputOffset+n) }
                        sourceOffset += count; outputOffset += count; return inline
                    }
                }
            }
            value.nodes = transform(value.nodes)
            value.protectedCase = protection
        }
        if let wordForm {
            let enabled = wordForm != .title || CSLWordCase.isEnglish(language:language,defaultLocale:style.root["default-locale"])
            value.nodes = CSLWordCase.apply(value.nodes,protectedCase:&value.protectedCase,form:enabled ? wordForm : nil,stripPeriods:node["strip-periods"] == "true",locale:caseLocale,historical:style.inputOptions.contains(.historicalTextCase),additionalStopWords:style.additionalTitleStopWords)
        }
        if node["font-style"] == "normal" { value.nodes = [.styled(value.nodes,style:.init(italic:.off),span:nil)] }
        if node["font-weight"] == "normal" { value.nodes = [.styled(value.nodes,style:.init(bold:.off),span:nil)] }
        if let variant = node["font-variant"] { value.nodes = [.styled(value.nodes,style:.init(smallCaps:variant == "small-caps" ? .on : .off),span:nil)] }
        if node["font-style"] == "oblique" { value.nodes = [.styled(value.nodes,style:.init(slant:.oblique),span:nil)] }
        if node["font-style"] == "italic" { value.nodes = [.emphasis(value.nodes,span:nil)] }
        if node["font-weight"] == "light" { value.nodes = [.styled(value.nodes,style:.init(weight:.light),span:nil)] }
        if node["font-weight"] == "bold" { value.nodes = [.strong(value.nodes,span:nil)] }
        if let decoration = node["text-decoration"] { value.nodes = [.styled(value.nodes,style:.init(underline:decoration == "underline" ? .on : .off),span:nil)] }
        if node["vertical-align"] == "baseline" { value.nodes = [.styled(value.nodes,style:.init(verticalAlignment:.baseline),span:nil)] }
        if node["vertical-align"] == "sup" { value.nodes = [.superscript(value.nodes,span:nil)] }
        if node["vertical-align"] == "sub" { value.nodes = [.subscript(value.nodes,span:nil)] }
        if !sortingNames, node["quotes"] == "true" {
            value = try wrapQuote(value,depth:depth ?? quoteDepth)
        }
        if node.name != "layout" { affixes(&value) }
        if node["display"] == "left-margin", !ignoringBibliographyDisplay, !sortingNames {
            guard value.label.isEmpty else { throw CSLError("Nested CSL margin labels are unsupported.") }
            value.label = value.nodes; value.labelProtectedCase = value.protectedCase
            value.labelQuoteBoundary = value.quoteBoundary
            value.nodes = []; value.protectedCase = []; value.quoteBoundary = nil
        }
        return value
    }
}
