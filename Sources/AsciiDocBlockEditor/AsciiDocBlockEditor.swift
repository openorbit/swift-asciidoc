//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

import AsciiDocCore
import Foundation

public struct AsciiDocImageStoreHooks {
    public var storeImage: ((Data, String) throws -> String)?
    public var resolveImageURL: ((String) -> URL?)?

    public init(
        storeImage: ((Data, String) throws -> String)? = nil,
        resolveImageURL: ((String) -> URL?)? = nil
    ) {
        self.storeImage = storeImage
        self.resolveImageURL = resolveImageURL
    }
}

public enum AsciiDocReferenceTint: String, Equatable, Hashable, Sendable {
    case accent
    case blue
    case purple
    case green
    case orange
    case teal
}

public struct AsciiDocReferenceCategory: Identifiable, Equatable, Hashable, Sendable {
    /// AsciiDoc inline macro name (e.g. `"item"`, `"doc"`, `"ref"`).
    public let id: String
    public let displayName: String
    public let systemImage: String
    public let tint: AsciiDocReferenceTint

    public init(
        id: String,
        displayName: String,
        systemImage: String,
        tint: AsciiDocReferenceTint = .accent
    ) {
        self.id = id
        self.displayName = displayName
        self.systemImage = systemImage
        self.tint = tint
    }
}

public struct AsciiDocReferenceItem: Identifiable, Equatable, Hashable, Sendable {
    public let categoryID: String
    public let target: String
    public let label: String
    public let subtitle: String?
    public let detail: String?

    public var id: String { "\(categoryID):\(target)" }

    public init(
        categoryID: String,
        target: String,
        label: String,
        subtitle: String? = nil,
        detail: String? = nil
    ) {
        self.categoryID = categoryID
        self.target = target
        self.label = label
        self.subtitle = subtitle
        self.detail = detail
    }
}

public struct AsciiDocReferenceHooks {
    public var categories: [AsciiDocReferenceCategory]
    public var searchReferences: ((String?, String) -> [AsciiDocReferenceItem])?
    public var resolveReference: ((String, String) -> AsciiDocReferenceItem?)?
    public var openReference: ((String, String) -> Void)?

    public init(
        categories: [AsciiDocReferenceCategory] = [],
        searchReferences: ((String?, String) -> [AsciiDocReferenceItem])? = nil,
        resolveReference: ((String, String) -> AsciiDocReferenceItem?)? = nil,
        openReference: ((String, String) -> Void)? = nil
    ) {
        self.categories = categories
        self.searchReferences = searchReferences
        self.resolveReference = resolveReference
        self.openReference = openReference
    }

    public func category(for macroName: String) -> AsciiDocReferenceCategory? {
        let lower = macroName.lowercased()
        return categories.first(where: { $0.id.lowercased() == lower })
    }
}

public struct AsciiDocEditorDocument: Equatable, Sendable {
    public var ism: AdocDocument

    public init(ism: AdocDocument = .init()) {
        var normalized = ism
        normalized.blocks = Self.flattenSections(in: normalized.blocks)
        self.ism = normalized
    }

    public init(asciiDoc: String) {
        var parsed = AdocParser().parse(text: asciiDoc)
        parsed.blocks = Self.flattenSections(in: parsed.blocks)
        self.ism = parsed
    }

    public var title: String {
        get { ism.header?.title?.plain ?? "" }
        set {
            if ism.header == nil {
                ism.header = AdocHeader()
            }
            ism.header?.title = newValue.isEmpty ? nil : AdocText(plain: newValue)
        }
    }

    public var blocks: [AdocBlock] {
        get { ism.blocks }
        set { ism.blocks = newValue }
    }

    public var warnings: [AdocWarning] { ism.warnings }

    public func asciiDocSource() -> String {
        ism.renderAsAsciiDoc()
    }

    public func blockKind(at index: Int) -> AsciiDocEditorBlockKind? {
        guard blocks.indices.contains(index) else { return nil }
        switch blocks[index] {
        case .section, .discreteHeading: return .heading
        case .paragraph: return .paragraph
        case .listing, .literalBlock: return .listing
        case .verse: return .verse
        case .list(let list):
            switch list.kind {
            case .ordered: return .orderedList
            case .unordered, .callout: return .unorderedList
            }
        case .dlist: return .descriptionList
        case .math: return .equation
        case .table: return .table
        case .admonition, .quote, .example, .sidebar, .open: return .admonition
        case .blockMacro(let macro):
            return macro.name.lowercased() == "image" ? .image : .xadDirective
        }
    }

    private static let automaticAttributeNames: Set<String> = [
        // Header-derived
        "doctitle", "author", "authors", "firstname", "middlename", "lastname",
        "authorinitials", "email", "revnumber", "revdate", "revremark",
        // Environment / built-in
        "docdate", "doctime", "docdatetime", "docyear",
        "localdate", "localtime", "localdatetime", "localyear",
        "docfile", "docdir", "docname", "docfilesuffix", "outfilesuffix",
        "backend", "basebackend", "asciidoctor", "asciidoctor-version",
        "safe-mode-name", "safe-mode-level",
        // Character replacement intrinsics
        "sp", "nbsp", "zwsp", "wj", "apos", "quot", "lsquo", "rsquo",
        "ldquo", "rdquo", "deg", "plus", "brvbar", "vbar", "amp", "lt", "gt",
        "startsb", "endsb", "caret", "asterisk", "tilde", "backslash", "backtick",
        "two-colons", "two-semicolons", "cpp", "pp", "empty", "blank"
    ]

    public static func isAutomaticAttribute(_ key: String) -> Bool {
        let lower = key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if automaticAttributeNames.contains(lower) {
            return true
        }
        let indexedPrefixes = ["author_", "firstname_", "middlename_", "lastname_", "authorinitials_", "email_"]
        for prefix in indexedPrefixes where lower.hasPrefix(prefix) {
            let suffix = lower.dropFirst(prefix.count)
            if !suffix.isEmpty && suffix.allSatisfy(\.isNumber) {
                return true
            }
        }
        return false
    }

    public var documentAttributes: [(key: String, value: String)] {
        ism.attributes.keys.sorted().map { key in
            (key: key, value: (ism.attributes[key] ?? nil) ?? "")
        }
    }

    public mutating func setAttribute(_ key: String, value: String) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty, !Self.isAutomaticAttribute(trimmedKey) else { return }
        ism.attributes[trimmedKey] = value
    }

    public mutating func renameAttribute(from oldKey: String, to newKey: String, value: String) {
        let trimmedOld = oldKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNew = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOld.isEmpty, !trimmedNew.isEmpty,
              !Self.isAutomaticAttribute(trimmedOld),
              !Self.isAutomaticAttribute(trimmedNew) else { return }
        if trimmedOld != trimmedNew {
            ism.attributes.removeValue(forKey: trimmedOld)
        }
        ism.attributes[trimmedNew] = value
    }

    public mutating func removeAttribute(_ key: String) {
        guard !Self.isAutomaticAttribute(key) else { return }
        ism.attributes.removeValue(forKey: key)
    }

    public var authors: [AdocAuthor] {
        ism.header?.authors ?? []
    }

    public mutating func addAuthor(fullname: String, email: String? = nil) {
        let trimmed = fullname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if ism.header == nil { ism.header = AdocHeader() }
        var list = ism.header?.authors ?? []
        let cleanEmail = email?.trimmingCharacters(in: .whitespacesAndNewlines)
        list.append(AdocAuthor(fullname: trimmed, address: (cleanEmail?.isEmpty ?? true) ? nil : cleanEmail))
        ism.header?.authors = list
        syncDerivedAuthorAttributes()
    }

    public mutating func updateAuthor(at index: Int, fullname: String, email: String? = nil) {
        guard var list = ism.header?.authors, list.indices.contains(index) else { return }
        let trimmed = fullname.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email?.trimmingCharacters(in: .whitespacesAndNewlines)
        list[index] = AdocAuthor(
            fullname: trimmed.isEmpty ? nil : trimmed,
            address: (cleanEmail?.isEmpty ?? true) ? nil : cleanEmail
        )
        ism.header?.authors = list
        syncDerivedAuthorAttributes()
    }

    public mutating func removeAuthor(at index: Int) {
        guard var list = ism.header?.authors, list.indices.contains(index) else { return }
        list.remove(at: index)
        ism.header?.authors = list.isEmpty ? nil : list
        syncDerivedAuthorAttributes()
    }

    private mutating func syncDerivedAuthorAttributes() {
        let list = ism.header?.authors ?? []
        let names = list.compactMap { $0.fullname?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if names.isEmpty {
            ism.attributes.removeValue(forKey: "author")
            ism.attributes.removeValue(forKey: "authors")
            ism.attributes.removeValue(forKey: "email")
        } else {
            ism.attributes["authors"] = names.joined(separator: "; ")
            ism.attributes["author"] = names[0]
            if let email = list.first?.address, !email.isEmpty {
                ism.attributes["email"] = email
            } else {
                ism.attributes.removeValue(forKey: "email")
            }
        }
    }

    public var revisions: [AdocRevision] {
        ism.header?.revisions ?? []
    }

    public mutating func addRevision(number: String, date: String, remark: String) {
        let cleanNum = number.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDate = date.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRemark = remark.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanNum.isEmpty || !cleanDate.isEmpty || !cleanRemark.isEmpty else { return }
        if ism.header == nil { ism.header = AdocHeader() }
        var list = ism.header?.revisions ?? []
        list.append(AdocRevision(
            number: cleanNum.isEmpty ? nil : cleanNum,
            date: cleanDate.isEmpty ? nil : cleanDate,
            remark: cleanRemark.isEmpty ? nil : cleanRemark
        ))
        ism.header?.revisions = list
        syncDerivedRevisionAttributes()
    }

    public mutating func updateRevision(at index: Int, number: String, date: String, remark: String) {
        guard var list = ism.header?.revisions, list.indices.contains(index) else { return }
        let cleanNum = number.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanDate = date.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanRemark = remark.trimmingCharacters(in: .whitespacesAndNewlines)
        list[index] = AdocRevision(
            number: cleanNum.isEmpty ? nil : cleanNum,
            date: cleanDate.isEmpty ? nil : cleanDate,
            remark: cleanRemark.isEmpty ? nil : cleanRemark
        )
        ism.header?.revisions = list
        syncDerivedRevisionAttributes()
    }

    public mutating func removeRevision(at index: Int) {
        guard var list = ism.header?.revisions, list.indices.contains(index) else { return }
        list.remove(at: index)
        ism.header?.revisions = list.isEmpty ? nil : list
        syncDerivedRevisionAttributes()
    }

    private mutating func syncDerivedRevisionAttributes() {
        if let latest = ism.header?.revisions?.last {
            if let num = latest.number, !num.isEmpty {
                ism.attributes["revnumber"] = num
            } else {
                ism.attributes.removeValue(forKey: "revnumber")
            }
            if let date = latest.date, !date.isEmpty {
                ism.attributes["revdate"] = date
            } else {
                ism.attributes.removeValue(forKey: "revdate")
            }
            if let remark = latest.remark, !remark.isEmpty {
                ism.attributes["revremark"] = remark
            } else {
                ism.attributes.removeValue(forKey: "revremark")
            }
        } else {
            ism.attributes.removeValue(forKey: "revnumber")
            ism.attributes.removeValue(forKey: "revdate")
            ism.attributes.removeValue(forKey: "revremark")
        }
    }

    public func blockTitle(at index: Int) -> String? {
        guard blocks.indices.contains(index) else { return nil }
        switch blocks[index] {
        case .table(let b): return b.title?.plain
        case .listing(let b): return b.title?.plain
        case .literalBlock(let b): return b.title?.plain
        case .math(let b): return b.title?.plain
        case .admonition(let b): return b.title?.plain
        case .quote(let b): return b.title?.plain
        case .verse(let b): return b.title?.plain
        case .example(let b): return b.title?.plain
        case .sidebar(let b): return b.title?.plain
        case .open(let b): return b.title?.plain
        case .blockMacro(let b): return b.title?.plain
        default: return nil
        }
    }

    public func supportsCaption(at index: Int) -> Bool {
        guard blocks.indices.contains(index) else { return false }
        switch blocks[index] {
        case .table, .listing, .literalBlock, .math, .admonition, .quote, .verse, .example, .sidebar, .open, .blockMacro:
            return true
        default:
            return false
        }
    }

    public mutating func setBlockTitle(_ title: String?, at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let adocTitle = (trimmed?.isEmpty ?? true) ? nil : AdocText(plain: trimmed!)
        switch ism.blocks[index] {
        case .table(var b): b.title = adocTitle; ism.blocks[index] = .table(b)
        case .listing(var b): b.title = adocTitle; ism.blocks[index] = .listing(b)
        case .literalBlock(var b): b.title = adocTitle; ism.blocks[index] = .literalBlock(b)
        case .math(var b): b.title = adocTitle; ism.blocks[index] = .math(b)
        case .admonition(var b): b.title = adocTitle; ism.blocks[index] = .admonition(b)
        case .quote(var b): b.title = adocTitle; ism.blocks[index] = .quote(b)
        case .verse(var b): b.title = adocTitle; ism.blocks[index] = .verse(b)
        case .example(var b): b.title = adocTitle; ism.blocks[index] = .example(b)
        case .sidebar(var b): b.title = adocTitle; ism.blocks[index] = .sidebar(b)
        case .open(var b): b.title = adocTitle; ism.blocks[index] = .open(b)
        case .blockMacro(var b): b.title = adocTitle; ism.blocks[index] = .blockMacro(b)
        default: break
        }
    }

    @discardableResult
    public mutating func insertImageBlock(
        target: String,
        alt: String = "",
        caption: String? = nil,
        after index: Int?
    ) -> AsciiDocEditorSelection {
        let insertionIndex: Int
        if let index, ism.blocks.indices.contains(index) {
            insertionIndex = index + 1
        } else {
            insertionIndex = ism.blocks.count
        }
        var attrs: [String: String] = [:]
        if !alt.isEmpty { attrs["alt"] = alt }
        let trimmedCaption = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let macro = AdocBlockMacro(
            name: "image",
            target: target,
            attributes: attrs,
            title: (trimmedCaption?.isEmpty ?? true) ? nil : AdocText(plain: trimmedCaption!)
        )
        ism.blocks.insert(.blockMacro(macro), at: insertionIndex)
        return AsciiDocEditorSelection(
            field: AsciiDocEditorFieldKey(blockIndex: insertionIndex, path: "text"),
            range: NSRange(location: 0, length: 0)
        )
    }

    @discardableResult
    public mutating func insertAttributeReference(
        _ name: String,
        at selection: AsciiDocEditorSelection
    ) -> AsciiDocEditorSelection {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return selection }
        let token = "{\(cleanName)}"
        if replaceSemanticText(for: selection.field, in: selection.range, with: token) {
            return AsciiDocEditorSelection(
                field: selection.field,
                range: NSRange(location: selection.range.location + (token as NSString).length, length: 0)
            )
        }
        if let current = text(for: selection.field) {
            let ns = current as NSString
            let safeLoc = min(max(0, selection.range.location), ns.length)
            let safeLen = min(max(0, selection.range.length), ns.length - safeLoc)
            let updated = ns.replacingCharacters(in: NSRange(location: safeLoc, length: safeLen), with: token)
            updateText(updated, for: selection.field)
            return AsciiDocEditorSelection(
                field: selection.field,
                range: NSRange(location: safeLoc + (token as NSString).length, length: 0)
            )
        }
        return selection
    }

    @discardableResult
    public mutating func insertInlineReference(
        macroName: String,
        target: String,
        label: String,
        at selection: AsciiDocEditorSelection
    ) -> AsciiDocEditorSelection {
        let cleanName = macroName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTarget = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: "]", with: ")")
        guard !cleanName.isEmpty, !cleanTarget.isEmpty else { return selection }
        let displayLabel = cleanLabel.isEmpty ? cleanTarget : cleanLabel
        let node = AdocInline.inlineMacro(
            name: cleanName,
            target: cleanTarget,
            body: displayLabel,
            span: nil
        )

        if var text = semanticText(for: selection.field) {
            let added = text.insertInlineNode(node, in: selection.range, appendTrailingSpace: true)
            if selection.field.blockIndex == -1, selection.field.path == "title" {
                if ism.header == nil { ism.header = AdocHeader() }
                ism.header?.title = text
            } else if ism.blocks.indices.contains(selection.field.blockIndex) {
                ism.blocks[selection.field.blockIndex].setSemanticText(text, for: selection.field.path)
            }
            return AsciiDocEditorSelection(
                field: selection.field,
                range: NSRange(location: selection.range.location + added, length: 0)
            )
        }

        // Fallback for non-semantic fields
        let rawToken = "\(cleanName):\(cleanTarget)[\(displayLabel)]"
        if let current = text(for: selection.field) {
            let ns = current as NSString
            let safeLoc = min(max(0, selection.range.location), ns.length)
            let safeLen = min(max(0, selection.range.length), ns.length - safeLoc)
            let updated = ns.replacingCharacters(in: NSRange(location: safeLoc, length: safeLen), with: rawToken)
            updateText(updated, for: selection.field)
            return AsciiDocEditorSelection(
                field: selection.field,
                range: NSRange(location: safeLoc + (rawToken as NSString).length, length: 0)
            )
        }
        return selection
    }

    public mutating func appendBlock(kind: AsciiDocEditorBlockKind) {
        ism.blocks.append(kind.makeBlock())
    }

    @discardableResult
    public mutating func insertBlock(
        kind: AsciiDocEditorBlockKind,
        after index: Int?
    ) -> AsciiDocEditorSelection {
        let insertionIndex: Int
        if let index, ism.blocks.indices.contains(index) {
            insertionIndex = index + 1
        } else {
            insertionIndex = ism.blocks.count
        }
        ism.blocks.insert(kind.makeBlock(), at: insertionIndex)
        let initialPath: String
        switch kind {
        case .orderedList, .unorderedList:
            initialPath = "item:0"
        case .descriptionList:
            initialPath = "term:0:value"
        case .table:
            initialPath = "cell:0:0"
        default:
            initialPath = "text"
        }
        return AsciiDocEditorSelection(
            field: AsciiDocEditorFieldKey(blockIndex: insertionIndex, path: initialPath),
            range: NSRange(location: 0, length: 0)
        )
    }

    public mutating func removeBlock(at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks.remove(at: index)
    }

    public func text(for key: AsciiDocEditorFieldKey) -> String? {
        if key.blockIndex == -1, key.path == "title" { return title }
        guard blocks.indices.contains(key.blockIndex) else { return nil }
        return blocks[key.blockIndex].text(for: key.path)
    }

    public mutating func updateText(_ text: String, for key: AsciiDocEditorFieldKey) {
        if key.blockIndex == -1, key.path == "title" {
            title = text
            return
        }
        guard ism.blocks.indices.contains(key.blockIndex) else { return }
        ism.blocks[key.blockIndex].updateText(text, for: key.path)
    }

    func semanticText(for key: AsciiDocEditorFieldKey) -> AdocText? {
        if key.blockIndex == -1, key.path == "title" { return ism.header?.title }
        guard blocks.indices.contains(key.blockIndex) else { return nil }
        return blocks[key.blockIndex].semanticText(for: key.path)
    }

    mutating func replaceSemanticText(
        for key: AsciiDocEditorFieldKey,
        in visibleRange: NSRange,
        with replacement: String
    ) -> Bool {
        guard var text = semanticText(for: key) else { return false }
        let preserved = text.replaceVisibleText(in: visibleRange, with: replacement)

        if key.blockIndex == -1, key.path == "title" {
            if ism.header == nil { ism.header = AdocHeader() }
            ism.header?.title = text
            return preserved
        }

        guard ism.blocks.indices.contains(key.blockIndex) else { return false }
        ism.blocks[key.blockIndex].setSemanticText(text, for: key.path)
        return preserved
    }

    @discardableResult
    public mutating func applySemanticInline(
        _ markup: AsciiDocInlineMarkup,
        to key: AsciiDocEditorFieldKey,
        visibleRange: NSRange
    ) -> Bool {
        guard visibleRange.length > 0, var text = semanticText(for: key),
              text.wrapVisibleText(in: visibleRange, with: markup) else { return false }

        if key.blockIndex == -1, key.path == "title" {
            if ism.header == nil { ism.header = AdocHeader() }
            ism.header?.title = text
            return true
        }

        guard ism.blocks.indices.contains(key.blockIndex) else { return false }
        ism.blocks[key.blockIndex].setSemanticText(text, for: key.path)
        return true
    }

    public func headingLevel(at index: Int) -> Int? {
        guard blocks.indices.contains(index) else { return nil }
        switch blocks[index] {
        case .section(let section): return section.level
        case .discreteHeading(let heading): return heading.level
        default: return nil
        }
    }

    public mutating func setHeadingLevel(_ level: Int, at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].setHeadingLevel(level)
    }

    public func admonitionKind(at index: Int) -> AsciiDocAdmonitionKind? {
        guard blocks.indices.contains(index) else { return nil }
        return blocks[index].admonitionKind
    }

    public mutating func setAdmonitionKind(_ kind: AsciiDocAdmonitionKind, at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].setAdmonitionKind(kind)
    }

    public func itemCount(at index: Int) -> Int {
        guard blocks.indices.contains(index) else { return 0 }
        switch blocks[index] {
        case .list(let list): return list.items.count
        case .dlist(let list): return list.items.count
        default: return 0
        }
    }

    public mutating func appendListItem(at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].appendListItem()
    }

    public func tableRows(at index: Int) -> [[String]] {
        guard blocks.indices.contains(index) else { return [] }
        guard case .table(let table) = blocks[index] else { return [] }
        return Self.parseTableRows(from: table)
    }

    public mutating func appendTableRow(at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].appendTableRow()
    }

    public mutating func removeTableRow(at index: Int, rowIndex: Int? = nil) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].removeTableRow(rowIndex: rowIndex)
    }

    public mutating func appendTableColumn(at index: Int) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].appendTableColumn()
    }

    public mutating func removeTableColumn(at index: Int, columnIndex: Int? = nil) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].removeTableColumn(columnIndex: columnIndex)
    }

    public func tableHasHeaderRow(at index: Int) -> Bool {
        guard ism.blocks.indices.contains(index),
              case .table(let table) = ism.blocks[index] else { return false }
        return table.headerRowCount > 0
    }

    public mutating func toggleTableHeaderRow(at index: Int) {
        guard ism.blocks.indices.contains(index),
              case .table(var table) = ism.blocks[index] else { return }
        table.headerRowCount = table.headerRowCount > 0 ? 0 : 1
        for rowIdx in table.rows.indices {
            table.rows[rowIdx].isHeader = rowIdx < table.headerRowCount
        }
        ism.blocks[index] = .table(table)
    }

    public func mathKind(at index: Int) -> AdocMathKind? {
        guard ism.blocks.indices.contains(index),
              case .math(let math) = ism.blocks[index] else { return nil }
        return math.kind
    }

    public mutating func setMathKind(_ kind: AdocMathKind, at index: Int) {
        guard ism.blocks.indices.contains(index),
              case .math(var math) = ism.blocks[index] else { return }
        math.kind = kind
        ism.blocks[index] = .math(math)
    }

    public func canTransformBlock(at index: Int, to kind: AsciiDocEditorBlockKind) -> Bool {
        guard ism.blocks.indices.contains(index) else { return false }
        return ism.blocks[index].canTransform(to: kind)
    }

    public mutating func transformBlock(at index: Int, to kind: AsciiDocEditorBlockKind) {
        guard ism.blocks.indices.contains(index) else { return }
        ism.blocks[index].transform(to: kind)
    }

    @discardableResult
    public mutating func setBlockStyle(
        _ kind: AsciiDocEditorBlockKind,
        headingLevel: Int? = nil,
        at selection: AsciiDocEditorSelection
    ) -> AsciiDocEditorSelection {
        var targetIndex = selection.field.blockIndex
        var targetRange = selection.range
        guard ism.blocks.indices.contains(targetIndex) else { return selection }

        // If a paragraph contains soft line breaks, isolate only the line at the cursor
        // so changing style affects only that paragraph/line rather than the whole block.
        if selection.field.path == "text",
           blockKind(at: targetIndex) == .paragraph,
           let currentText = semanticText(for: selection.field),
           currentText.visibleText.contains("\n") {
            let splitResult = Self.isolateLine(in: currentText, at: targetRange.location)
            var replacementBlocks: [AdocBlock] = []
            var offsetInBlocks = 0
            if let before = splitResult.before {
                replacementBlocks.append(.paragraph(AdocParagraph(text: before)))
                offsetInBlocks = 1
            }
            replacementBlocks.append(.paragraph(AdocParagraph(text: splitResult.line)))
            if let after = splitResult.after {
                replacementBlocks.append(.paragraph(AdocParagraph(text: after)))
            }
            ism.blocks.replaceSubrange(targetIndex...targetIndex, with: replacementBlocks)
            targetIndex += offsetInBlocks
            let lineLen = (splitResult.line.visibleText as NSString).length
            let newLoc = min(max(0, targetRange.location - splitResult.lineStartOffset), lineLen)
            targetRange = NSRange(location: newLoc, length: min(targetRange.length, lineLen - newLoc))
        }

        if blockKind(at: targetIndex) != kind {
            transformBlock(at: targetIndex, to: kind)
        }
        if kind == .heading, let headingLevel {
            setHeadingLevel(headingLevel, at: targetIndex)
        }

        let updatedPath: String
        switch kind {
        case .orderedList, .unorderedList:
            updatedPath = selection.field.path.hasPrefix("item:") ? selection.field.path : "item:0"
        case .descriptionList:
            updatedPath = "term:0:value"
        case .table:
            updatedPath = "cell:0:0"
        default:
            updatedPath = "text"
        }

        return AsciiDocEditorSelection(
            field: AsciiDocEditorFieldKey(blockIndex: targetIndex, path: updatedPath),
            range: targetRange
        )
    }

    @discardableResult
    public mutating func applyEdit(
        in key: AsciiDocEditorFieldKey,
        range localRange: NSRange,
        replacement: String
    ) -> AsciiDocEditorSelection? {
        let normalized = replacement
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if !normalized.contains("\n") {
            guard let current = text(for: key) else { return nil }
            let updated = (current as NSString).replacingCharacters(in: localRange, with: normalized)
            if semanticText(for: key) != nil {
                _ = replaceSemanticText(for: key, in: localRange, with: normalized)
            } else {
                updateText(updated, for: key)
            }
            let cursor = localRange.location + (normalized as NSString).length
            return AsciiDocEditorSelection(field: key, range: NSRange(location: cursor, length: 0))
        }

        if key.blockIndex == -1, key.path == "title" {
            let currentTitle = semanticText(for: key) ?? AdocText(plain: title)
            let (before, after) = currentTitle.splittingVisibleText(at: localRange)
            let parts = normalized.components(separatedBy: "\n")
            let firstPart = parts[0]
            let updatedTitle = firstPart.isEmpty ? before : before.appending(AdocText(plain: firstPart))
            title = updatedTitle.plain
            if ism.header == nil { ism.header = AdocHeader() }
            ism.header?.title = updatedTitle.visibleText.isEmpty ? nil : updatedTitle

            var newBlocks: [AdocBlock] = []
            for idx in 1..<parts.count {
                let partText = AdocText(plain: parts[idx])
                let blockText = (idx == parts.count - 1) ? partText.appending(after) : partText
                newBlocks.append(.paragraph(AdocParagraph(text: blockText)))
            }
            ism.blocks.insert(contentsOf: newBlocks, at: 0)
            let lastBlockIndex = max(0, newBlocks.count - 1)
            let cursorOffset = (parts.last! as NSString).length
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: lastBlockIndex, path: "text"),
                range: NSRange(location: cursorOffset, length: 0)
            )
        }

        guard ism.blocks.indices.contains(key.blockIndex),
              let kind = blockKind(at: key.blockIndex) else { return nil }

        switch kind {
        case .listing, .verse, .equation, .table, .image, .xadDirective:
            guard let current = text(for: key) else { return nil }
            let updated = (current as NSString).replacingCharacters(in: localRange, with: normalized)
            if semanticText(for: key) != nil {
                _ = replaceSemanticText(for: key, in: localRange, with: normalized)
            } else {
                updateText(updated, for: key)
            }
            let cursor = localRange.location + (normalized as NSString).length
            return AsciiDocEditorSelection(field: key, range: NSRange(location: cursor, length: 0))

        case .unorderedList, .orderedList:
            return applyNewlineEditInList(
                blockIndex: key.blockIndex,
                path: key.path,
                localRange: localRange,
                normalized: normalized
            )

        case .descriptionList:
            return applyNewlineEditInDList(
                blockIndex: key.blockIndex,
                path: key.path,
                localRange: localRange,
                normalized: normalized
            )

        case .paragraph, .heading, .admonition:
            let currentText = semanticText(for: key) ?? AdocText(plain: text(for: key) ?? "")
            let (before, after) = currentText.splittingVisibleText(at: localRange)
            let parts = normalized.components(separatedBy: "\n")
            let firstText = parts[0].isEmpty ? before : before.appending(AdocText(plain: parts[0]))

            if semanticText(for: key) != nil {
                ism.blocks[key.blockIndex].setSemanticText(firstText, for: key.path)
            } else {
                ism.blocks[key.blockIndex].updateText(firstText.plain, for: key.path)
            }

            var newBlocks: [AdocBlock] = []
            for idx in 1..<parts.count {
                let partText = AdocText(plain: parts[idx])
                let blockText = (idx == parts.count - 1) ? partText.appending(after) : partText
                newBlocks.append(.paragraph(AdocParagraph(text: blockText)))
            }
            ism.blocks.insert(contentsOf: newBlocks, at: key.blockIndex + 1)
            let targetIndex = key.blockIndex + newBlocks.count
            let cursorOffset = (parts.last! as NSString).length
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: targetIndex, path: "text"),
                range: NSRange(location: cursorOffset, length: 0)
            )
        }
    }

    @discardableResult
    public mutating func deleteBackwardAtStart(of key: AsciiDocEditorFieldKey) -> AsciiDocEditorSelection? {
        guard key.blockIndex >= 0, ism.blocks.indices.contains(key.blockIndex) else { return nil }

        if case .list(var list) = ism.blocks[key.blockIndex],
           key.path.hasPrefix("item:"),
           let itemIndex = Int(key.path.split(separator: ":").last ?? ""),
           list.items.indices.contains(itemIndex) {
            if itemIndex == 0 {
                let firstItem = list.items.removeFirst()
                let paragraph = AdocBlock.paragraph(AdocParagraph(text: firstItem.principal))
                if list.items.isEmpty {
                    ism.blocks[key.blockIndex] = paragraph
                } else {
                    ism.blocks[key.blockIndex] = .list(list)
                    ism.blocks.insert(paragraph, at: key.blockIndex)
                }
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: key.blockIndex, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            } else {
                let removed = list.items.remove(at: itemIndex)
                let prevIndex = itemIndex - 1
                let joinOffset = (list.items[prevIndex].principal.visibleText as NSString).length
                list.items[prevIndex].principal = list.items[prevIndex].principal.appending(removed.principal)
                ism.blocks[key.blockIndex] = .list(list)
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: key.blockIndex, path: "item:\(prevIndex)"),
                    range: NSRange(location: joinOffset, length: 0)
                )
            }
        }

        if blockKind(at: key.blockIndex) == .heading,
           (semanticText(for: key)?.visibleText ?? text(for: key) ?? "").isEmpty {
            ism.blocks[key.blockIndex] = .paragraph(AdocParagraph(text: AdocText(plain: "")))
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: key.blockIndex, path: "text"),
                range: NSRange(location: 0, length: 0)
            )
        }

        guard key.blockIndex > 0, key.path == "text" else { return nil }
        let prevIndex = key.blockIndex - 1
        let currentAdocText = semanticText(for: key) ?? AdocText(plain: text(for: key) ?? "")

        if let prevKind = blockKind(at: prevIndex),
           prevKind == .paragraph || prevKind == .heading || prevKind == .listing || prevKind == .verse {
            let prevKey = AsciiDocEditorFieldKey(blockIndex: prevIndex, path: "text")
            let prevAdocText = semanticText(for: prevKey) ?? AdocText(plain: text(for: prevKey) ?? "")
            let joinOffset = (prevAdocText.visibleText as NSString).length
            let merged = prevAdocText.appending(currentAdocText)
            if ism.blocks[prevIndex].semanticText(for: "text") != nil {
                ism.blocks[prevIndex].setSemanticText(merged, for: "text")
            } else {
                ism.blocks[prevIndex].updateText(merged.plain, for: "text")
            }
            ism.blocks.remove(at: key.blockIndex)
            return AsciiDocEditorSelection(field: prevKey, range: NSRange(location: joinOffset, length: 0))
        }

        if case .list(var prevList) = ism.blocks[prevIndex], !prevList.items.isEmpty {
            let lastIdx = prevList.items.count - 1
            let joinOffset = (prevList.items[lastIdx].principal.visibleText as NSString).length
            prevList.items[lastIdx].principal = prevList.items[lastIdx].principal.appending(currentAdocText)
            ism.blocks[prevIndex] = .list(prevList)
            ism.blocks.remove(at: key.blockIndex)
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: prevIndex, path: "item:\(lastIdx)"),
                range: NSRange(location: joinOffset, length: 0)
            )
        }

        if currentAdocText.visibleText.isEmpty {
            ism.blocks.remove(at: key.blockIndex)
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: prevIndex, path: "text"),
                range: NSRange(location: 0, length: 0)
            )
        }

        return nil
    }

    private mutating func applyNewlineEditInList(
        blockIndex: Int,
        path: String,
        localRange: NSRange,
        normalized: String
    ) -> AsciiDocEditorSelection? {
        guard case .list(var list) = ism.blocks[blockIndex],
              path.hasPrefix("item:"),
              let itemIndex = Int(path.split(separator: ":").last ?? ""),
              list.items.indices.contains(itemIndex) else { return nil }

        let currentItem = list.items[itemIndex]
        if normalized == "\n",
           localRange.location == 0,
           localRange.length == 0,
           currentItem.principal.visibleText.isEmpty {
            let emptyParagraph = AdocBlock.paragraph(AdocParagraph(text: AdocText(plain: "")))
            if list.items.count == 1 {
                ism.blocks[blockIndex] = emptyParagraph
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            } else if itemIndex == 0 {
                list.items.removeFirst()
                ism.blocks[blockIndex] = .list(list)
                ism.blocks.insert(emptyParagraph, at: blockIndex)
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            } else if itemIndex == list.items.count - 1 {
                list.items.removeLast()
                ism.blocks[blockIndex] = .list(list)
                ism.blocks.insert(emptyParagraph, at: blockIndex + 1)
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: blockIndex + 1, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            } else {
                let trailingItems = Array(list.items[(itemIndex + 1)...])
                list.items = Array(list.items[..<itemIndex])
                ism.blocks[blockIndex] = .list(list)
                ism.blocks.insert(emptyParagraph, at: blockIndex + 1)
                ism.blocks.insert(.list(AdocList(kind: list.kind, items: trailingItems)), at: blockIndex + 2)
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: blockIndex + 1, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            }
        }

        let (before, after) = currentItem.principal.splittingVisibleText(at: localRange)
        let parts = normalized.components(separatedBy: "\n")
        list.items[itemIndex].principal = parts[0].isEmpty ? before : before.appending(AdocText(plain: parts[0]))

        var newItems: [AdocListItem] = []
        for idx in 1..<parts.count {
            let partText = AdocText(plain: parts[idx])
            let itemText = (idx == parts.count - 1) ? partText.appending(after) : partText
            newItems.append(AdocListItem(marker: currentItem.marker, principal: itemText))
        }
        list.items.insert(contentsOf: newItems, at: itemIndex + 1)
        ism.blocks[blockIndex] = .list(list)
        let targetItem = itemIndex + newItems.count
        let cursorOffset = (parts.last! as NSString).length
        return AsciiDocEditorSelection(
            field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "item:\(targetItem)"),
            range: NSRange(location: cursorOffset, length: 0)
        )
    }

    private mutating func applyNewlineEditInDList(
        blockIndex: Int,
        path: String,
        localRange: NSRange,
        normalized: String
    ) -> AsciiDocEditorSelection? {
        guard case .dlist(var list) = ism.blocks[blockIndex] else { return nil }
        let parts = path.split(separator: ":")
        guard parts.count == 3, let itemIndex = Int(parts[1]), list.items.indices.contains(itemIndex) else { return nil }

        if parts[0] == "term" {
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "definition:\(itemIndex):value"),
                range: NSRange(location: 0, length: 0)
            )
        } else if parts[0] == "definition" {
            if normalized == "\n",
               localRange.location == 0,
               localRange.length == 0,
               (list.items[itemIndex].principal?.visibleText ?? "").isEmpty {
                let emptyParagraph = AdocBlock.paragraph(AdocParagraph(text: AdocText(plain: "")))
                if list.items.count == 1 {
                    ism.blocks[blockIndex] = emptyParagraph
                    return AsciiDocEditorSelection(
                        field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "text"),
                        range: NSRange(location: 0, length: 0)
                    )
                }
                list.items.remove(at: itemIndex)
                ism.blocks[blockIndex] = .dlist(list)
                ism.blocks.insert(emptyParagraph, at: blockIndex + 1)
                return AsciiDocEditorSelection(
                    field: AsciiDocEditorFieldKey(blockIndex: blockIndex + 1, path: "text"),
                    range: NSRange(location: 0, length: 0)
                )
            }
            list.items.insert(
                AdocDListItem(term: AdocText(plain: "Term"), principal: AdocText(plain: "")),
                at: itemIndex + 1
            )
            ism.blocks[blockIndex] = .dlist(list)
            return AsciiDocEditorSelection(
                field: AsciiDocEditorFieldKey(blockIndex: blockIndex, path: "term:\(itemIndex + 1):value"),
                range: NSRange(location: 0, length: 0)
            )
        }
        return nil
    }

    private static func isolateLine(
        in text: AdocText,
        at offset: Int
    ) -> (before: AdocText?, line: AdocText, after: AdocText?, lineStartOffset: Int) {
        let visible = text.visibleText as NSString
        let safeOffset = min(max(0, offset), visible.length)

        var lineStart = 0
        if safeOffset > 0 {
            let searchRange = NSRange(location: 0, length: safeOffset)
            let prevNewline = visible.range(of: "\n", options: .backwards, range: searchRange)
            if prevNewline.location != NSNotFound {
                lineStart = NSMaxRange(prevNewline)
            }
        }

        var lineEnd = visible.length
        if safeOffset < visible.length {
            let searchRange = NSRange(location: safeOffset, length: visible.length - safeOffset)
            let nextNewline = visible.range(of: "\n", options: [], range: searchRange)
            if nextNewline.location != NSNotFound {
                lineEnd = nextNewline.location
            }
        }

        let before: AdocText? = lineStart > 0
            ? text.splittingVisibleText(at: NSRange(location: lineStart - 1, length: 1)).before
            : nil
        let after: AdocText? = lineEnd < visible.length
            ? text.splittingVisibleText(at: NSRange(location: lineEnd, length: 1)).after
            : nil

        let withoutAfter = lineEnd < visible.length
            ? text.splittingVisibleText(at: NSRange(location: lineEnd, length: visible.length - lineEnd)).before
            : text
        let line = lineStart > 0
            ? withoutAfter.splittingVisibleText(at: NSRange(location: 0, length: lineStart)).after
            : withoutAfter

        return (before, line, after, lineStart)
    }

    private static func flattenSections(in blocks: [AdocBlock]) -> [AdocBlock] {
        var result: [AdocBlock] = []
        for block in blocks {
            if case .section(var section) = block {
                let children = section.blocks
                section.blocks = []
                result.append(.section(section))
                result.append(contentsOf: flattenSections(in: children))
            } else {
                result.append(block)
            }
        }
        return result
    }

    @discardableResult
    public mutating func applyInlineMarkup(
        _ markup: AsciiDocInlineMarkup,
        to key: AsciiDocEditorFieldKey,
        selection: Range<String.Index>?
    ) -> Range<String.Index>? {
        guard let text = text(for: key) else { return nil }
        let applied = markup.applying(to: text, selection: selection)
        updateText(applied.text, for: key)
        return applied.selection
    }
}

public struct AsciiDocEditorFieldKey: Hashable, Sendable {
    public let blockIndex: Int
    public let path: String

    public init(blockIndex: Int, path: String) {
        self.blockIndex = blockIndex
        self.path = path
    }
}

public struct AsciiDocEditorSelection: Equatable, Sendable {
    public var field: AsciiDocEditorFieldKey
    public var range: NSRange

    public init(field: AsciiDocEditorFieldKey, range: NSRange) {
        self.field = field
        self.range = range
    }
}

public enum AsciiDocInlineMarkup: String, CaseIterable, Identifiable, Sendable {
    case emphasis
    case strong
    case code
    case mark
    case subscriptText
    case superscriptText

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .emphasis: return "Emphasis"
        case .strong: return "Strong"
        case .code: return "Code"
        case .mark: return "Mark"
        case .subscriptText: return "Subscript"
        case .superscriptText: return "Superscript"
        }
    }

    public var symbol: String {
        switch self {
        case .emphasis: return "italic"
        case .strong: return "bold"
        case .code: return "curlybraces"
        case .mark: return "highlighter"
        case .subscriptText: return "textformat.subscript"
        case .superscriptText: return "textformat.superscript"
        }
    }

    fileprivate var delimiter: String {
        switch self {
        case .emphasis: return "_"
        case .strong: return "*"
        case .code: return "`"
        case .mark: return "#"
        case .subscriptText: return "~"
        case .superscriptText: return "^"
        }
    }

    func wrapping(_ children: [AdocInline]) -> AdocInline {
        switch self {
        case .emphasis: return .emphasis(children, span: nil)
        case .strong: return .strong(children, span: nil)
        case .code: return .mono(children, span: nil)
        case .mark: return .mark(children, span: nil)
        case .subscriptText: return .subscript(children, span: nil)
        case .superscriptText: return .superscript(children, span: nil)
        }
    }

    fileprivate func applying(to text: String, selection: Range<String.Index>?) -> (text: String, selection: Range<String.Index>) {
        let range = selection ?? text.endIndex..<text.endIndex
        let replacement = "\(delimiter)\(text[range])\(delimiter)"
        let updated = text.replacingCharacters(in: range, with: replacement)
        let start = updated.index(range.lowerBound, offsetBy: delimiter.count)
        let end = updated.index(start, offsetBy: text.distance(from: range.lowerBound, to: range.upperBound))
        return (updated, start..<end)
    }
}

public enum AsciiDocEditorBlockKind: String, CaseIterable, Identifiable, Sendable {
    case heading
    case paragraph
    case unorderedList
    case orderedList
    case descriptionList
    case listing
    case verse
    case equation
    case table
    case admonition
    case image
    case xadDirective

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .heading: return "Heading"
        case .paragraph: return "Paragraph"
        case .unorderedList: return "Unordered List"
        case .orderedList: return "Ordered List"
        case .descriptionList: return "Description List"
        case .listing: return "Listing"
        case .verse: return "Verse"
        case .equation: return "Equation"
        case .table: return "Table"
        case .admonition: return "Admonition"
        case .image: return "Image"
        case .xadDirective: return "XAD Directive"
        }
    }

    fileprivate func makeBlock() -> AdocBlock {
        switch self {
        case .heading:
            return .section(AdocSection(level: 1, title: AdocText(plain: "New section")))
        case .paragraph:
            return .paragraph(AdocParagraph(text: AdocText(plain: "Write here")))
        case .unorderedList:
            return .list(AdocList(
                kind: .unordered(marker: "*"),
                items: [
                    AdocListItem(marker: "*", principal: AdocText(plain: "First item")),
                    AdocListItem(marker: "*", principal: AdocText(plain: "Second item"))
                ]
            ))
        case .orderedList:
            return .list(AdocList(
                kind: .ordered(marker: "."),
                items: [
                    AdocListItem(marker: ".", principal: AdocText(plain: "First step")),
                    AdocListItem(marker: ".", principal: AdocText(plain: "Second step"))
                ]
            ))
        case .descriptionList:
            return .dlist(AdocDList(
                items: [
                    AdocDListItem(term: AdocText(plain: "Term"), principal: AdocText(plain: "Definition"))
                ]
            ))
        case .listing:
            return .listing(AdocListing(text: AdocText(plain: "let answer = 42")))
        case .verse:
            return .verse(AdocVerse(text: AdocText(plain: "A line of verse")))
        case .equation:
            return .math(AdocMathBlock(kind: .latex, body: "E = mc^2", display: true))
        case .table:
            return .table(AdocTable(rows: [
                "| Column A | Column B",
                "| Value 1 | Value 2"
            ]))
        case .admonition:
            return .admonition(AdocAdmonition(
                kind: "note",
                blocks: [.paragraph(AdocParagraph(text: AdocText(plain: "Capture structured notes here.")))]
            ))
        case .image:
            return .blockMacro(AdocBlockMacro(name: "image", target: "", attributes: ["alt": "Image"]))
        case .xadDirective:
            return .blockMacro(AdocBlockMacro(name: "xad", target: "layout", attributes: [:]))
        }
    }
}

public enum AsciiDocAdmonitionKind: String, CaseIterable, Identifiable, Sendable {
    case note
    case tip
    case warning
    case caution
    case important
    case quote
    case example
    case sidebar
    case open

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public extension AsciiDocEditorDocument {
    static let sample = AsciiDocEditorDocument(
        ism: AdocDocument(
            header: AdocHeader(title: AdocText(plain: "Structured AsciiDoc Editing")),
            blocks: [
                .paragraph(AdocParagraph(text: AdocText(plain: "This editor now edits the ISM directly, so the structural view is the source of truth."))),
                .section(AdocSection(level: 1, title: AdocText(plain: "Inline formatting"))),
                .paragraph(AdocParagraph(text: AdocText(plain: "Select text and use the toolbar for *strong*, _emphasis_, `code`, and #mark#."))),
                .list(AdocList(
                    kind: .unordered(marker: "*"),
                    items: [
                        AdocListItem(marker: "*", principal: AdocText(plain: "WYSIWYM means the block structure is what you edit")),
                        AdocListItem(marker: "*", principal: AdocText(plain: "No rendered preview is required for the basic workflow"))
                    ]
                )),
                .section(AdocSection(level: 1, title: AdocText(plain: "Tables and equations"))),
                .table(AdocTable(rows: [
                    "| Feature | State",
                    "| ISM editing | Direct",
                    "| Equations | Stem blocks"
                ])),
                .math(AdocMathBlock(kind: .latex, body: "\\int_a^b f(x) dx", display: true)),
                .admonition(AdocAdmonition(
                    kind: "note",
                    blocks: [.paragraph(AdocParagraph(text: AdocText(plain: "The editor UI is a structural authoring surface over ISM, not a preview pane.")))]
                ))
            ]
        )
    )
}

private extension AdocBlock {
    func semanticText(for path: String) -> AdocText? {
        switch self {
        case .section(let value) where path == "text": return value.title
        case .discreteHeading(let value) where path == "text": return value.title
        case .paragraph(let value) where path == "text": return value.text
        case .listing(let value) where path == "text": return value.text
        case .literalBlock(let value) where path == "text": return value.text
        case .verse(let value) where path == "text": return value.text
        case .list(let value):
            guard path.hasPrefix("item:"), let index = Int(path.split(separator: ":").last ?? ""),
                  value.items.indices.contains(index) else { return nil }
            return value.items[index].principal
        case .dlist(let value):
            let parts = path.split(separator: ":")
            guard parts.count == 3, let index = Int(parts[1]), value.items.indices.contains(index) else { return nil }
            if parts[0] == "term" { return value.items[index].term }
            if parts[0] == "definition" { return value.items[index].principal }
            return nil
        default: return nil
        }
    }

    mutating func setSemanticText(_ text: AdocText, for path: String) {
        switch self {
        case .section(var value) where path == "text":
            value.title = text; self = .section(value)
        case .discreteHeading(var value) where path == "text":
            value.title = text; self = .discreteHeading(value)
        case .paragraph(var value) where path == "text":
            value.text = text; self = .paragraph(value)
        case .listing(var value) where path == "text":
            value.text = text; self = .listing(value)
        case .literalBlock(var value) where path == "text":
            value.text = text; self = .literalBlock(value)
        case .verse(var value) where path == "text":
            value.text = text; self = .verse(value)
        case .list(var value):
            guard path.hasPrefix("item:"), let index = Int(path.split(separator: ":").last ?? ""),
                  value.items.indices.contains(index) else { return }
            value.items[index].principal = text; self = .list(value)
        case .dlist(var value):
            let parts = path.split(separator: ":")
            guard parts.count == 3, let index = Int(parts[1]), value.items.indices.contains(index) else { return }
            if parts[0] == "term" { value.items[index].term = text }
            else if parts[0] == "definition" { value.items[index].principal = text }
            else { return }
            self = .dlist(value)
        default: return
        }
    }

    func text(for path: String) -> String? {
        switch self {
        case .section(let section) where path == "text":
            return section.title.plain
        case .discreteHeading(let heading) where path == "text":
            return heading.title.plain
        case .paragraph(let paragraph) where path == "text":
            return paragraph.text.plain
        case .listing(let listing) where path == "text":
            return listing.text.plain
        case .literalBlock(let block) where path == "text":
            return block.text.plain
        case .verse(let verse) where path == "text":
            return verse.text?.plain ?? ""
        case .math(let math) where path == "text":
            return math.body
        case .blockMacro(let macro) where path == "text":
            return macro.target ?? ""
        case .admonition(let admonition) where path == "text":
            return admonition.blocks.firstParagraphText
        case .quote(let quote) where path == "text":
            return quote.blocks.firstParagraphText
        case .example(let example) where path == "text":
            return example.blocks.firstParagraphText
        case .sidebar(let sidebar) where path == "text":
            return sidebar.blocks.firstParagraphText
        case .open(let open) where path == "text":
            return open.blocks.firstParagraphText
        case .list(let list):
            guard path.hasPrefix("item:"), let itemIndex = Int(path.split(separator: ":").last ?? ""),
                  list.items.indices.contains(itemIndex) else { return nil }
            return list.items[itemIndex].principal.plain
        case .dlist(let list):
            let parts = path.split(separator: ":")
            guard parts.count == 3, let entryIndex = Int(parts[1]), list.items.indices.contains(entryIndex) else { return nil }
            switch parts[0] {
            case "term": return list.items[entryIndex].term.plain
            case "definition": return list.items[entryIndex].principal?.plain ?? ""
            default: return nil
            }
        case .table(let table):
            let parts = path.split(separator: ":")
            let rows = AsciiDocEditorDocument.parseTableRows(from: table)
            guard parts.count == 3, parts[0] == "cell",
                  let row = Int(parts[1]), let column = Int(parts[2]),
                  rows.indices.contains(row), rows[row].indices.contains(column) else { return nil }
            return rows[row][column]
        default:
            return nil
        }
    }

    mutating func updateText(_ text: String, for path: String) {
        switch self {
        case .section(var section) where path == "text":
            section.title = AdocText(plain: text)
            self = .section(section)
        case .discreteHeading(var heading) where path == "text":
            heading.title = AdocText(plain: text)
            self = .discreteHeading(heading)
        case .paragraph(var paragraph) where path == "text":
            paragraph.text = AdocText(plain: text)
            self = .paragraph(paragraph)
        case .listing(var listing) where path == "text":
            listing.text = AdocText(plain: text)
            self = .listing(listing)
        case .literalBlock(var block) where path == "text":
            block.text = AdocText(plain: text)
            self = .literalBlock(block)
        case .verse(var verse) where path == "text":
            verse.text = AdocText(plain: text)
            self = .verse(verse)
        case .math(var math) where path == "text":
            math.body = text
            self = .math(math)
        case .blockMacro(var macro) where path == "text":
            macro.target = text
            self = .blockMacro(macro)
        case .admonition(var admonition) where path == "text":
            admonition.blocks = [.paragraph(AdocParagraph(text: AdocText(plain: text)))]
            self = .admonition(admonition)
        case .quote(var quote) where path == "text":
            quote.blocks = [.paragraph(AdocParagraph(text: AdocText(plain: text)))]
            self = .quote(quote)
        case .example(var example) where path == "text":
            example.blocks = [.paragraph(AdocParagraph(text: AdocText(plain: text)))]
            self = .example(example)
        case .sidebar(var sidebar) where path == "text":
            sidebar.blocks = [.paragraph(AdocParagraph(text: AdocText(plain: text)))]
            self = .sidebar(sidebar)
        case .open(var open) where path == "text":
            open.blocks = [.paragraph(AdocParagraph(text: AdocText(plain: text)))]
            self = .open(open)
        case .list(var list):
            guard path.hasPrefix("item:"), let itemIndex = Int(path.split(separator: ":").last ?? ""),
                  list.items.indices.contains(itemIndex) else { return }
            list.items[itemIndex].principal = AdocText(plain: text)
            self = .list(list)
        case .dlist(var list):
            let parts = path.split(separator: ":")
            guard parts.count == 3, let entryIndex = Int(parts[1]), list.items.indices.contains(entryIndex) else { return }
            switch parts[0] {
            case "term":
                list.items[entryIndex].term = AdocText(plain: text)
            case "definition":
                list.items[entryIndex].principal = AdocText(plain: text)
            default:
                return
            }
            self = .dlist(list)
        case .table(var table):
            let parts = path.split(separator: ":")
            guard parts.count == 3, parts[0] == "cell",
                  let row = Int(parts[1]), let column = Int(parts[2]),
                  table.rows.indices.contains(row),
                  table.rows[row].cells.indices.contains(column) else { return }
            table.rows[row].cells[column].text = text
            self = .table(table)
        default:
            return
        }
    }

    mutating func setHeadingLevel(_ level: Int) {
        switch self {
        case .section(var section):
            section.level = level
            self = .section(section)
        case .discreteHeading(var heading):
            heading.level = level
            self = .discreteHeading(heading)
        default:
            return
        }
    }

    var admonitionKind: AsciiDocAdmonitionKind? {
        switch self {
        case .admonition(let admonition):
            return AsciiDocAdmonitionKind(rawValue: admonition.kind?.lowercased() ?? "note")
        case .quote:
            return .quote
        case .example:
            return .example
        case .sidebar:
            return .sidebar
        case .open:
            return .open
        default:
            return nil
        }
    }

    mutating func setAdmonitionKind(_ kind: AsciiDocAdmonitionKind) {
        switch kind {
        case .note, .tip, .warning, .caution, .important:
            let blocks = contentBlocks
            self = .admonition(AdocAdmonition(kind: kind.rawValue, blocks: blocks))
        case .quote:
            self = .quote(AdocQuote(blocks: contentBlocks))
        case .example:
            self = .example(AdocExample(blocks: contentBlocks))
        case .sidebar:
            self = .sidebar(AdocSidebar(blocks: contentBlocks))
        case .open:
            self = .open(AdocOpen(blocks: contentBlocks))
        }
    }

    mutating func appendListItem() {
        switch self {
        case .list(var list):
            let marker: String
            switch list.kind {
            case .ordered(let currentMarker):
                marker = currentMarker
            case .unordered(let currentMarker):
                marker = currentMarker
            case .callout:
                marker = "<1>"
            }
            list.items.append(AdocListItem(marker: marker, principal: AdocText(plain: "New item")))
            self = .list(list)
        case .dlist(var list):
            list.items.append(AdocDListItem(term: AdocText(plain: "Term"), principal: AdocText(plain: "Definition")))
            self = .dlist(list)
        default:
            return
        }
    }

    mutating func appendTableRow() {
        guard case .table(var table) = self else { return }
        let columns = table.rows.first?.cells.count ?? 2
        table.rows.append(AdocTableRow(
            cells: (0..<columns).map { _ in AdocTableCell(text: "") }
        ))
        self = .table(table)
    }

    mutating func removeTableRow(rowIndex: Int?) {
        guard case .table(var table) = self, table.rows.count > 1 else { return }
        let target = rowIndex.flatMap { table.rows.indices.contains($0) ? $0 : nil } ?? (table.rows.count - 1)
        table.rows.remove(at: target)
        if table.headerRowCount > table.rows.count {
            table.headerRowCount = table.rows.count
        }
        self = .table(table)
    }

    mutating func appendTableColumn() {
        guard case .table(var table) = self else { return }
        if table.rows.isEmpty {
            table.rows = [AdocTableRow(cells: [AdocTableCell(text: ""), AdocTableCell(text: "")])]
        } else {
            for index in table.rows.indices {
                table.rows[index].cells.append(AdocTableCell(text: ""))
            }
        }
        self = .table(table)
    }

    mutating func removeTableColumn(columnIndex: Int?) {
        guard case .table(var table) = self,
              let firstRow = table.rows.first, firstRow.cells.count > 1 else { return }
        for index in table.rows.indices {
            guard table.rows[index].cells.count > 1 else { continue }
            let target = columnIndex.flatMap { table.rows[index].cells.indices.contains($0) ? $0 : nil }
                ?? (table.rows[index].cells.count - 1)
            table.rows[index].cells.remove(at: target)
        }
        self = .table(table)
    }

    func canTransform(to kind: AsciiDocEditorBlockKind) -> Bool {
        switch kind {
        case .paragraph, .heading, .listing, .verse, .admonition, .orderedList, .unorderedList:
            switch self {
            case .paragraph, .section, .discreteHeading, .listing, .literalBlock, .verse,
                 .admonition, .quote, .example, .sidebar, .open, .list:
                return true
            default:
                return false
            }
        case .descriptionList, .equation, .table, .image, .xadDirective:
            return false
        }
    }

    mutating func transform(to kind: AsciiDocEditorBlockKind) {
        guard canTransform(to: kind) else { return }

        if case .list(var list) = self {
            switch kind {
            case .orderedList:
                list.kind = .ordered(marker: ".")
                list.items = list.items.map { item in
                    var updated = item
                    updated.marker = "."
                    return updated
                }
                self = .list(list)
                return
            case .unorderedList:
                list.kind = .unordered(marker: "*")
                list.items = list.items.map { item in
                    var updated = item
                    updated.marker = "*"
                    return updated
                }
                self = .list(list)
                return
            default:
                break
            }
        }

        let resolvedText: AdocText
        if let semantic = semanticText(for: "text") {
            resolvedText = semantic
        } else if case .list(let list) = self {
            if list.items.count == 1 {
                resolvedText = list.items[0].principal
            } else {
                resolvedText = AdocText(plain: list.items.map(\.principal.plain).joined(separator: "\n"))
            }
        } else {
            resolvedText = AdocText(plain: text(for: "text") ?? "")
        }

        switch kind {
        case .paragraph:
            self = .paragraph(AdocParagraph(text: resolvedText))
        case .heading:
            let level: Int
            switch self {
            case .section(let section):
                level = section.level
            case .discreteHeading(let heading):
                level = heading.level
            default:
                level = 1
            }
            self = .section(AdocSection(level: level, title: resolvedText))
        case .listing:
            self = .listing(AdocListing(text: resolvedText))
        case .verse:
            self = .verse(AdocVerse(text: resolvedText))
        case .admonition:
            self = .admonition(AdocAdmonition(
                kind: admonitionKind?.rawValue ?? "note",
                blocks: [.paragraph(AdocParagraph(text: resolvedText))]
            ))
        case .orderedList:
            let items: [AdocListItem]
            if resolvedText.visibleText.contains("\n") {
                items = resolvedText.plain
                    .split(whereSeparator: \.isNewline)
                    .map { AdocListItem(marker: ".", principal: AdocText(plain: String($0))) }
            } else {
                items = [AdocListItem(marker: ".", principal: resolvedText)]
            }
            self = .list(AdocList(
                kind: .ordered(marker: "."),
                items: items.isEmpty ? [AdocListItem(marker: ".", principal: resolvedText)] : items
            ))
        case .unorderedList:
            let items: [AdocListItem]
            if resolvedText.visibleText.contains("\n") {
                items = resolvedText.plain
                    .split(whereSeparator: \.isNewline)
                    .map { AdocListItem(marker: "*", principal: AdocText(plain: String($0))) }
            } else {
                items = [AdocListItem(marker: "*", principal: resolvedText)]
            }
            self = .list(AdocList(
                kind: .unordered(marker: "*"),
                items: items.isEmpty ? [AdocListItem(marker: "*", principal: resolvedText)] : items
            ))
        case .descriptionList, .equation, .table, .image, .xadDirective:
            return
        }
    }

    private var contentBlocks: [AdocBlock] {
        switch self {
        case .admonition(let admonition): return admonition.blocks
        case .quote(let quote): return quote.blocks
        case .example(let example): return example.blocks
        case .sidebar(let sidebar): return sidebar.blocks
        case .open(let open): return open.blocks
        default:
            return [.paragraph(AdocParagraph(text: AdocText(plain: text(for: "text") ?? "")))]
        }
    }
}

private extension Array where Element == AdocBlock {
    var firstParagraphText: String {
        for block in self {
            if case .paragraph(let paragraph) = block {
                return paragraph.text.plain
            }
        }
        return ""
    }
}

extension AsciiDocEditorDocument {
    fileprivate static func parseTableRows(from table: AdocTable) -> [[String]] {
        let rows = table.rows.map { row in row.cells.map(\.text) }
        return rows.isEmpty ? [["", ""]] : rows
    }
}
