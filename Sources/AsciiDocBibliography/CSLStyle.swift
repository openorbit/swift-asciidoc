// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore
#if canImport(FoundationXML)
import FoundationXML
#endif

struct CSLNode: Sendable {
    let name: String
    let attributes: [String: String]
    var children: [CSLNode] = []
    var text = ""
    subscript(_ key: String) -> String? { attributes[key] }
    func child(_ name: String) -> CSLNode? { children.first { $0.name == name } }
}

/// Preserve container scope until fields have been evaluated for one item.
indirect enum CSLBibliographyLayoutNode {
    case field(CSLNode)
    case container(CSLNode, [CSLBibliographyLayoutNode])
    case conditional(CSLNode, [(CSLNode, [CSLBibliographyLayoutNode])])
}

/// An in-process CSL 1.0 style interpreter. Unsupported rules are rejected on
/// loading, including rules on branches that happen not to be rendered.
public struct CSLStyle: Sendable {
    public enum CitationClass: String, Sendable { case inText = "in-text", note }
    let root: CSLNode
    let macros: [String: CSLNode]
    let citation: CSLNode
    let bibliography: CSLNode?
    let terms: [String: String]
    let dateFormats: [String: CSLNode]
    let localeRules: CSLLocaleRules
    public let locale: String
    public let citationClass: CitationClass
    public enum NameParsing: Sendable, Equatable {
        /// Infer particles only when the name explicitly opts in.
        case explicit
        /// Infer particles in legacy names unless the name explicitly opts out.
        case automatic
    }
    public let nameParsing: NameParsing
    public enum PageRangeNormalization: Sendable, Equatable {
        /// Current CSL: normalize pages when page-range-format is supplied.
        case whenFormatted
        /// Older citeproc styles normalize page delimiters without abbreviation.
        case always
    }
    public let pageRangeNormalization: PageRangeNormalization
    /// Independent opt-ins for historical citeproc input conventions.
    public struct InputOptions: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        /// Interpret cs:text value markup and balanced quotes as input syntax.
        public static let richStyleLiterals = Self(rawValue:1 << 0)
        /// Curve unpaired prose apostrophes, excluding measurement/tag syntax.
        public static let curveUnmatchedApostrophes = Self(rawValue:1 << 1)
        /// Render cs:number source tags literally after one entity decode.
        public static let literalNumberMarkup = Self(rawValue:1 << 2)
        /// Extend nodecor font resets to protect the enclosed input's case.
        public static let nodecorProtectsCase = Self(rawValue:1 << 3)
        /// Use historical title/sentence casing, retaining uppercase titles and lone Greek symbols.
        public static let historicalTextCase = Self(rawValue:1 << 4)
        /// Use a known base locale for well-formed private-use locale tags.
        public static let privateLocaleFallback = Self(rawValue:1 << 5)
        /// Import recognized newline-separated metadata directives from the note field.
        public static let noteFieldDirectives = Self(rawValue:1 << 6)
        /// Preserve the formatting conventions of the pinned citeproc fixture generation.
        public static let historicalFormatting = Self(rawValue:1 << 7)
    }
    public let inputOptions: InputOptions
    /// Caller-supplied additions to English title casing; canonicalized to lowercase.
    public let additionalTitleStopWords: Set<String>
    public var hasBibliography: Bool { bibliography != nil }
    public var alignment: AdocBibliographyPresentation.Alignment? { bibliography?["second-field-align"].flatMap(AdocBibliographyPresentation.Alignment.init(rawValue:)) }
    public var hangingIndent: Bool { bibliography?["hanging-indent"] == "true" }
    public var lineSpacing: Double { Double(bibliography?["line-spacing"] ?? "1")! }
    public var entrySpacing: Double { Double(bibliography?["entry-spacing"] ?? "1")! }

    static let boundedIntegerOptions = ["names-min","names-use-first","line-spacing","entry-spacing","et-al-min","et-al-use-first","et-al-subsequent-min","et-al-subsequent-use-first"]
    static let bundledLocales: Set<String> = ["en-US","en-GB","fr-FR","fr-CA","de-DE","de-AT","de-CH","da-DK","sv-SE","nb-NO","nn-NO","fi-FI","is-IS","el-GR","ro-RO","pt-PT","pt-BR","zh-CN","zh-TW","km-KH","ar","es-ES","it-IT","nl-NL","cs-CZ","pl-PL","sk-SK","tr-TR"]
    static let primaryDialects = ["en":"en-US","fr":"fr-FR","de":"de-DE","da":"da-DK","sv":"sv-SE","nb":"nb-NO","nn":"nn-NO","fi":"fi-FI","is":"is-IS","el":"el-GR","ro":"ro-RO","pt":"pt-PT","zh":"zh-CN","km":"km-KH","ar":"ar","es":"es-ES","it":"it-IT","nl":"nl-NL","cs":"cs-CZ","pl":"pl-PL","sk":"sk-SK","tr":"tr-TR"]

    private static func privateLocaleBase(_ locale: String) -> String? {
        let parts = locale.split(separator:"-",omittingEmptySubsequences:false).map(String.init)
        guard let marker = parts.firstIndex(where:{ $0.lowercased() == "x" }), (1...2).contains(marker), marker+1 < parts.count,
              parts[(marker+1)...].allSatisfy({ (1...8).contains($0.utf8.count) && $0.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) }),
              (2...3).contains(parts[0].utf8.count), parts[0].allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        var base = parts[0].lowercased()
        if marker == 2 {
            guard parts[1].utf8.count == 2, parts[1].allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
            base += "-"+parts[1].uppercased()
        }
        let dialect = primaryDialects[base] ?? base
        return bundledLocales.contains(dialect) ? dialect : nil
    }

    /// Resolve a dependent style's parent URI through caller-supplied data.
    /// The resolver is called once, only for dependent styles; no I/O is implicit.
    public init(xml: String, locale: String? = nil, localeXML: String? = nil, parentStyleResolver: ((String) throws -> String)? = nil) throws {
        try self.init(xml:xml,locale:locale,localeXML:localeXML,nameParsing:.explicit,parentStyleResolver:parentStyleResolver)
    }
    public init(xml: String, locale: String? = nil, localeXML: String? = nil, nameParsing: NameParsing,
                parentStyleResolver: ((String) throws -> String)? = nil) throws {
        try self.init(xml:xml,locale:locale,localeXML:localeXML,nameParsing:nameParsing,
                      pageRangeNormalization:.whenFormatted,parentStyleResolver:parentStyleResolver)
    }
    public init(xml: String, locale: String? = nil, localeXML: String? = nil, nameParsing: NameParsing = .explicit,
                pageRangeNormalization: PageRangeNormalization,
                parentStyleResolver: ((String) throws -> String)? = nil) throws {
        try self.init(xml:xml,locale:locale,localeXML:localeXML,nameParsing:nameParsing,
                      pageRangeNormalization:pageRangeNormalization,inputOptions:[],parentStyleResolver:parentStyleResolver)
    }
    public init(xml: String, locale: String? = nil, localeXML: String? = nil, nameParsing: NameParsing = .explicit,
                pageRangeNormalization: PageRangeNormalization = .whenFormatted, inputOptions: InputOptions,
                parentStyleResolver: ((String) throws -> String)? = nil) throws {
        try self.init(xml:xml,locale:locale,localeXML:localeXML,nameParsing:nameParsing,
                      pageRangeNormalization:pageRangeNormalization,inputOptions:inputOptions,
                      additionalTitleStopWords:[],parentStyleResolver:parentStyleResolver)
    }
    public init(xml: String, locale: String? = nil, localeXML: String? = nil, nameParsing: NameParsing = .explicit,
                pageRangeNormalization: PageRangeNormalization = .whenFormatted, inputOptions: InputOptions = [],
                additionalTitleStopWords: Set<String>, parentStyleResolver: ((String) throws -> String)? = nil) throws {
        self.nameParsing = nameParsing
        self.pageRangeNormalization = pageRangeNormalization
        self.inputOptions = inputOptions
        self.additionalTitleStopWords = Set(additionalTitleStopWords.map { $0.lowercased().replacingOccurrences(of:"’",with:"'") })
        root = try Self.resolvedRoot(xml:xml,parentStyleResolver:parentStyleResolver)
        guard root.name == "style", root["version"] == "1.0",
              let citationClass = root["class"].flatMap(CitationClass.init(rawValue:)),
              root.children.filter({ $0.name == "citation" }).count == 1,
              let citation = root.child("citation"), citation.children.filter({ $0.name == "layout" }).count == 1,
              root.children.filter({ $0.name == "bibliography" }).count <= 1 else {
            throw CSLError("CSL requires an independent version=1.0 style with class=in-text or note and one citation layout.")
        }
        let bibliography = root.child("bibliography")
        if let bibliography, bibliography.children.filter({ $0.name == "layout" }).count != 1 {
            throw CSLError("A CSL bibliography element requires exactly one layout.")
        }
        self.citation = citation; self.bibliography = bibliography
        self.citationClass = citationClass
        let locale = locale ?? root["default-locale"] ?? "en-US"
        let dialect = Self.primaryDialects[locale] ?? locale
        let privateBase = inputOptions.contains(.privateLocaleFallback) ? Self.privateLocaleBase(dialect) : nil
        let lookupDialect = privateBase ?? dialect
        self.locale = locale
        var macros: [String: CSLNode] = [:]
        for macro in root.children where macro.name == "macro" {
            guard let name = macro["name"], macros[name] == nil else { throw CSLError("Duplicate or unnamed CSL macro.") }
            macros[name] = macro
        }
        self.macros = macros
        var terms = Self.englishTerms
        var dateFormats = Self.englishDates
        var localeRules = CSLLocaleRules()
        let language = lookupDialect.split(separator:"-").first.map(String.init) ?? lookupDialect
        let primary = Self.primaryDialects[language]
        let simpleSelection = dialect.range(of:#"\A[a-z]{2,3}(?:-[A-Z]{2})?\z"#,options:.regularExpression) != nil
        var localeSources: [CSLNode] = [try Self.bundledLocale("en-US")]
        let selectedLocale: CSLNode?
        if let localeXML {
            let node = try CSLXML.parse(localeXML)
            guard node.name == "locale", node["xml:lang"] == locale || node["xml:lang"] == dialect else { throw CSLError("CSL locale XML must match \(locale).") }
            selectedLocale = node
        } else if lookupDialect == "en-US" {
            selectedLocale = nil // The complete English base is already loaded.
        } else if Self.bundledLocales.contains(lookupDialect) {
            selectedLocale = try Self.bundledLocale(lookupDialect)
        } else if simpleSelection {
            // Missing locale files do not block in-style localization. Each
            // missing unit falls through the primary dialect to US English.
            selectedLocale = nil
        } else {
            throw CSLError("Supply locale XML for CSL locale \(locale). Built-in locales are en-US (en), \(Self.bundledLocales.filter({ $0 != "en-US" }).sorted().joined(separator:", ")). Language aliases: \(Self.primaryDialects.keys.sorted().joined(separator:", ")).")
        }
        // A dialect's missing units inherit from its primary locale. An
        // explicit dialect file replaces the bundled dialect, retaining this
        // primary fallback; an explicit non-US primary file replaces that
        // primary. The complete English base remains beneath all selections.
        if let primary, (primary != lookupDialect || (privateBase != nil && localeXML != nil)), primary != "en-US", Self.bundledLocales.contains(primary) {
            localeSources.append(try Self.bundledLocale(primary))
        }
        if let selectedLocale { localeSources.append(selectedLocale) }
        for (index,node) in localeSources.enumerated() {
            try Self.readLocale(node, terms: &terms, dates: &dateFormats, localeRules: &localeRules)
            if index == 0 {
                // Add the complete English vocabulary while retaining existing
                // core spellings and date formats. Higher-priority locale files
                // and in-style units can still replace each definition normally.
                for (key,value) in Self.englishTerms {
                    terms[key] = value
                    if !key.hasSuffix(":plural"), Self.englishTerms[key+":plural"] == nil {
                        terms[key+":plural"] = value
                    }
                }
                dateFormats = Self.englishDates
            }
        }
        // Apply generic overrides before language and exact-dialect overrides,
        // independently of their order in the style file.
        var overrideLanguages: [String?] = [nil, language]
        if lookupDialect != language { overrideLanguages.append(lookupDialect) }
        if dialect != lookupDialect { overrideLanguages.append(dialect) }
        for language in overrideLanguages {
            for node in root.children where node.name == "locale" &&
                (privateBase == nil ? node["xml:lang"] == language : node["xml:lang"]?.lowercased() == language?.lowercased()) {
                try Self.readLocale(node, terms: &terms, dates: &dateFormats, localeRules: &localeRules)
            }
        }
        if inputOptions.contains(.historicalFormatting) {
            terms = terms.mapValues { $0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "" : $0 }
        }
        self.terms = terms
        self.dateFormats = dateFormats
        self.localeRules = localeRules
        try validate(root)
        for date in dateFormats.values { try validate(date,parent:"locale") }
        for node in localeSources {
            for date in node.children where date.name == "date" { try validate(date,parent:"locale") }
        }
        var checked = Set<String>()
        try checkMacros(root, stack: [], checked: &checked)
        _ = try bibliographyBlockNodes()
    }

    private static func resolvedRoot(xml: String, parentStyleResolver: ((String) throws -> String)?) throws -> CSLNode {
        let dependent = try CSLXML.parse(xml)
        func parentLinks(_ root: CSLNode) -> [CSLNode] {
            root.children.filter { $0.name == "info" }.flatMap(\.children).filter { $0.name == "link" && $0["rel"] == "independent-parent" }
        }
        let links = parentLinks(dependent)
        guard !links.isEmpty else { return dependent }
        guard dependent.name == "style", dependent["version"] == "1.0",
              dependent.children.count == 1, dependent.children[0].name == "info",
              links.count == 1, let href = links[0]["href"], !href.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              !dependent.children[0].children.contains(where: { $0.name == "link" && $0["rel"] == "template" }) else {
            throw CSLError("A dependent CSL style requires version=1.0, only info metadata, and exactly one nonempty independent-parent link; template links are not allowed.")
        }
        guard let parentStyleResolver else {
            throw CSLError("Dependent CSL styles require a parentStyleResolver or a local csl-parent-style file (\(href)).")
        }
        let parent = try CSLXML.parse(parentStyleResolver(href))
        guard parent.name == "style", parent["version"] == "1.0", parentLinks(parent).isEmpty else {
            throw CSLError("A dependent CSL style's parent must be an independent version=1.0 style; parent chains are not allowed.")
        }
        // All child options except default-locale are ignored by CSL. Keep the
        // parent's formatting tree intact and apply the one permitted override.
        var attributes = parent.attributes
        if let locale = dependent["default-locale"] { attributes["default-locale"] = locale }
        return CSLNode(name:parent.name,attributes:attributes,children:parent.children,text:parent.text)
    }
    /// Compile bounded display fields, retaining group, macro and branch scopes.
    func bibliographyBlockNodes() throws -> [CSLBibliographyLayoutNode]? {
        guard let bibliography, let layout = bibliography.child("layout") else { return nil }
        var blockCache: [String:Bool] = [:], displayCache: [String:Bool] = [:]
        func containsBlock(_ node: CSLNode) -> Bool {
            if ["block","indent"].contains(node["display"] ?? "") || node.children.contains(where:containsBlock) { return true }
            guard let name = node["macro"], let macro = macros[name] else { return false }
            if let cached = blockCache[name] { return cached }
            let result = containsBlock(macro); blockCache[name] = result
            return result
        }
        guard containsBlock(layout) || bibliography["second-field-align"] == "margin" else { return nil }
        guard Set(layout.attributes.keys).isSubset(of:["prefix","suffix","delimiter","font-style","font-weight","font-variant","text-decoration","vertical-align","strip-periods","text-case","quotes"]) else {
            throw CSLError("CSL block layouts require supported layout fonts, affixes, casing and quotes.")
        }
        func containsDisplay(_ node: CSLNode) -> Bool {
            if node["display"] != nil || node.children.contains(where:containsDisplay) { return true }
            guard let name = node["macro"], let macro = macros[name] else { return false }
            if let cached = displayCache[name] { return cached }
            let result = containsDisplay(macro); displayCache[name] = result
            return result
        }
        // Macro expansion can be much deeper than the source XML tree.
        // Finish containers on an explicit stack instead of the thread stack.
        enum Task {
            case visit(CSLNode)
            case container(CSLNode, Int)
            case conditional(CSLNode, Int)
        }
        let conditionalNames: Set<String> = ["choose","if","else-if","else"]
        let formatting: Set<String> = ["prefix","suffix","font-style","font-weight","font-variant","text-decoration","vertical-align","strip-periods","text-case","quotes"]
        let conditions: Set<String> = ["type","variable","is-numeric","is-uncertain-date","disambiguate","locator","position","match"]
        var tasks = layout.children.reversed().map { Task.visit($0) }
        var result: [CSLBibliographyLayoutNode] = []
        var fieldSteps = 0
        while let task = tasks.popLast() {
            switch task {
            case .container(let node,let start):
                let children = Array(result[start...])
                result.replaceSubrange(start...,with:[.container(node,children)])
            case .conditional(let node,let start):
                // Every visited branch produces exactly one scoped plan.
                let branches = zip(node.children,result[start...]).map { ($0,[$1]) }
                result.replaceSubrange(start...,with:[.conditional(node,branches)])
            case .visit(let node):
                fieldSteps += 1
                guard fieldSteps <= 20_000 else { throw CSLError("CSL bibliography display-field expansion limit exceeded.") }
                if node["display"] != nil {
                    guard !node.children.contains(where:containsDisplay),
                          !(node["macro"].flatMap { macros[$0] }.map(containsDisplay) ?? false) else {
                        throw CSLError("Nested CSL bibliography blocks are not supported.")
                    }
                    result.append(.field(node))
                    continue
                }
                let wrapsDisplay = (node.name == "group" || conditionalNames.contains(node.name) || (node.name == "text" && node["macro"] != nil)) && containsDisplay(node)
                guard containsBlock(node) || wrapsDisplay else { result.append(.field(node)); continue }
                if node.name == "choose", Set(node.attributes.keys).isSubset(of:formatting) {
                    tasks.append(.conditional(node,result.count))
                    tasks += node.children.reversed().map { .visit($0) }
                } else if ["if","else-if","else"].contains(node.name), Set(node.attributes.keys).isSubset(of:formatting.union(conditions)) {
                    tasks.append(.container(node,result.count))
                    tasks += node.children.reversed().map { .visit($0) }
                } else if node.name == "text", Set(node.attributes.keys).isSubset(of:formatting.union(["macro"])),
                          let macro = node["macro"].flatMap({ macros[$0] }) {
                    tasks.append(.container(node,result.count))
                    tasks.append(.container(macro,result.count))
                    tasks += macro.children.reversed().map { .visit($0) }
                } else if node.name == "group", Set(node.attributes.keys).isSubset(of:formatting.union(["delimiter"])) {
                    tasks.append(.container(node,result.count))
                    tasks += node.children.reversed().map { .visit($0) }
                } else {
                    throw CSLError("CSL bibliography block wrappers support group/macro/conditional fonts, affixes, casing, period stripping and group delimiters.")
                }
            }
        }
        if bibliography["second-field-align"] != nil {
            guard let first = layout.children.first, !containsDisplay(first), !result.isEmpty else {
                throw CSLError("CSL second-field-align with display blocks requires an inline first layout field.")
            }
            var marginCache: [String:Bool] = [:]
            func containsMargin(_ node: CSLNode) -> Bool {
                if node["display"] == "left-margin" || node.children.contains(where:containsMargin) { return true }
                guard let name = node["macro"], let macro = macros[name] else { return false }
                if let cached = marginCache[name] { return cached }
                let result = containsMargin(macro); marginCache[name] = result
                return result
            }
            guard !layout.children.dropFirst().contains(where:containsMargin) else {
                throw CSLError("CSL second-field-align cannot also declare explicit left-margin fields.")
            }
            var attributes = first.attributes
            attributes["display"] = "left-margin"
            result[0] = .field(.init(name:first.name,attributes:attributes,children:first.children,text:first.text))
        }
        return result
    }

    /// Includes conditions, sort keys and reachable macros, rather than unused
    /// macros or bibliography-only dependencies.
    func citationUsesVariable(_ variable: String) -> Bool {
        var visited = Set<String>()
        func uses(_ node: CSLNode) -> Bool {
            for attribute in ["variable","is-numeric","is-uncertain-date"] {
                if node[attribute]?.split(whereSeparator: \.isWhitespace).contains(Substring(variable)) == true { return true }
            }
            if let name = node["macro"], visited.insert(name).inserted,
               let macro = macros[name], uses(macro) { return true }
            return node.children.contains(where:uses)
        }
        return uses(citation)
    }
    /// Only reachable citation output conditions can expand ambiguous cites.
    func citationUsesDisambiguation() -> Bool { citationTests("disambiguate") }
    func citationUsesPosition() -> Bool { citationTests("position") }
    func citationUsesSubsequentNames() -> Bool {
        ["et-al-subsequent-min","et-al-subsequent-use-first"].contains {
            root[$0] != nil || citation[$0] != nil || citationTests($0)
        }
    }
    private func citationTests(_ attribute: String) -> Bool {
        var visited = Set<String>()
        func uses(_ node: CSLNode) -> Bool {
            if node[attribute] != nil { return true }
            if let name = node["macro"], visited.insert(name).inserted,
               let macro = macros[name], uses(macro) { return true }
            return node.children.contains(where:uses)
        }
        return citation.child("layout").map(uses) ?? false
    }
    /// Only output text calls count: conditions, sort-only macros and unused macros
    /// must not disable automatic date-year suffix placement.
    func explicitlyRendersYearSuffix(in container: CSLNode?) -> Bool {
        guard let layout = container?.child("layout") else { return false }
        var visited = Set<String>()
        func uses(_ node: CSLNode) -> Bool {
            if node.name == "text", node["variable"]?.split(whereSeparator: \.isWhitespace).contains("year-suffix") == true { return true }
            if let name = node["macro"], visited.insert(name).inserted, let macro = macros[name], uses(macro) { return true }
            return node.children.contains(where:uses)
        }
        return uses(layout)
    }
    /// Counter use in rendered layouts reserves numbered bibliography slots.
    /// Sort keys and unused macros do not make a style numbered.
    func rendersCitationNumbers() -> Bool {
        var visited = Set<String>()
        func uses(_ node: CSLNode) -> Bool {
            if ["text","number"].contains(node.name), node["variable"]?.split(whereSeparator:\.isWhitespace).contains("citation-number") == true { return true }
            if let name = node["macro"], visited.insert(name).inserted, let macro = macros[name], uses(macro) { return true }
            return node.children.contains(where:uses)
        }
        return [citation,bibliography].compactMap { $0?.child("layout") }.contains(where:uses)
    }
    private func checkMacros(_ node: CSLNode, stack: [String], checked: inout Set<String>) throws {
        if let name = node["macro"] {
            guard let macro = macros[name] else { throw CSLError("Unknown CSL macro \(name).") }
            guard !stack.contains(name), stack.count < 32 else { throw CSLError("Recursive CSL macro \(name).") }
            if !checked.contains(name) {
                try checkMacros(macro, stack: stack + [name], checked: &checked)
                checked.insert(name)
            }
        }
        for child in node.children { try checkMacros(child, stack: stack, checked: &checked) }
    }
    static let nameOptions: Set<String> = ["and","delimiter","delimiter-precedes-last","delimiter-precedes-et-al","et-al-use-last","initialize-with","initialize","name-as-sort-order","sort-separator","form","et-al-min","et-al-use-first","et-al-subsequent-min","et-al-subsequent-use-first"]

    var nameVariables: Set<String> {
        var result: Set<String> = ["author","editor","translator"]
        func visit(_ node: CSLNode) {
            if node.name == "names" || node.name == "key", let variables = node["variable"] {
                result.formUnion(variables.split(whereSeparator:\.isWhitespace).map(String.init))
            }
            for child in node.children { visit(child) }
        }
        visit(root)
        return result
    }

    static let inheritedNameOptions = nameOptions.subtracting(["form","delimiter"]).union(["name-form","name-delimiter","names-delimiter"])

    private func validate(_ node: CSLNode, parent: String? = nil) throws {
        if node.name == "info" {
            if node.children.contains(where: { $0.name == "link" && $0["rel"] == "independent-parent" }) {
                throw CSLError("Dependent CSL styles require their independent parent style.")
            }
            return
        }
        let formatting: Set<String> = ["prefix","suffix","font-style","font-variant","font-weight","text-decoration","vertical-align","quotes","strip-periods","text-case","display"]
        let nameOptions = Self.nameOptions
        let specific: [String: Set<String>] = [
            "style": Set(["xmlns","version","class","default-locale","demote-non-dropping-particle","initialize-with-hyphen","page-range-format"]).union(Self.inheritedNameOptions), "macro": ["name"],
            "citation": Self.inheritedNameOptions.union(["near-note-distance","collapse","year-suffix-delimiter","cite-group-delimiter","after-collapse-delimiter","disambiguate-add-year-suffix","disambiguate-add-names","disambiguate-add-givenname","givenname-disambiguation-rule"]),
            "bibliography": Set(["hanging-indent","second-field-align","line-spacing","entry-spacing","et-al-min","et-al-use-first","subsequent-author-substitute","subsequent-author-substitute-rule"]).union(Self.inheritedNameOptions),
            "layout": ["delimiter"], "group": ["delimiter"],
            "text": ["variable","macro","term","value","form","plural"],
            "names": Set(["variable"]).union(nameOptions), "name": nameOptions, "name-part": ["name"],
            "substitute": [], "et-al": ["term"], "label": ["variable","form","plural"],
            "date": ["variable","delimiter","form","date-parts"], "date-part": ["name","form","range-delimiter"],
            "number": ["variable","form"], "choose": [],
            "if": ["type","variable","is-numeric","is-uncertain-date","disambiguate","locator","position","match"], "else-if": ["type","variable","is-numeric","is-uncertain-date","disambiguate","locator","position","match"], "else": [],
            "sort": [], "key": ["variable","macro","sort","names-min","names-use-first","names-use-last"],
            "locale": ["xmlns","version","xml:lang"], "terms": [], "term": ["name","form","gender","gender-form","match"], "style-options": ["limit-day-ordinals-to-day-1","punctuation-in-quote"], "single": [], "multiple": []]
        guard let keys = specific[node.name], Set(node.attributes.keys).isSubset(of: keys.union(formatting)) else {
            throw CSLError("Unsupported CSL element or attribute on \(node.name): \(node.attributes.keys.sorted().joined(separator:", ")).")
        }
        if node.name == "name-part" {
            let allowed: Set<String> = ["name","prefix","suffix","font-style","font-variant","font-weight","text-decoration","vertical-align","text-case"]
            guard ["given","family"].contains(node["name"] ?? ""), Set(node.attributes.keys).isSubset(of:allowed) else {
                throw CSLError("CSL name-part requires given/family and supported formatting or affixes.")
            }
        }
        if node.name == "name", Set(node.children.compactMap { $0["name"] }).count != node.children.count {
            throw CSLError("Duplicate or unnamed CSL name-part.")
        }
        if let uncertain = node["is-uncertain-date"] {
            let variables = uncertain.split(whereSeparator: \.isWhitespace)
            let dates: Set<String> = ["accessed","available-date","event-date","issued","original-date","submitted"]
            guard !variables.isEmpty, variables.allSatisfy({ dates.contains(String($0)) }) else {
                throw CSLError("CSL is-uncertain-date requires date variables.")
            }
        }
        if let position = node["position"] {
            let values = position.split(whereSeparator: \.isWhitespace)
            guard !values.isEmpty, values.allSatisfy({ ["first","subsequent","ibid","ibid-with-locator","near-note"].contains(String($0)) }) else {
                throw CSLError("Unsupported CSL position=\(position).")
            }
        }
        if let raw = node["near-note-distance"] {
            guard let distance = Int(raw), distance >= 0 else { throw CSLError("Invalid CSL near-note-distance.") }
        }
        let renderers: Set<String> = ["text","number","names","date","group","choose","label"]
        let children: [String:Set<String>] = [
            "style":["info","macro","citation","bibliography","locale"], "citation":["sort","layout"],
            "bibliography":["sort","layout"], "layout":renderers, "macro":renderers, "group":renderers,
            "if":renderers,"else-if":renderers,"else":renderers,"substitute":renderers,
            "choose":["if","else-if","else"],"names":["name","label","substitute","et-al"],"name":["name-part"],
            "date":["date-part"],"sort":["key"],"locale":["terms","date","style-options"],"terms":["term"],"term":["single","multiple"]]
        guard node.children.allSatisfy({ (children[node.name] ?? []).contains($0.name) }) else {
            throw CSLError("Unsupported child element in CSL \(node.name).")
        }
        let enums: [String: Set<String>] = ["initialize":["true","false"],"initialize-with-hyphen":["true","false"],"name-form":["long","short","count"],"demote-non-dropping-particle":["never","sort-only","display-and-sort"],"font-style":["italic","oblique","normal"],"font-variant":["small-caps","normal"],"font-weight":["bold","light","normal"],
            "text-decoration":["none","underline"], "vertical-align":["sup","sub","baseline"], "quotes":["true","false"],"strip-periods":["true","false"],
            "disambiguate":["true"],"disambiguate-add-year-suffix":["true","false"],"disambiguate-add-names":["true","false"],"disambiguate-add-givenname":["true","false"],"givenname-disambiguation-rule":["by-cite","all-names","all-names-with-initials","primary-name","primary-name-with-initials"],"subsequent-author-substitute-rule":["complete-all","complete-each","partial-each","partial-first"],"collapse":["citation-number","year","year-suffix","year-suffix-ranged"],"text-case":["lowercase","uppercase","capitalize-first","capitalize-all","sentence","title"],"display":["block","left-margin","right-inline","indent"],
            "second-field-align":["flush","margin"],"hanging-indent":["true","false"],"sort":["ascending","descending"],
            "match":["all","any","none"],"and":["text","symbol"],"name-as-sort-order":["first","all"],
            "names-use-last":["true","false"],"et-al-use-last":["true","false"],"delimiter-precedes-et-al":["always","never","contextual","after-inverted-name"],"delimiter-precedes-last":["always","never","contextual","after-inverted-name"],"plural":["always","never","contextual","true","false"]]
        for (key, values) in enums where !(node.name == "term" && key == "match") { if let value = node[key], !values.contains(value) { throw CSLError("Unsupported CSL \(key)=\(value).") } }
        for key in Self.boundedIntegerOptions {
            if let raw = node[key] {
                let allowsZero = ["entry-spacing","et-al-use-first","et-al-subsequent-use-first"].contains(key)
                guard let value = Int(raw), value >= (allowsZero ? 0 : 1), value <= 100 else { throw CSLError("Invalid CSL \(key).") }
            }
        }
        if node.name == "locale" { var check = CSLLocaleRules(); try check.apply(node) }
        if node.name == "text", ["variable","macro","term","value"].filter({ node[$0] != nil }).count != 1 { throw CSLError("CSL text needs exactly one source.") }
        if (["names","number"].contains(node.name) || (node.name == "date" && parent != "locale") || (node.name == "label" && parent != "names")), node["variable"] == nil { throw CSLError("CSL \(node.name) requires variable.") }
        if node.name == "label" {
            let forms: Set<String> = parent == "names" ? ["long","short","symbol","verb","verb-short"] : ["long","short","symbol"]
            guard forms.contains(node["form"] ?? "long"), parent != "names" || node["variable"] == nil else {
                throw CSLError("A CSL name label inherits its variable and accepts long/short/symbol/verb/verb-short forms; other labels require an explicit variable and long/short/symbol form.")
            }
        }
        if node.name == "names" {
            for name in ["name","label","substitute","et-al"] where node.children.filter({ $0.name == name }).count > 1 {
                throw CSLError("Duplicate CSL \(name) in names.")
            }
            if let substitute = node.children.firstIndex(where: { $0.name == "substitute" }), substitute != node.children.count - 1 {
                throw CSLError("CSL substitute must be the last child of names.")
            }
        }
        if node.name == "names" {
            let variables = node["variable"]!.split(whereSeparator: \.isWhitespace)
            guard !variables.isEmpty, Set(variables).count == variables.count else { throw CSLError("CSL names requires a nonempty list of distinct variables.") }
        }
        if node.name == "et-al", !Set(node.attributes.keys).isSubset(of:["term","font-style","font-variant","font-weight","text-decoration","vertical-align"]) {
            throw CSLError("Unsupported formatting on CSL et-al.")
        }
        if node.name == "et-al", let term = node["term"], !["et-al","and others"].contains(term) { throw CSLError("Invalid CSL et-al term.") }
        if node.name == "style", let format = node["page-range-format"], CSLPageRanges.Format(rawValue:format) == nil { throw CSLError("Invalid CSL page-range-format.") }
        if node.name == "number", let form = node["form"], !["numeric","ordinal","long-ordinal","roman"].contains(form) { throw CSLError("Invalid CSL number form.") }
        if node.name == "date" {
            if let form = node["form"], !["text","numeric"].contains(form) { throw CSLError("Invalid CSL date form.") }
            if let parts = node["date-parts"], node["form"] == nil || !["year","year-month","year-month-day"].contains(parts) { throw CSLError("Invalid CSL date-parts selection.") }
            if parent == "locale" {
                guard node["form"] != nil, node["variable"] == nil, node["prefix"] == nil, node["suffix"] == nil, node["date-parts"] == nil, !node.children.isEmpty else { throw CSLError("A locale date requires a form and parts, without variable or affixes.") }
            } else if node["form"] != nil, node["delimiter"] != nil || node.children.contains(where: { $0["prefix"] != nil || $0["suffix"] != nil }) {
                throw CSLError("Localized date calls cannot override delimiters or part affixes.")
            }
            let names = node.children.compactMap { $0["name"] }
            guard Set(names).count == names.count else { throw CSLError("Duplicate CSL date part.") }
        }
        if node.name == "date-part" {
            let forms: [String: Set<String>] = ["year":["long","short"],"month":["long","short","numeric","numeric-leading-zeros"],"day":["numeric","numeric-leading-zeros","ordinal"]]
            guard let name = node["name"], let values = forms[name], values.contains(node["form"] ?? (name == "day" ? "numeric" : "long")) else { throw CSLError("Unsupported CSL date-part.") }
        }
        if node.name == "name", let form = node["form"], !["short","long","count"].contains(form) { throw CSLError("Unsupported CSL name form.") }
        if node.name == "names", let form = node["form"], !["short","long","count"].contains(form) { throw CSLError("Unsupported CSL names form.") }
        if node.name == "text", let form = node["form"] {
            let forms = node["term"] == nil ? ["short","long"] : ["short","long","symbol","verb","verb-short"]
            if !forms.contains(form) { throw CSLError("Unsupported CSL text form.") }
        }
        for child in node.children { try validate(child,parent:node.name) }
    }
    private static func bundledLocale(_ dialect: String) throws -> CSLNode {
        guard let url = Bundle.module.url(forResource:"locales-\(dialect)",withExtension:"xml",subdirectory:"Locales") else {
            throw CSLError("Bundled CSL locale \(dialect) is missing.")
        }
        let node = try CSLXML.parse(String(contentsOf:url,encoding:.utf8))
        guard node.name == "locale", node["xml:lang"] == dialect else { throw CSLError("Bundled CSL locale XML must match \(dialect).") }
        return node
    }
    private static func readLocale(_ node: CSLNode, terms: inout [String:String], dates: inout [String:CSLNode], localeRules: inout CSLLocaleRules) throws {
        guard node.children.allSatisfy({ ["terms","date","info","style-options"].contains($0.name) }) else { throw CSLError("CSL locales support terms, date templates, and grammar options only.") }
        try localeRules.apply(node)
        var forms = Set<String>()
        for date in node.children where date.name == "date" {
            guard let form = date["form"], forms.insert(form).inserted else { throw CSLError("Duplicate or missing locale date form.") }
            dates[form] = date
        }
        for term in node.child("terms")?.children ?? [] {
            guard term.name == "term", let name = term["name"], Set(term.attributes.keys).isSubset(of:["name","form","gender","gender-form","match"]) else { throw CSLError("Unsupported CSL locale term.") }
            let key = name + ":" + (term["form"] ?? "long")
            terms[key] = term.child("single")?.text ?? term.text
            terms[key+":plural"] = term.child("multiple")?.text ?? term.text
        }
    }
    // Project-authored minimal US English fallback formats.
    static let englishDates: [String:CSLNode] = [
        "text": .init(name:"date",attributes:["form":"text","delimiter":" "],children:[
            .init(name:"date-part",attributes:["name":"month"]),
            .init(name:"date-part",attributes:["name":"day","suffix":","]),
            .init(name:"date-part",attributes:["name":"year"]) ]),
        "numeric": .init(name:"date",attributes:["form":"numeric","delimiter":"/"],children:[
            .init(name:"date-part",attributes:["name":"month","form":"numeric-leading-zeros"]),
            .init(name:"date-part",attributes:["name":"day","form":"numeric-leading-zeros"]),
            .init(name:"date-part",attributes:["name":"year"]) ])
    ]
    static let englishTerms: [String:String] = {
        var terms = ["and:long":"and","and:symbol":"&","et-al:long":"et al.","page:long":"page","page:long:plural":"pages", "page:short":"p.","page:short:plural":"pp.","editor:long":"editor","editor:long:plural":"editors","editor:short":"ed.","editor:short:plural":"eds.","no date:long":"no date","no date:short":"n.d.","open-quote:long":"“","close-quote:long":"”"]
        for (variable,singular,plural,short,shortPlural) in [
            ("volume","volume","volumes","vol.","vols."),
            ("number-of-volumes","volume","volumes","vol.","vols."),
            ("number-of-pages","page","pages","p.","pp."),
            ("page-first","page","pages","p.","pp."),
            ("book","book","books","bk.","bks."),
            ("chapter","chapter","chapters","chap.","chaps."),
            ("chapter-number","chapter","chapters","chap.","chaps."),
            ("column","column","columns","col.","cols."),
            ("figure","figure","figures","fig.","figs."),
            ("folio","folio","folios","fol.","fols."),
            ("issue","issue","issues","no.","nos."),
            ("line","line","lines","l.","ll."),
            ("note","note","notes","n.","nn."),
            ("opus","opus","opera","op.","opp."),
            ("paragraph","paragraph","paragraphs","para.","paras."),
            ("part","part","parts","pt.","pts."),
            ("section","section","sections","sec.","secs."),
            ("sub-verbo","sub verbo","sub verbis","s.v.","s.vv."),
            ("verse","verse","verses","v.","vv."),
            ("collection-number","number","numbers","no.","nos."),
            ("edition","edition","editions","ed.","eds."),
            ("number","number","numbers","no.","nos."),
            ("version","version","versions","v.","v.")
        ] {
            terms[variable+":long"] = singular; terms[variable+":long:plural"] = plural
            terms[variable+":short"] = short; terms[variable+":short:plural"] = shortPlural
        }
        for (name,singular,plural) in [("chapter","c.","cc."),("paragraph","¶","¶¶"),("section","§","§§")] {
            terms[name+":symbol"] = singular; terms[name+":symbol:plural"] = plural
        }
        terms["circa:long"] = "circa"; terms["circa:short"] = "c."
        terms["accessed:long"] = "accessed"
        terms["retrieved:long"] = "retrieved"; terms["retrieved:short"] = "rtvd."
        terms["from:long"] = "from"; terms["from:short"] = "fr."
        for (name,long,short) in [("anonymous","anonymous","anon."),("no-place","no place","n.p."),("no-publisher","no publisher","n.p.")] {
            terms[name+":long"] = long; terms[name+":short"] = short
        }
        terms["presented at:long"] = "presented at the"
        terms["letter:long"] = "letter"; terms["letter:short"] = "let."
        terms["interview:long"] = "interview"; terms["interview:short"] = "int."
        terms["open-inner-quote:long"] = "‘"; terms["close-inner-quote:long"] = "’"
        terms["and others:long"] = "and others"
        terms["ibid:long"] = "ibid."
        terms["in:long"] = "in"
        terms["page-range-delimiter:long"] = "–"
        terms["ad:long"] = "AD"; terms["bc:long"] = "BC"
        for (index,name) in ["Spring","Summer","Autumn","Winter"].enumerated() {
            terms[String(format:"season-%02d:long",index+1)] = name
        }
        terms["editor:verb"] = "edited by"; terms["editor:verb-short"] = "ed. by"
        terms["translator:long"] = "translator"; terms["translator:long:plural"] = "translators"
        terms["editortranslator:long"] = "editor & translator"; terms["editortranslator:long:plural"] = "editors & translators"
        terms["editortranslator:short"] = "ed. & trans."; terms["editortranslator:short:plural"] = "eds. & trans."
        terms["editortranslator:verb"] = "edited & translated by"; terms["editortranslator:verb-short"] = "ed. & trans. by"
        // Author-like roles have no noun label in English. Their verb forms
        // remain distinct; omitted short forms use normal locale fallback.
        for role in ["author","composer","container-author","original-author","recipient","reviewed-author"] {
            terms[role+":long"] = ""
        }
        for role in ["container-author","original-author","reviewed-author"] { terms[role+":verb"] = "by" }
        terms["recipient:verb"] = "to"
        terms["composer:verb"] = "composed by"; terms["composer:verb-short"] = "comp. by"
        terms["interviewer:long"] = ""
        terms["interviewer:verb"] = "interview by"
        terms["translator:short"] = "trans."; terms["translator:verb"] = "translated by"; terms["translator:verb-short"] = "trans. by"
        for (i, month) in ["January","February","March","April","May","June","July","August","September","October","November","December"].enumerated() {
            let key = String(format:"month-%02d",i+1)
            terms[key+":long"] = month; terms[key+":short"] = String(month.prefix(3))+"."
        }
        return terms
    }()
}

private final class CSLXML: NSObject, XMLParserDelegate {
    private static let integerOptions = Set(CSLStyle.boundedIntegerOptions).union(["near-note-distance"])
    private static let xmlWhitespace = CharacterSet(charactersIn:" \t\r\n")
    var stack: [CSLNode] = []
    var root: CSLNode?
    var failure: String?
    var count = 0
    static func parse(_ xml: String) throws -> CSLNode {
        guard xml.utf8.count <= 2_000_000, !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw CSLError("CSL XML is too large or contains a document type/entity declaration.") }
        let delegate = CSLXML(), parser = XMLParser(data:Data(xml.utf8))
        parser.shouldResolveExternalEntities = false; parser.shouldProcessNamespaces = true; parser.delegate = delegate
        guard parser.parse(), delegate.failure == nil, let root = delegate.root else { throw CSLError(delegate.failure ?? parser.parserError?.localizedDescription ?? "Invalid CSL XML.") }
        return root
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String:String]) {
        count += 1
        if stack.count >= 64 || count > 20_000 { failure = "CSL XML nesting or node limit exceeded."; parser.abortParsing(); return }
        if namespaceURI != "http://purl.org/net/xbiblio/csl", !stack.contains(where: { $0.name == "info" }) {
            failure = "CSL XML requires the CSL namespace."; parser.abortParsing(); return
        }
        // XML Schema integer values collapse XML whitespace. Normalize the
        // numeric options once so validation, inheritance and rendering agree;
        // literal values, affixes and term text keep their supplied spacing.
        var attributes = attributes
        for key in Self.integerOptions {
            if let raw = attributes[key] { attributes[key] = raw.trimmingCharacters(in:Self.xmlWhitespace) }
        }
        stack.append(.init(name:name,attributes:attributes))
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if !stack.isEmpty { stack[stack.count-1].text += string } }
    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let text = String(data:data,encoding:.utf8), !stack.isEmpty { stack[stack.count-1].text += text }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard let node = stack.popLast() else { return }
        if stack.isEmpty { root = node } else { stack[stack.count-1].children.append(node) }
    }
}
