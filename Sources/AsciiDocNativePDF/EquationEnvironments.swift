// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

struct MathGrid: Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case matrix, pmatrix, bmatrix, Bmatrix, vmatrix, Vmatrix, smallmatrix
        case aligned, alignedat, split, gathered, cases, array
        case align, alignStar = "align*", alignat, alignatStar = "alignat*"
        case gather, gatherStar = "gather*"
        var aligned: Bool { [.aligned, .alignedat, .split, .align, .alignStar, .alignat, .alignatStar].contains(self) }
        var countedPairs: Bool { [.alignedat, .alignat, .alignatStar].contains(self) }
        var gathered: Bool { [.gathered, .gather, .gatherStar].contains(self) }
        var displayOnly: Bool { [.align, .alignStar, .alignat, .alignatStar, .gather, .gatherStar, .split].contains(self) }
        var positioned: Bool { [.aligned, .alignedat, .gathered, .array].contains(self) }
        var delimiters: (String, String) {
            switch self {
            case .pmatrix: ("(", ")")
            case .bmatrix: ("[", "]")
            case .Bmatrix: ("{", "}")
            case .vmatrix: ("|", "|")
            case .Vmatrix: ("‖", "‖")
            case .cases: ("{", "")
            default: ("", "")
            }
        }
    }
    enum Baseline: String, Codable, Sendable { case center = "c", top = "t", bottom = "b" }
    enum Alignment: String, Codable, Sendable { case left = "l", center = "c", right = "r" }
    struct ExtraSpace: Equatable, Codable, Sendable {
        let value: Double
        let unit: String
        static let zero = Self(value: 0, unit: "pt")
        func points(size: Double) -> Double {
            switch unit {
            case "em": value * size
            case "ex": value * size * 0.5
            case "mm": value * 72 / 25.4
            case "cm": value * 72 / 2.54
            case "in": value * 72
            default: value
            }
        }
    }
    let kind: Kind
    let baseline: Baseline
    let alignments: [Alignment]
    let rows: [[MathExpression]]
    /// Explicit nonnegative space after each row, independently of its ink gap.
    let extraAfter: [ExtraSpace]
}

extension EquationParser {
    func control(_ name: String) -> Bool {
        let prefix = "\\" + name
        guard starts(prefix) else { return false }
        let next = index + prefix.count
        return next == input.count || !input[next].isASCII || !input[next].isLetter
    }

    mutating func environmentName() throws -> String {
        guard take("{") else { throw error("an environment name requires braces.") }
        let start = index
        while let char = current, char.isASCII, char.isLetter || char == "*" { index += 1 }
        let name = String(input[start..<index])
        guard !name.isEmpty, take("}") else { throw error("invalid environment name.") }
        return name
    }

    mutating func environment() throws -> MathExpression {
        let name = try environmentName()
        guard let kind = MathGrid.Kind(rawValue: name) else { throw error("unsupported environment \(name).") }
        guard !kind.displayOnly || display else { throw error("\(name) requires display math; use aligned/gathered within inline math.") }
        var baseline = MathGrid.Baseline.center
        if kind.positioned, take("[") {
            spaces()
            guard let char = current, let value = MathGrid.Baseline(rawValue: String(char)) else {
                throw error("environment position must be t, c, or b.")
            }
            index += 1
            guard take("]") else { throw error("invalid environment position.") }
            baseline = value
        }
        var columns: [MathGrid.Alignment] = []
        if kind.countedPairs {
            guard take("{") else { throw error("\(name) requires a column-pair count.") }
            let start = index
            while current?.isASCII == true && current?.isNumber == true { index += 1 }
            guard let pairs = Int(String(input[start..<index])), (1...16).contains(pairs), take("}") else {
                throw error("\(name) needs 1...16 column pairs.")
            }
            columns = (0..<pairs*2).map { $0.isMultiple(of: 2) ? .right : .left }
        } else if kind == .array {
            guard take("{") else { throw error("array requires l/c/r column specifications.") }
            while true {
                spaces()
                guard let char = current, char != "}" else { break }
                guard let alignment = MathGrid.Alignment(rawValue: String(char)), columns.count < 32 else {
                    throw error("array supports 1...32 plain l/c/r columns; rules and modifiers are unsupported.")
                }
                columns.append(alignment); index += 1
            }
            guard !columns.isEmpty, take("}") else { throw error("array requires 1...32 l/c/r columns.") }
        }
        var rows: [[MathExpression]] = [], cells: [MathExpression] = []
        var extra: [MathGrid.ExtraSpace] = []
        var totalCells = 0
        func empty(_ cell: MathExpression) -> Bool { if case .row(let values) = cell { return values.isEmpty }; return false }
        while true {
            spaces()
            // A final row separator does not invent an additional empty row.
            if control("end"), cells.isEmpty, !rows.isEmpty { break }
            guard current != nil else { throw error("missing \\end{\(name)}.") }
            let cell = try row(inGrid: true)
            cells.append(cell); totalCells += 1
            guard cells.count <= 32, totalCells <= 512 else { throw error("math environments are limited to 32 columns and 512 cells.") }
            spaces()
            if take("&") { continue }
            rows.append(cells); cells = []
            guard rows.count <= 64 else { throw error("math environments are limited to 64 rows.") }
            if starts("\\\\") {
                index += 2
                extra.append(try rowExtraSpace())
                continue
            }
            extra.append(.zero)
            guard control("end") else { throw error("expected &, \\\\, or \\end{\(name)}.") }
            break
        }
        guard control("end") else { throw error("missing \\end{\(name)}.") }
        index += 4
        let end = try environmentName()
        guard end == name else { throw error("expected \\end{\(name)}, found \\end{\(end)}.") }
        guard !rows.isEmpty, rows.flatMap({ $0 }).contains(where: { !empty($0) }) else { throw error("an environment needs at least one nonempty cell.") }
        let count = rows.map(\.count).max()!
        if columns.isEmpty {
            if kind.aligned {
                let count = kind == .split ? 2 : (count + 1) / 2 * 2
                columns = (0..<count).map { $0.isMultiple(of: 2) ? .right : .left }
            } else if kind.gathered { columns = [.center] }
            else if kind == .cases { columns = [.left, .left] }
            else { columns = Array(repeating: .center, count: count) }
        }
        guard count <= columns.count else { throw error("too many alignment cells for \(name).") }
        let padded = rows.map { $0 + Array(repeating: MathExpression.row([]), count: columns.count-$0.count) }
        return .grid(.init(kind: kind, baseline: baseline, alignments: columns, rows: padded, extraAfter: extra))
    }

    mutating func rowExtraSpace() throws -> MathGrid.ExtraSpace {
        // Unlike general whitespace, a newline after \\ ends the optional
        // argument lookahead. A following [matrix cell] remains ordinary math.
        while current == " " || current == "\t" { index += 1 }
        guard current == "[" else { return .zero }
        index += 1
        let start = index
        while let char = current, char != "]", !char.isNewline { index += 1 }
        guard current == "]" else { throw error("unterminated row spacing.") }
        let text = String(input[start..<index]).trimmingCharacters(in: .whitespaces)
        index += 1
        guard let split = text.firstIndex(where: \.isLetter),
              let value = Double(text[..<split]), value.isFinite, value >= 0 else {
            throw error("row spacing must be a nonnegative literal length.")
        }
        let unit = String(text[split...])
        guard ["pt", "em", "ex", "mm", "cm", "in"].contains(unit) else { throw error("unsupported row spacing unit.") }
        let result = MathGrid.ExtraSpace(value: value, unit: unit)
        guard result.points(size: 12) <= 144 else { throw error("row spacing exceeds 144 points at 12 pt.") }
        return result
    }
}

struct MathGridCell: Codable {
    let row: Int
    let column: Int
    let x: Double
    let y: Double
    let width: Double
    let ascent: Double
    let descent: Double
}

struct MathGridGeometry: Codable {
    let environment: String
    var x: Double = 0
    var y: Double = 0
    let width: Double
    let ascent: Double
    let descent: Double
    let columnOrigins: [Double]
    let columnWidths: [Double]
    let alignments: [MathGrid.Alignment]
    let rowBaselines: [Double]
    let rowAscents: [Double]
    let rowDescents: [Double]
    let rowGaps: [Double]
    let cells: [MathGridCell]
}

extension EquationTypesetter {
    func layoutGrid(_ grid: MathGrid, size: Double) -> MathBox {
        let cellSize = grid.kind == .smallmatrix ? max(2, size*0.72) : size
        let display = grid.kind.aligned || grid.kind.gathered
        let cells = grid.rows.map { $0.map { box($0, size: cellSize, display: display) } }
        let count = grid.alignments.count
        let widths = (0..<count).map { column in cells.map { $0[column].width }.max() ?? 0 }
        let ascents = cells.map { max(cellSize*0.7, $0.map(\.ascent).max() ?? 0) }
        let descents = cells.map { max(cellSize*0.2, $0.map(\.descent).max() ?? 0) }
        let baseGap = cellSize * (grid.kind.aligned || grid.kind.gathered ? 0.5 : 0.35)
        let gaps = grid.rows.indices.map { index in
            (index == cells.count-1 ? 0 : baseGap) + grid.extraAfter[index].points(size: cellSize)
        }
        var origins: [Double] = [], width = 0.0
        for column in 0..<count {
            if column > 0 {
                if grid.kind.aligned {
                    width += column.isMultiple(of: 2) ? (grid.kind.countedPairs ? 0 : cellSize*2) : cellSize*0.25
                } else { width += cellSize * (grid.kind == .smallmatrix ? 0.5 : 1) }
            }
            origins.append(width); width += widths[column]
        }
        let total = cells.indices.reduce(0.0) { $0 + ascents[$1]+descents[$1]+gaps[$1] }
        let baseline: Double
        switch grid.baseline {
        case .center: baseline = total/2 + size*0.25
        case .top: baseline = ascents[0]
        case .bottom: baseline = total-descents.last!-gaps.last!
        }
        var result = MathBox(width: width, ascent: baseline, descent: max(0,total-baseline))
        var records: [MathGridCell] = [], baselines: [Double] = [], top = 0.0
        for row in cells.indices {
            let y = baseline-top-ascents[row]
            baselines.append(y)
            for column in cells[row].indices {
                let cell = cells[row][column]
                let spare = widths[column]-cell.width
                let shift: Double = switch grid.alignments[column] {
                case .left: 0
                case .center: spare/2
                case .right: spare
                }
                let x = origins[column]+shift
                result.add(cell,x:x,y:y)
                records.append(.init(row: row, column: column, x: x, y: y, width: cell.width, ascent: cell.ascent, descent: cell.descent))
            }
            top += ascents[row]+descents[row]+gaps[row]
        }
        result.grids.append(.init(environment: grid.kind.rawValue, width: width, ascent: baseline, descent: max(0,total-baseline),
            columnOrigins: origins, columnWidths: widths, alignments: grid.alignments, rowBaselines: baselines,
            rowAscents: ascents, rowDescents: descents, rowGaps: gaps, cells: records))
        let delimiters = grid.kind.delimiters
        if !delimiters.0.isEmpty { return fencedGrid(result, left: delimiters.0, right: delimiters.1, size: size) }
        return result
    }

    /// Keep tall delimiters narrow. Vertical scaling uses the same measured ink
    /// bounds and scoped PDF transform; it does not widen a bracket with height.
    func fencedGrid(_ child: MathBox, left: String, right: String, size: Double) -> MathBox {
        let gap = size*0.12
        let height = max(size,child.ascent+child.descent+gap)
        func fence(_ text: String) -> MathBox {
            guard !text.isEmpty else { return MathBox() }
            var value = glyph(text,size:size*1.1)
            let scale = max(1,height/max(1,value.ascent+value.descent))
            for i in value.glyphs.indices { value.glyphs[i].scaleY = scale }
            value.ascent *= scale; value.descent *= scale
            return value
        }
        let a = fence(left), b = fence(right), center = (child.ascent-child.descent)/2
        var result = MathBox()
        if !left.isEmpty { result.add(a,x:0,y:center-(a.ascent-a.descent)/2) }
        result.add(child,x:result.width + (left.isEmpty ? 0 : gap))
        if !right.isEmpty { result.add(b,x:result.width+gap,y:center-(b.ascent-b.descent)/2) }
        return result
    }
}

extension EquationParser {
    /// A nested row list is a matrix when it contains a column separator or a
    /// second row. Ordinary nested parentheses keep their existing meaning.
    func startsAsciiMatrix() -> Bool {
        var cursor = index+1
        while cursor < input.count, input[cursor].isWhitespace { cursor += 1 }
        guard cursor < input.count, input[cursor] == "(" || input[cursor] == "[" else { return false }
        let bracketMatrix = current == "[" && input[cursor] == "["
        var stack: [Character] = [], column = false
        while cursor < input.count {
            let char = input[cursor]
            if char == "(" || char == "[" || char == "{" { stack.append(char == "(" ? ")" : char == "[" ? "]" : "}") }
            else if char == ")" || char == "]" || char == "}" {
                guard stack.last == char else { return false }
                stack.removeLast()
                if stack.isEmpty {
                    cursor += 1
                    while cursor < input.count, input[cursor].isWhitespace { cursor += 1 }
                    return bracketMatrix || column || (cursor < input.count && input[cursor] == ",")
                }
            } else if char == ",", stack.count == 1 { column = true }
            cursor += 1
        }
        return false
    }

    mutating func asciiMatrix() throws -> MathExpression {
        let outer = current!
        index += 1; spaces()
        let rowOpen = current!, rowClose: Character = rowOpen == "(" ? ")" : "]"
        let outerClose: Character = outer == "(" ? ")" : "]"
        var rows: [[MathExpression]] = [], total = 0
        repeat {
            guard take(rowOpen) else { throw error("AsciiMath matrices need matching bracketed rows.") }
            var cells: [MathExpression] = []
            repeat {
                cells.append(try row(until: ",", additionalTerminator: rowClose, allowEmpty: true)); total += 1
                guard cells.count <= 32, total <= 512 else { throw error("math environments are limited to 32 columns and 512 cells.") }
            } while take(",")
            guard take(rowClose) else { throw error("missing matrix row delimiter.") }
            rows.append(cells)
            guard rows.count <= 64 else { throw error("math environments are limited to 64 rows.") }
        } while take(",")
        guard take(outerClose) else { throw error("missing matrix closing delimiter.") }
        guard rows.flatMap({ $0 }).contains(where: { if case .row(let values) = $0 { return !values.isEmpty }; return true }) else {
            throw error("a matrix needs at least one nonempty cell.")
        }
        let columns = rows.map(\.count).max()!
        let padded = rows.map { $0 + Array(repeating: MathExpression.row([]),count: columns-$0.count) }
        return .grid(.init(kind: outer == "(" ? .pmatrix : .bmatrix, baseline: .center,
            alignments: Array(repeating:.center,count:columns), rows:padded, extraAfter:Array(repeating:.zero,count:rows.count)))
    }
}
