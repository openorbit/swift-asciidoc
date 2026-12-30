// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct TableRequest {
    let rows: [AdocTableRow]
    let headerRowCount: Int
    let weights: [Double]
    let alignments: [AdocTableColumnAlignment]

    var cellRuns: [[[StyledRun]]]? = nil

    init(_ table: AdocTable, footnotes: FootnoteCollector? = nil) throws {
        guard let first = table.rows.first, !first.cells.isEmpty,
              table.rows.allSatisfy({ $0.cells.count == first.cells.count }),
              (0...table.rows.count).contains(table.headerRowCount),
              table.rows.enumerated().allSatisfy({ $0.element.isHeader == ($0.offset < table.headerRowCount) }) else {
            throw NativePDFError.unsupported("Tables need a rectangular grid and leading header rows.")
        }
        let allowed: Set<String> = ["cols", "options", "format", "separator", "collect", "order", "captionpos", "captionalign"]
        let options = table.meta.options + (table.meta.attributes["options"] ?? "").split(separator: ",").map(String.init)
        guard Set(table.meta.attributes.keys).isSubset(of: allowed),
              options.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).lowercased() == "header" }) else {
            throw NativePDFError.unsupported("Tables support cols, header, caption, and collection options.")
        }
        let specs = try Self.columns(table.meta.attributes["cols"], count: first.cells.count)
        weights = specs.map(\.weight)
        alignments = table.meta.attributes["cols"] != nil ? specs.map(\.alignment) :
            table.columnAlignments ?? Array(repeating: .left, count: first.cells.count)
        guard alignments.count == first.cells.count else {
            throw NativePDFError.unsupported("Table alignment count must match the column count.")
        }
        for cell in table.rows.flatMap(\.cells) {
            guard cell.columnSpan == 1, cell.rowSpan == 1 else {
                throw NativePDFError.unsupported("Spanning table cells are outside this renderer.")
            }
            switch cell.style {
            case .data, .header, .strong, .emphasis, .monospace: break
            default: throw NativePDFError.unsupported("Only data, header, strong, emphasis, and monospace table cells are supported; nested blocks and literal cells are outside this renderer.")
            }
            guard cell.text.unicodeScalars.allSatisfy({ $0.value >= 32 || $0 == "\n" || $0 == "\r" || $0 == "\t" }) else {
                throw NativePDFError.unsupported("Control characters are not supported in table cells.")
            }
        }
        rows = table.rows
        headerRowCount = table.headerRowCount
        if let footnotes {
            cellRuns = try rows.enumerated().map { rowIndex, row in
                try row.cells.map { cell in
                    let runs = try Self.runs(cell, header: rowIndex < table.headerRowCount, footnotes: footnotes)
                    guard rowIndex >= table.headerRowCount || !runs.contains(where: { $0.footnote != nil }) else {
                        throw NativePDFError.unsupported("Footnotes in repeated table headers are unsupported.")
                    }
                    return runs
                }
            }
        }
    }

    private static func runs(_ cell: AdocTableCell, header: Bool, footnotes: FootnoteCollector? = nil) throws -> [StyledRun] {
        let fontStyle: FontStyle = switch cell.style {
        case .header, .strong: .bold
        case .emphasis: .italic
        case .monospace: .code
        default: header ? .bold : .regular
        }
        let text = cell.text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return try cell.style == .monospace ? [StyledRun(text: text, style: .code)] :
            SemanticFlow.runs(cell.inlines ?? AdocText(plain: text).inlines, style: fontStyle, footnotes: footnotes)
    }

    // A deliberately bounded subset of AsciiDoc cols: positive integer weights,
    // optional < ^ > alignment, and repetition such as 3* or 2*^1.
    private static func columns(_ raw: String?, count: Int) throws -> [(weight: Double, alignment: AdocTableColumnAlignment)] {
        guard let raw else { return Array(repeating: (1, .left), count: count) }
        var result: [(Double, AdocTableColumnAlignment)] = []
        func invalid() -> NativePDFError { .unsupported("Table cols must match the grid and use positive integer weights, < ^ > alignment, or repetition (for example 1,3,>1 or 3*).") }
        for part in raw.split(separator: ",", omittingEmptySubsequences: false) {
            var token = part.trimmingCharacters(in: .whitespaces)
            guard !token.isEmpty else { throw invalid() }
            var repetitions = 1
            if let star = token.firstIndex(of: "*") {
                guard let value = Int(token[..<star]), value > 0, value <= count else { throw invalid() }
                repetitions = value
                token = String(token[token.index(after: star)...])
            }
            var alignment = AdocTableColumnAlignment.left
            if let first = token.first, "<^>".contains(first) {
                alignment = first == "<" ? .left : first == "^" ? .center : .right
                token.removeFirst()
            }
            guard token.isEmpty || token.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let weight = token.isEmpty ? 1 : Double(token), weight.isFinite, weight > 0,
                  result.count + repetitions <= count else { throw invalid() }
            result += Array(repeating: (weight, alignment), count: repetitions)
        }
        guard result.count == count else { throw invalid() }
        return result
    }

    func measure(fonts: FontCatalog, width: Double, capacity: Double, style: NativePDFStyle = .init(), references: [String: String] = [:]) throws -> MeasuredTable {
        let total = weights.reduce(0, +)
        guard total.isFinite else { throw NativePDFError.unsupported("Table column weights overflow.") }
        let widths = weights.map { ($0 / total) * width }
        guard widths.allSatisfy({ $0 - 2 * style.tablePadding >= 24 }) else {
            throw NativePDFError.unsupported("Table columns leave no usable text width after cell padding.")
        }
        let breaker = LineBreaker(fonts: fonts)
        let measured = try rows.enumerated().map { rowIndex, row -> MeasuredTableRow in
            let cells = try row.cells.enumerated().map { column, cell -> MeasuredTableCell in
                let runs = try cellRuns?[rowIndex][column] ?? Self.runs(cell, header: rowIndex < headerRowCount)
                let resolved = try NavigationResolver.resolve(runs, labels: references)
                var lines = try breaker.wrap(resolved, size: style[.tableCell].size, width: widths[column] - 2 * style.tablePadding)
                if lines.isEmpty { lines = [[]] }
                return .init(text: resolved.map(\.text).joined(), lines: lines,
                    metrics: lines.map { TextRowMetrics($0, size: style[.tableCell].size, leading: style[.tableCell].leading, fonts: fonts) },
                    alignment: cell.horizontalAlignment ?? alignments[column], verticalAlignment: cell.verticalAlignment ?? .top)
            }
            let height = 2 * style.tablePadding + (cells.map { $0.metrics.reduce(0) { $0 + $1.height } }.max() ?? style[.tableCell].leading)
            return .init(cells: cells, height: height)
        }
        let headers = measured.prefix(headerRowCount).reduce(0) { $0 + $1.height }
        let body = measured.dropFirst(headerRowCount)
        guard headers <= capacity + 0.00001,
              body.allSatisfy({ headers + $0.height <= capacity + 0.00001 }) else {
            throw NativePDFError.unsupported("A table row and its repeated headers are taller than a column; row splitting is outside this renderer.")
        }
        return .init(rows: measured, widths: widths, weights: weights, headerRowCount: headerRowCount,
            minimumHeight: headers + (body.first?.height ?? 0))
    }
}

struct MeasuredTableCell {
    let text: String
    let lines: [[StyledRun]]
    let metrics: [TextRowMetrics]
    let alignment: AdocTableColumnAlignment
    let verticalAlignment: AdocTableVerticalAlignment
}

struct MeasuredTableRow {
    let cells: [MeasuredTableCell]
    let height: Double
}

struct MeasuredTable {
    let rows: [MeasuredTableRow]
    let widths: [Double]
    let weights: [Double]
    let headerRowCount: Int
    let minimumHeight: Double
    func source(blockID: Int) -> TableSource {
        .init(blockID: blockID, weights: weights, headerRowCount: headerRowCount, rows: rows.map { $0.cells.map(\.text) })
    }
}

struct TableSource: Codable {
    let blockID: Int
    let weights: [Double]
    let headerRowCount: Int
    let rows: [[String]]
}

struct PositionedTableCell: Codable {
    var x: Double
    let width: Double
    let alignment: String
    let verticalAlignment: String
    let lineIndices: [Int]
}

struct PositionedTableRow: Codable {
    let blockID: Int
    let sourceRow: Int
    var page: Int
    let column: Int
    var x: Double
    let top: Double
    let width: Double
    let height: Double
    let isHeader: Bool
    let repeatedHeader: Bool
    var cells: [PositionedTableCell]
}
