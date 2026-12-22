// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Printed labels for one continuous sequence of pages. Page parity always
/// follows physical sheets, independently of the starting label.
public struct NativePDFPageNumbering: Sendable {
    public enum Style: String, Sendable { case decimal, lowerRoman, upperRoman }
    public var style: Style
    public var start: Int
    public var format: String
    public init(style: Style = .decimal, start: Int = 1, format: String = "{n}") {
        self.style = style; self.start = start; self.format = format
    }
    func label(page: Int) throws -> String {
        let (number, overflow) = start.addingReportingOverflow(page)
        guard start > 0, page >= 0, !overflow, format.contains("{n}"),
              !format.replacingOccurrences(of: "{n}", with: "").contains(where: { $0 == "{" || $0 == "}" }),
              Self.singleLine(format) else {
            throw NativePDFError.unsupported("Page numbering needs a positive start and a single-line format containing {n}; the sequence must not overflow.")
        }
        let digits: String
        if style == .decimal { digits = String(number) }
        else {
            guard number <= 3999 else { throw NativePDFError.unsupported("Roman page labels support 1...3999.") }
            var remainder = number
            var roman = ""
            for (value, text) in [(1000,"M"),(900,"CM"),(500,"D"),(400,"CD"),(100,"C"),(90,"XC"),
                                   (50,"L"),(40,"XL"),(10,"X"),(9,"IX"),(5,"V"),(4,"IV"),(1,"I")] {
                while remainder >= value { roman += text; remainder -= value }
            }
            digits = style == .lowerRoman ? roman.lowercased() : roman
        }
        return format.replacingOccurrences(of: "{n}", with: digits)
    }
    static func singleLine(_ text: String) -> Bool {
        text == text.trimmingCharacters(in: .whitespacesAndNewlines) &&
        !text.contains(where: \.isNewline) &&
        !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
    }
    static func resolve(_ counters: CounterConfiguration) throws -> Self {
        guard let policy = counters.policies["page"] else { return .init() }
        guard !policy.withinSection else { throw NativePDFError.unsupported("Section-scoped page counters are unsupported; use bookLayout for a body-numbering restart.") }
        let result = Self(start: policy.start, format: policy.format)
        _ = try result.label(page: 0)
        return result
    }
}

/// Templates expand {document}, {chapter}, {section}, {page}, {pages} (physical
/// count), and {last-page}. Double braces escape literal braces. Side-specific
/// templates override their common template; an empty template suppresses it.
public struct NativePDFRunningContent: Sendable {
    public enum Alignment: String, Sendable { case left, center, right, inner, outer }
    public var header: String?
    public var footer: String?
    public var rectoHeader: String?
    public var versoHeader: String?
    public var rectoFooter: String?
    public var versoFooter: String?
    public var headerAlignment: Alignment
    public var footerAlignment: Alignment
    public var suppressFirstPage: Bool
    public var headerRule: Bool
    public init(header: String? = nil, footer: String? = nil,
                rectoHeader: String? = nil, versoHeader: String? = nil,
                rectoFooter: String? = nil, versoFooter: String? = nil,
                headerAlignment: Alignment = .outer, footerAlignment: Alignment = .outer,
                suppressFirstPage: Bool = false, headerRule: Bool = true) {
        self.header = header; self.footer = footer; self.rectoHeader = rectoHeader; self.versoHeader = versoHeader
        self.rectoFooter = rectoFooter; self.versoFooter = versoFooter
        self.headerAlignment = headerAlignment; self.footerAlignment = footerAlignment
        self.suppressFirstPage = suppressFirstPage; self.headerRule = headerRule
    }
}

struct PageFrame: Codable {
    let page: Int
    let side: String
    let left: Double
    let right: Double
    let label: String
    let chapter: String
    let section: String
    var sequence: String = "document"
    var isBlank: Bool = false
}

struct PositionedRunningText: Codable {
    let page: Int
    let band: String
    let fullText: String
    let text: String
    let truncated: Bool
    let x: Double
    let baseline: Double
    let width: Double
    let rule: Bool
}

enum PageFurniture {
    static func expand(_ template: String, values: [String: String]) throws -> String {
        guard NativePDFPageNumbering.singleLine(template) else {
            throw NativePDFError.unsupported("Running templates must be single-line text without outer whitespace or control characters.")
        }
        var result = ""
        var index = template.startIndex
        while index < template.endIndex {
            let character = template[index]
            let next = template.index(after: index)
            if character == "{" {
                if next < template.endIndex, template[next] == "{" {
                    result.append("{"); index = template.index(after: next); continue
                }
                guard let end = template[next...].firstIndex(of: "}"), let value = values[String(template[next..<end])] else {
                    throw NativePDFError.unsupported("Unknown or unclosed running-text placeholder.")
                }
                result += value; index = template.index(after: end)
            } else if character == "}" {
                guard next < template.endIndex, template[next] == "}" else {
                    throw NativePDFError.unsupported("Unmatched brace in running template.")
                }
                result.append("}"); index = template.index(after: next)
            } else { result.append(character); index = next }
        }
        return result
    }

    static func apply(to layout: inout PageLayout, blocks: [FlowBlock], document: AdocDocument,
                      geometry: PageGeometry, numbering: NativePDFPageNumbering, decoration: NativePDFDecoration,
                      fonts: FontCatalog, style: NativePDFStyle) throws {
        try geometry.validate()
        if layout.pageLabels.isEmpty {
            try PageSequences.resolve(&layout, numbering: numbering, book: nil, fonts: fonts)
        }
        let labels = layout.pageLabels
        var running = decoration.running
        if running == nil {
            let header = document.attributes["running.header"] ?? nil
            let footer = document.attributes["running.footer"] ?? nil
            if header != nil || footer != nil { running = .init(header: header, footer: footer) }
        }
        if let running {
            guard decoration.header == nil, decoration.footer == nil, !decoration.pageNumbers else {
                throw NativePDFError.unsupported("Use running templates or static decorations in one render.")
            }
            // Validate every override, including ones hidden by first-page suppression.
            let empty = Dictionary(uniqueKeysWithValues: ["document","chapter","section","page","pages","last-page"].map { ($0, "") })
            for template in [running.header,running.footer,running.rectoHeader,running.versoHeader,running.rectoFooter,running.versoFooter].compactMap({ $0 }) {
                _ = try expand(template, values: empty)
            }
        }
        struct Heading { let blockID: Int; let level: Int; let text: String; let start: NavigationResolver.Start }
        let headings: [Heading] = blocks.compactMap { block in
            guard let level = block.bookmarkLevel, let start = NavigationResolver.start(block.id, layout: layout, fonts: fonts) else { return nil }
            let text = block.runs.filter { $0.footnote == nil }.map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return Heading(blockID: block.id, level: level, text: text, start: start)
        }
        let headingIDs = Set(headings.map(\.blockID))
        func before(_ column: Int, _ top: Double, _ otherColumn: Int, _ otherTop: Double) -> Bool {
            column < otherColumn || (column == otherColumn && top <= otherTop + 0.00001)
        }
        var chapter = "", section = ""
        let title = (document.header?.title?.inlines.nativeLabelText ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for page in 0..<layout.pageCount {
            let margins = geometry.margins(page: page)
            let onPage = headings.filter { $0.start.page == page }
            // Headings at the opening of a page update its header. A later
            // heading changes carried context for the following page only.
            var bodyStarts = layout.lines.filter { $0.page == page && !headingIDs.contains($0.blockID) && $0.kind != .footnote && $0.kind != .generatedPageNumber }.map {
                let line = $0
                let math = line.runs.compactMap { run in run.equation.map { fonts.equation($0, size: line.size).ascent } }.max() ?? 0
                return (line.column, line.baseline - max(math, fonts[line.runs.first?.style ?? .regular].pdf.ascent(forSize: line.size)))
            }
            bodyStarts += layout.images.filter { $0.page == page }.map { ($0.column, $0.top) }
            let firstBody = bodyStarts.min { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
            func update(_ heading: Heading) {
                if heading.level == 1 { chapter = heading.text }
                section = heading.text
            }
            for heading in onPage where firstBody.map({ before(heading.start.column, heading.start.top, $0.0, $0.1) }) ?? true { update(heading) }
            let frame = PageFrame(page: page, side: page % 2 == 0 ? "recto" : "verso", left: margins.left,
                right: margins.right, label: labels[page], chapter: chapter, section: section,
                sequence: layout.pageSequences.first { page >= $0.startPage && page < $0.startPage + $0.pageCount }?.name ?? "document",
                isBlank: layout.blankPages.contains(page))
            layout.pageFrames.append(frame)
            if let running, !frame.isBlank, !(running.suppressFirstPage && page == 0) {
                let values = ["document": title, "chapter": chapter, "section": section, "page": labels[page],
                              "pages": String(layout.pageCount), "last-page": labels.last ?? ""]
                let recto = page % 2 == 0
                let header = (recto ? running.rectoHeader : running.versoHeader) ?? running.header
                let footer = (recto ? running.rectoFooter : running.versoFooter) ?? running.footer
                for (band, template, alignment) in [("header",header,running.headerAlignment),("footer",footer,running.footerAlignment)] {
                    guard let template, !template.isEmpty else { continue }
                    let full = try expand(template, values: values)
                    guard !full.contains(where: \.isNewline),
                          !full.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else {
                        throw NativePDFError.unsupported("Running-text values must not contain newlines or control characters.")
                    }
                    guard !full.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                    let margin = band == "header" ? layout.top : layout.bottom
                    guard margin >= max(24, style.runningTextSize * 3) else {
                        throw NativePDFError.unsupported("Running text needs a margin of at least three text sizes (minimum 24pt).")
                    }
                    let font = fonts[.regular].pdf, size = style.runningTextSize
                    guard font.ascent(forSize: size) < margin / 2,
                          font.descent(forSize: size) < margin / 2 else {
                        throw NativePDFError.unsupported("Running font metrics do not fit the reserved margin.")
                    }
                    let width: (String) -> Double = { font.width(of: $0, size: size) }
                    var text = full
                    if width(text) > layout.contentWidth {
                        let characters = Array(full)
                        var low = 0, high = characters.count
                        while low < high {
                            let mid = (low + high + 1) / 2
                            if width(String(characters.prefix(mid)) + "…") <= layout.contentWidth { low = mid } else { high = mid - 1 }
                        }
                        text = String(characters.prefix(low)).trimmingCharacters(in: .whitespaces) + "…"
                        guard width(text) <= layout.contentWidth else { throw NativePDFError.invalidPageGeometry }
                    }
                    let measured = width(text)
                    let right = alignment == .right || (alignment == .outer && recto) || (alignment == .inner && !recto)
                    let x = alignment == .center ? margins.left + (layout.contentWidth - measured) / 2 :
                        right ? layout.width - margins.right - measured : margins.left
                    layout.runningText.append(.init(page: page, band: band, fullText: full, text: text,
                        truncated: text != full, x: x, baseline: band == "header" ? margin / 2 : layout.height - margin / 2,
                        width: measured, rule: band == "header" && running.headerRule))
                }
            }
            for heading in onPage { update(heading) }
        }
        // Both sides retain the same line measure and vertical body extent.
        // Translate only after all generated-list and note reflow passes finish.
        func shift(_ page: Int) -> Double { geometry.margins(page: page).left - layout.left }
        let shifts = (0..<layout.pageCount).map(shift)
        for i in layout.lines.indices {
            let delta = shifts[layout.lines[i].page]
            layout.lines[i].x += delta
            layout.lines[i].marker?.x += delta
        }
        for i in layout.images.indices {
            let delta = shifts[layout.images[i].page]
            layout.images[i].x += delta; layout.images[i].regionX += delta
        }
        for i in layout.tableRows.indices {
            let delta = shifts[layout.tableRows[i].page]
            layout.tableRows[i].x += delta
            for j in layout.tableRows[i].cells.indices { layout.tableRows[i].cells[j].x += delta }
        }
        for i in layout.verbatimFragments.indices { layout.verbatimFragments[i].x += shifts[layout.verbatimFragments[i].page] }
        for i in layout.destinations.indices { layout.destinations[i].x += shifts[layout.destinations[i].page] }
        for i in layout.noteDestinations.indices { layout.noteDestinations[i].x += shifts[layout.noteDestinations[i].page] }
        for i in layout.bookmarks.indices { layout.bookmarks[i].x += shifts[layout.bookmarks[i].page] }
        for i in layout.links.indices { layout.links[i].x += shifts[layout.links[i].page] }
        for i in layout.registeredObjects.indices { layout.registeredObjects[i].x += shifts[layout.registeredObjects[i].page] }
        for i in layout.pageFootnoteAreas.indices { layout.pageFootnoteAreas[i].x += shifts[layout.pageFootnoteAreas[i].page] }
    }
}
