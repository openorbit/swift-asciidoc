// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct LinkTarget: Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable { case uri, internalID, registryID, footnote, footnoteBacklink }
    let kind: Kind
    let value: String

    static func local(_ raw: String) throws -> Self {
        let id = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard !id.isEmpty, !id.contains(where: { "/#".contains($0) }) else {
            throw NativePDFError.unsupported("Only local explicit block IDs are supported in cross-references: \(raw)")
        }
        return .init(kind: .internalID, value: id)
    }

    static func link(_ raw: String) throws -> Self {
        if raw.hasPrefix("#") { return try local(raw) }
        guard !raw.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
              let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto"].contains(scheme),
              scheme == "mailto" ? !url.path.isEmpty : !(url.host ?? "").isEmpty else {
            throw NativePDFError.unsupported("Links need an absolute HTTP(S)/mailto URI or #local-id: \(raw)")
        }
        return .init(kind: .uri, value: url.absoluteString)
    }
}

struct BlockReference {
    let id: String
    var label: String
    var explicitLabel: Bool = false
}

extension AdocBlock {
    var nativeReference: BlockReference? {
        func reference(_ id: String?, _ meta: AdocBlockMeta, title: AdocText?, reftext: AdocText?) -> BlockReference? {
            guard let id = id ?? meta.id else { return nil }
            let label = (reftext ?? meta.reftext ?? title)?.inlines.nativeLabelText ?? id
            return .init(id: id, label: label.isEmpty ? id : label, explicitLabel: reftext != nil || meta.reftext != nil)
        }
        switch self {
        case .section(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .paragraph(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .listing(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .literalBlock(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .list(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .math(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .table(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .blockMacro(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        case .open(let x): return reference(x.id, x.meta, title: x.title, reftext: x.reftext)
        default: return nil
        }
    }
}

struct PositionedDestination: Codable {
    let id: String
    let label: String
    let blockID: Int
    var page: Int
    let column: Int
    var x: Double
    let top: Double
}

struct PositionedBookmark: Codable {
    let title: String
    let level: Int
    let parent: Int?
    var page: Int
    let column: Int
    var x: Double
    let top: Double
}

struct PositionedLink: Codable {
    let target: LinkTarget
    var page: Int
    let column: Int
    var x: Double
    let top: Double
    var width: Double
    var height: Double
    var text: String
}

enum NavigationResolver {
    static func labels(_ blocks: [FlowBlock]) throws -> [String: String] {
        var result: [String: String] = [:]
        for reference in blocks.flatMap(\.references) {
            guard !reference.id.isEmpty, result[reference.id] == nil else {
                throw NativePDFError.unsupported("Duplicate or empty block ID: \(reference.id)")
            }
            result[reference.id] = reference.label
        }
        return result
    }

    static func resolve(_ runs: [StyledRun], labels: [String: String]) throws -> [StyledRun] {
        try runs.map { run in
            guard let target = run.link, target.kind == .internalID else { return run }
            guard let label = labels[target.value] else { throw NativePDFError.unsupported("Unresolved local reference: \(target.value)") }
            var run = run
            if run.text.isEmpty { run.text = label }
            return run
        }
    }

    struct Start { let page: Int; let column: Int; let x: Double; let top: Double }
    static func start(_ id: Int, layout: PageLayout, fonts: FontCatalog) -> Start? {
        var values = layout.lines.filter { $0.blockID == id }.map { line in
            let ascent = (line.runs + (line.marker?.runs ?? [])).map { run in
                let size = run.fontSize(line.size)
                return (run.equation.map { fonts.equation($0, size: size).ascent } ?? fonts[run.style].pdf.ascent(forSize: size)) + line.baseline - run.baseline(line.baseline, size: line.size)
            }.max() ?? line.size
            return Start(page: line.page, column: line.column, x: line.marker?.x ?? line.x,
                top: max(0, line.baseline - ascent))
        }
        values += layout.images.filter { $0.blockID == id }.map { .init(page: $0.page, column: $0.column, x: $0.x, top: $0.top) }
        values += layout.tableRows.filter { $0.blockID == id }.map { .init(page: $0.page, column: $0.column, x: $0.x, top: $0.top) }
        return values.min { ($0.page, $0.column, $0.top) < ($1.page, $1.column, $1.top) }
    }

    static func position(_ blocks: [FlowBlock], layout: inout PageLayout, fonts: FontCatalog) throws {
        layout.destinations = []; layout.bookmarks = []; layout.links = []
        layout.noteDestinations.removeAll { $0.id.hasPrefix("back-") }
        var bookmarkStack: [Int] = []
        for block in blocks where !block.references.isEmpty || block.bookmarkLevel != nil {
            guard let first = start(block.id, layout: layout, fonts: fonts) else {
                throw NativePDFError.unsupported("An anchored block or section has no rendered destination.")
            }
            for reference in block.references {
                layout.destinations.append(.init(id: reference.id, label: reference.label, blockID: block.id,
                    page: first.page, column: first.column, x: first.x, top: first.top))
            }
            if let level = block.bookmarkLevel {
                while let last = bookmarkStack.last, layout.bookmarks[last].level >= level { bookmarkStack.removeLast() }
                let title = block.runs.filter { $0.footnote == nil }.map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !title.isEmpty else { throw NativePDFError.unsupported("Section bookmarks need a nonempty title.") }
                layout.bookmarks.append(.init(title: title, level: level, parent: bookmarkStack.last,
                    page: first.page, column: first.column, x: first.x, top: first.top))
                bookmarkStack.append(layout.bookmarks.count - 1)
            }
        }
        for line in layout.lines {
            var regions: [(runs:[StyledRun],x:Double,spacing:Double)] = [(line.runs,line.x,line.wordSpacing)]
            if let marker = line.marker, let runs = marker.runs { regions.append((runs,marker.x,0)) }
            for region in regions {
                var x = region.x
                var previous: Int?
                for run in region.runs {
                    let font = fonts[run.style].pdf
                    let size = run.fontSize(line.size)
                    let baseline = run.baseline(line.baseline, size: line.size)
                    let width = fonts.width(run, size: line.size) + run.extraWidth(region.spacing)
                    defer { x += width }
                    guard let target = run.link, width > 0 else { previous = nil; continue }
                    let equation = run.equation.map { fonts.equation($0, size: size) }
                    let top = max(0, baseline - (equation?.ascent ?? font.ascent(forSize: size)))
                    let bottom = min(layout.height, baseline + (equation?.descent ?? font.descent(forSize: size)))
                    if let reference = run.footnote, !layout.noteDestinations.contains(where: { $0.id == "back-" + reference.occurrenceID }) {
                        layout.noteDestinations.append(.init(id: "back-" + reference.occurrenceID, label: run.text, blockID: line.blockID,
                            page: line.page, column: line.column, x: x, top: top))
                    }
                    let overhang = fonts.linkOverhang(run,size:line.size)
                    let linkX = x-overhang.left, linkWidth = width+overhang.left+overhang.right
                    if let index = previous, layout.links[index].target == target,
                       abs(layout.links[index].top - top) < 0.00001,
                       abs(layout.links[index].height - (bottom - top)) < 0.00001 {
                        if overhang.left == 0 && overhang.right == 0 && layout.links[index].x+layout.links[index].width <= x+0.00001 {
                            layout.links[index].width += width
                        } else {
                            let right = max(layout.links[index].x+layout.links[index].width,linkX+linkWidth)
                            layout.links[index].x = min(layout.links[index].x,linkX)
                            layout.links[index].width = right-layout.links[index].x
                        }
                        layout.links[index].text += run.text
                    } else {
                        layout.links.append(.init(target: target, page: line.page, column: line.column,
                            x: linkX, top: top, width: linkWidth, height: bottom - top, text: run.text))
                        previous = layout.links.count - 1
                    }
                }
            }
        }
    }
}
