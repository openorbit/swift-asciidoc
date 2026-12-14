// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Two numbering sequences separated by an anchored top-level section. The
/// body's numbering comes from NativePDFOptions.pageNumbering (decimal from
/// one by default). Blank alignment pages count in their current sequence.
public struct NativePDFBookLayout: Sendable {
    public enum ChapterStart: String, Sendable { case flow, page, recto }
    public var bodyStartID: String
    public var frontMatterNumbering: NativePDFPageNumbering
    public var chapterStarts: ChapterStart
    public init(bodyStartID: String, frontMatterNumbering: NativePDFPageNumbering = .init(style: .lowerRoman),
                chapterStarts: ChapterStart = .page) {
        self.bodyStartID = bodyStartID; self.frontMatterNumbering = frontMatterNumbering
        self.chapterStarts = chapterStarts
    }
}

struct PositionedPageSequence: Codable {
    let name: String
    let startPage: Int
    let pageCount: Int
    let style: String
    let start: Int
    let format: String
}

struct BookLayoutPlan {
    let options: NativePDFBookLayout
    let bodyBlockID: Int
    let chapterIDs: Set<Int>

    init(_ options: NativePDFBookLayout, blocks: [FlowBlock]) throws {
        guard !options.bodyStartID.isEmpty,
              options.bodyStartID == options.bodyStartID.trimmingCharacters(in: .whitespacesAndNewlines),
              let index = blocks.firstIndex(where: { $0.references.contains { $0.id == options.bodyStartID } }),
              blocks[index].bookmarkLevel == 1, blocks[index].listPath.isEmpty else {
            throw NativePDFError.unsupported("Book bodyStartID must identify an anchored top-level section.")
        }
        _ = try options.frontMatterNumbering.label(page: 0)
        self.options = options; bodyBlockID = blocks[index].id
        chapterIDs = Set(blocks[index...].filter { $0.bookmarkLevel == 1 && $0.listPath.isEmpty }.map(\.id))
    }

    /// Run after endnote collection, keeping the previous section's Notes before
    /// its closing page break. Authored and automatic page breaks coalesce.
    func prepare(_ blocks: [FlowBlock]) -> [FlowBlock] {
        var nextID = (blocks.map(\.id).max() ?? -1) + 1
        var result: [FlowBlock] = []
        for var block in blocks {
            if block.id == bodyBlockID || (options.chapterStarts != .flow && chapterIDs.contains(block.id)) {
                result.append(.init(id: nextID, kind: .pageBreak, runs: [])); nextID += 1
                block.startsNewPage = true
            }
            result.append(block)
        }
        return result
    }

    /// Insert recto alignment pages only after note reflow. They must never
    /// become body regions or receive queued note fragments. This runs inside
    /// generated-content iteration so labels, links, and contents converge on
    /// the final physical pages rather than a pre-insertion page count.
    func align(_ layout: inout PageLayout, fonts: FontCatalog) throws {
        guard options.chapterStarts == .recto else { return }
        var starts: Set<Int> = []
        for id in chapterIDs {
            guard let start = NavigationResolver.start(id, layout: layout, fonts: fonts), start.column == 0 else {
                throw NativePDFError.unsupported("A book chapter must start in the first column of its own page.")
            }
            starts.insert(start.page)
        }
        var mapping: [Int] = [], blanks: [Int] = []
        var inserted = 0
        for page in 0..<layout.pageCount {
            let physical = page + inserted
            if starts.contains(page), physical % 2 == 1 {
                blanks.append(physical); inserted += 1
            }
            mapping.append(page + inserted)
        }
        layout.remapPages(mapping)
        layout.blankPages = blanks
    }
}

enum PageSequences {
    static func resolve(_ layout: inout PageLayout, numbering: NativePDFPageNumbering,
                        book: BookLayoutPlan?, fonts: FontCatalog) throws {
        var bodyStart = 0
        if let book {
            guard let start = NavigationResolver.start(book.bodyBlockID, layout: layout, fonts: fonts), start.column == 0 else {
                throw NativePDFError.unsupported("The book body has no first-column destination.")
            }
            bodyStart = start.page
        }
        var sequences: [PositionedPageSequence] = []
        func append(_ name: String, start: Int, count: Int, policy: NativePDFPageNumbering) {
            if count > 0 {
                sequences.append(.init(name: name, startPage: start, pageCount: count,
                    style: policy.style.rawValue, start: policy.start, format: policy.format))
            }
        }
        if let book { append("frontMatter", start: 0, count: bodyStart, policy: book.options.frontMatterNumbering) }
        append(book == nil ? "document" : "body", start: bodyStart, count: layout.pageCount - bodyStart, policy: numbering)
        layout.pageSequences = sequences
        layout.pageLabels = try (0..<layout.pageCount).map { page in
            if let book, page < bodyStart { return try book.options.frontMatterNumbering.label(page: page) }
            return try numbering.label(page: page - bodyStart)
        }
    }
}

extension PageLayout {
    /// All coordinates are still in the common recto frame. Page furniture
    /// applies per-side horizontal translation after this page-index remap.
    mutating func remapPages(_ mapping: [Int]) {
        for i in lines.indices { lines[i].page = mapping[lines[i].page] }
        for i in images.indices { images[i].page = mapping[images[i].page] }
        for i in tableRows.indices { tableRows[i].page = mapping[tableRows[i].page] }
        for i in verbatimFragments.indices { verbatimFragments[i].page = mapping[verbatimFragments[i].page] }
        for i in destinations.indices { destinations[i].page = mapping[destinations[i].page] }
        for i in noteDestinations.indices { noteDestinations[i].page = mapping[noteDestinations[i].page] }
        for i in bookmarks.indices { bookmarks[i].page = mapping[bookmarks[i].page] }
        for i in links.indices { links[i].page = mapping[links[i].page] }
        for i in registeredObjects.indices { registeredObjects[i].page = mapping[registeredObjects[i].page] }
        for i in footnotes.indices { footnotes[i].page = mapping[footnotes[i].page] }
        for i in pageFootnoteAreas.indices { pageFootnoteAreas[i].page = mapping[pageFootnoteAreas[i].page] }
        pageNoteBudgetRequests = Dictionary(uniqueKeysWithValues: pageNoteBudgetRequests.map { (mapping[$0.key], $0.value) })
    }
}
