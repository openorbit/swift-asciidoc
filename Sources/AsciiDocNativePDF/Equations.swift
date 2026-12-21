// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Parsed once during semantic lowering; measurement and painting share this tree.
struct Equation: Equatable, Codable, Sendable {
    enum Syntax: String, Codable, Sendable { case latex, asciimath }
    let source: String
    let syntax: Syntax
    let display: Bool
    let expression: MathExpression

    init(kind: AdocMathKind, source: String, display: Bool) throws {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              source.utf8.count <= 16_384 else {
            throw NativePDFError.unsupported("Equations need nonempty source of at most 16384 UTF-8 bytes.")
        }
        self.source = source; self.syntax = kind == .latex ? .latex : .asciimath; self.display = display
        var parser = EquationParser(source, syntax: syntax, display: display)
        expression = try parser.parse()
    }
}

indirect enum MathExpression: Equatable, Codable, Sendable {
    case row([MathExpression])
    case token(String, italic: Bool, spacing: Double)
    case space(Double)
    case fraction(MathExpression, MathExpression)
    case root(MathExpression)
    case scripts(MathExpression, sub: MathExpression?, sup: MathExpression?)
    case fenced(String, MathExpression, String)
    case largeOperator(String, limits: Bool)
    case grid(MathGrid)
}

/// A strict, deliberately bounded grammar. Unknown commands never become prose.
struct EquationParser {
    let input: [Character]
    let syntax: Equation.Syntax
    let display: Bool
    var index = 0
    var depth = 0
    init(_ input: String, syntax: Equation.Syntax, display: Bool) { self.input = Array(input); self.syntax = syntax; self.display = display }
    func error(_ detail: String) -> NativePDFError { .unsupported("Equation at character \(index + 1): \(detail)") }
    var current: Character? { index < input.count ? input[index] : nil }
    mutating func spaces() { while current?.isWhitespace == true { index += 1 } }
    mutating func take(_ char: Character) -> Bool {
        spaces(); guard current == char else { return false }; index += 1; return true
    }
    func starts(_ text: String) -> Bool { input[index...].starts(with: Array(text)) }

    mutating func parse() throws -> MathExpression {
        let value = try row()
        // Infix AsciiMath fractions build a left-associated tree without parser
        // recursion. Bound the resulting tree as well as recursive descent.
        var pending: [(MathExpression, Int)] = [(value,1)]
        var count = 0
        while let (node, level) = pending.popLast() {
            count += 1
            guard level <= 48, count <= 4096 else { throw error("expression exceeds the 48-level / 4096-node limit.") }
            let children: [MathExpression]
            switch node {
            case .row(let values): children = values
            case .grid(let grid): children = grid.rows.flatMap { $0 }
            case .fraction(let a,let b): children = [a,b]
            case .root(let child), .fenced(_,let child,_): children = [child]
            case .scripts(let base,let sub,let sup): children = [base] + [sub,sup].compactMap { $0 }
            default: children = []
            }
            pending += children.map { ($0,level+1) }
        }
        guard index == input.count else { throw error("unexpected closing delimiter.") }
        return value
    }
    mutating func row(until terminator: Character? = nil, right: Bool = false, inGrid: Bool = false, additionalTerminator: Character? = nil, allowEmpty: Bool = false) throws -> MathExpression {
        var values: [MathExpression] = []
        var fractionDepth = 0
        while true {
            spaces()
            if current == nil { break }
            if current == terminator || current == additionalTerminator || (right && starts("\\right")) { break }
            if inGrid, current == "&" || starts("\\\\") || control("end") { break }
            if let current, "}])".contains(current) { throw error("unmatched closing delimiter.") }
            if syntax == .asciimath, current == "/" {
                index += 1; fractionDepth += 1
                guard fractionDepth <= 48 else { throw error("fraction nesting exceeds 48 levels.") }
                guard let numerator = values.popLast() else { throw error("a fraction needs a numerator.") }
                values.append(.fraction(numerator, try scriptable()))
            } else { values.append(try scriptable()); fractionDepth = 0 }
        }
        guard !values.isEmpty else {
            if inGrid || allowEmpty { return .row([]) }
            throw error("empty expressions are unsupported.")
        }
        return values.count == 1 ? values[0] : .row(values)
    }
    mutating func group(_ open: Character, _ close: Character) throws -> MathExpression {
        guard take(open) else { throw error("expected \(open).") }
        let value = try row(until: close)
        guard take(close) else { throw error("missing \(close).") }
        return value
    }
    mutating func argument() throws -> MathExpression {
        spaces()
        if current == "{" { return try group("{", "}") }
        if syntax == .asciimath, current == "(" { return try group("(", ")") }
        return try atom()
    }
    mutating func scriptable() throws -> MathExpression {
        let base = try atom()
        var sub: MathExpression?, sup: MathExpression?
        while true {
            spaces()
            guard let marker = current, marker == "_" || marker == "^" else { break }
            index += 1
            guard marker == "_" ? sub == nil : sup == nil else { throw error("duplicate script.") }
            let value = try argument()
            if marker == "_" { sub = value } else { sup = value }
        }
        return sub == nil && sup == nil ? base : .scripts(base, sub: sub, sup: sup)
    }
    mutating func atom() throws -> MathExpression {
        depth += 1
        defer { depth -= 1 }
        guard depth <= 48 else { throw error("nesting exceeds 48 levels.") }
        spaces()
        guard let char = current else { throw error("missing argument.") }
        if char == "{" { return try group("{", "}") }
        if syntax == .asciimath, (char == "(" || char == "["), startsAsciiMatrix() { return try asciiMatrix() }
        if char == "(" || char == "[" {
            let end: Character = char == "(" ? ")" : "]"
            return .fenced(String(char), try group(char, end), String(end))
        }
        guard !"}])_^&$#%".contains(char), !char.isNewline else { throw error("unexpected token \(char).") }
        if char == "\\" {
            guard syntax == .latex else { throw error("backslash commands require LaTeX syntax.") }
            index += 1
            guard let next = current else { throw error("incomplete command.") }
            if !next.isLetter {
                index += 1
                switch next {
                case ",": return .space(1.0 / 6)
                case ":": return .space(2.0 / 9)
                case ";": return .space(5.0 / 18)
                case " ": return .space(1.0 / 3)
                case "{", "}", "|", "&": return .token(String(next), italic: false, spacing: 0)
                default: throw error("unsupported escape \\\(next).")
                }
            }
            let name = word()
            return try command(name)
        }
        if syntax == .asciimath, char.isASCII, char.isLetter {
            let name = word()
            if name == "sqrt" { return .root(try argument()) }
            if name == "frac" {
                guard take("(") else { throw error("frac requires (numerator,denominator).") }
                let a = try row(until: ",")
                guard take(",") else { throw error("frac requires a comma.") }
                let b = try row(until: ")")
                guard take(")") else { throw error("frac requires a closing parenthesis.") }
                return .fraction(a, b)
            }
            if let value = Self.symbols[name] { return token(value) }
            if let value = Self.operators[name] { return .largeOperator(value, limits: name != "int") }
            if Self.functions.contains(name) { return .token(name, italic: false, spacing: 0.12) }
            let letters = name.map { MathExpression.token(String($0), italic: true, spacing: 0) }
            return letters.count == 1 ? letters[0] : .row(letters)
        }
        index += 1
        guard char.isLetter || char.isNumber || "+−-=*/.,;:|<>!()[]±×÷⋅≤≥≠≈∞∈∉∂∇∑∏∫→…⋯⋮⋱".contains(char) else {
            throw error("unsupported token \(char).")
        }
        return token(String(char))
    }
    mutating func word() -> String {
        let start = index
        while current?.isASCII == true && current?.isLetter == true { index += 1 }
        return String(input[start..<index])
    }
    func token(_ text: String) -> MathExpression {
        let text = text == "-" ? "−" : text
        return .token(text, italic: text.allSatisfy(\.isLetter), spacing: text.contains(where: { "=<>≤≥≠≈∈∉→".contains($0) }) ? 0.25 : text.contains(where: { "+−-±×÷⋅".contains($0) }) ? 0.16 : 0)
    }
    mutating func command(_ name: String) throws -> MathExpression {
        switch name {
        case "begin": return try environment()
        case "frac", "dfrac", "tfrac": return .fraction(try argument(), try argument())
        case "sqrt":
            spaces()
            guard current != "[" else { throw error("indexed roots are unsupported.") }
            return .root(try argument())
        case "left":
            let left = try delimiter()
            let inner = try row(right: true)
            guard starts("\\right") else { throw error("\\left requires \\right.") }
            index += 6
            let right = try delimiter()
            guard left == "." || right == "." || ["(": ")", "[": "]", "{": "}", "|": "|"][left] == right else {
                throw error("mismatched left/right delimiters.")
            }
            return .fenced(left == "." ? "" : left, inner, right == "." ? "" : right)
        case "text", "mathrm", "operatorname":
            guard take("{") else { throw error("\\\(name) requires a text group.") }
            let start = index
            while let char = current, char != "}" {
                guard char != "{" && char != "\\" && !char.isNewline else { throw error("text groups support plain single-line text.") }
                index += 1
            }
            guard current == "}", index > start else { throw error("missing or empty text group.") }
            let value = String(input[start..<index]); index += 1
            return .token(value, italic: false, spacing: name == "operatorname" ? 0.12 : 0)
        case "quad": return .space(1)
        case "qquad": return .space(2)
        default:
            if let value = Self.symbols[name] { return token(value) }
            if let value = Self.operators[name] { return .largeOperator(value, limits: name != "int") }
            if Self.functions.contains(name) { return .token(name, italic: false, spacing: 0.12) }
            throw error("unsupported command \\\(name).")
        }
    }
    mutating func delimiter() throws -> String {
        spaces()
        if current == "\\" { index += 1 }
        guard let char = current, "()[]{}|.".contains(char) else { throw error("unsupported delimiter.") }
        index += 1; return String(char)
    }
    static let functions: Set<String> = ["sin", "cos", "tan", "log", "ln", "exp", "min", "max", "det"]
    static let operators = ["sum": "∑", "prod": "∏", "int": "∫", "lim": "lim"]
    static let symbols = ["dots": "…", "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱", "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω", "pm": "±", "times": "×", "div": "÷", "cdot": "⋅", "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠", "approx": "≈", "infty": "∞", "in": "∈", "notin": "∉", "partial": "∂", "nabla": "∇", "to": "→"]
}

struct MathGlyph: Codable { let text: String; var x: Double; var y: Double; let size: Double; var scaleY: Double = 1 }
struct MathRule: Codable { var x1: Double; var y1: Double; var x2: Double; var y2: Double; let thickness: Double }
struct MathBox: Codable {
    var width: Double = 0
    var ascent: Double = 0
    var descent: Double = 0
    var glyphs: [MathGlyph] = []
    var rules: [MathRule] = []
    var grids: [MathGridGeometry] = []
    var spacing: Double = 0
    mutating func add(_ child: MathBox, x: Double, y: Double = 0) {
        glyphs += child.glyphs.map { var g = $0; g.x += x; g.y += y; return g }
        rules += child.rules.map { var r = $0; r.x1 += x; r.x2 += x; r.y1 += y; r.y2 += y; return r }
        grids += child.grids.map { var g = $0; g.x += x; g.y += y; return g }
        width = max(width, x + child.width); ascent = max(ascent, y + child.ascent); descent = max(descent, child.descent - y)
    }
}

/// Conservative ink bounds from TrueType glyf/loca; no platform font APIs.
struct MathFontBounds {
    private let bytes: [UInt8]
    private let units: Double
    private let loca: Int
    private let glyf: Int
    private let longLocations: Bool
    private let glyphCount: Int
    init(data: Data) throws {
        let b = Array(data)
        func u16(_ i: Int) -> Int { i >= 0 && i + 2 <= b.count ? Int(b[i]) * 256 + Int(b[i+1]) : 0 }
        func u32(_ i: Int) -> Int { u16(i) * 65536 + u16(i+2) }
        var tables: [String: Int] = [:]
        guard b.count >= 12, 12 + u16(4) * 16 <= b.count else { throw NativePDFError.invalidFont }
        for i in 0..<u16(4) {
            let offset = 12 + i * 16
            let start = u32(offset + 8), length = u32(offset + 12)
            guard start <= b.count, length <= b.count - start else { throw NativePDFError.invalidFont }
            tables[String(decoding: b[offset..<offset+4], as: UTF8.self)] = start
        }
        guard let head = tables["head"], let loca = tables["loca"], let glyf = tables["glyf"], let maxp = tables["maxp"], u16(head+18) > 0 else { throw NativePDFError.invalidFont }
        bytes = b; units = Double(u16(head+18)); self.loca = loca; self.glyf = glyf
        longLocations = u16(head+50) != 0; glyphCount = u16(maxp+4)
    }
    private func u16(_ i: Int) -> Int { i >= 0 && i + 2 <= bytes.count ? Int(bytes[i]) * 256 + Int(bytes[i+1]) : 0 }
    private func location(_ gid: Int) -> Int { longLocations ? u16(loca + gid*4)*65536 + u16(loca + gid*4+2) : u16(loca + gid*2)*2 }
    func ink(_ gid: Int, size: Double) -> (left: Double, right: Double, top: Double, bottom: Double) {
        guard gid >= 0, gid < glyphCount, location(gid) != location(gid+1) else { return (0,0,0,0) }
        let start = glyf + location(gid)
        func signed(_ i: Int) -> Double { Double(Int(Int16(bitPattern: UInt16(u16(i))))) * size / units }
        return (signed(start+2), signed(start+6), signed(start+8), signed(start+4))
    }
}

struct EquationTypesetter {
    let fonts: FontCatalog
    func glyph(_ value: String, size: Double, italic: Bool = false) -> MathBox {
        let text = italic ? Self.italic(value) : value
        let font = fonts[.math].pdf
        let run = font.encodeGlyphRun(text, size: size)!
        var advance = 0.0, left = 0.0, right = 0.0, top = 0.0, bottom = 0.0
        for glyph in run.glyphs {
            let gid = glyph.operand.reduce(0) { $0 * 256 + Int($1) }
            let ink = fonts.mathBounds.ink(gid, size: size)
            left = min(left, advance + glyph.offset.x + ink.left); right = max(right, advance + glyph.offset.x + ink.right)
            top = max(top, glyph.offset.y + ink.top); bottom = min(bottom, glyph.offset.y + ink.bottom)
            advance += glyph.advance.x
        }
        return .init(width: max(advance, right) - left, ascent: top, descent: -bottom,
            glyphs: [.init(text: text, x: -left, y: 0, size: size)])
    }
    func layout(_ equation: Equation, size: Double) -> MathBox { box(equation.expression, size: size, display: equation.display) }
    func box(_ node: MathExpression, size: Double, display: Bool) -> MathBox {
        var result = build(node, size: size, display: display)
        // Include stroke thickness, including sloping radical segments, in the
        // same box used to reserve space and construct link annotations.
        let left = min(0, result.rules.map { min($0.x1,$0.x2)-$0.thickness/2 }.min() ?? 0)
        let right = max(result.width, result.rules.map { max($0.x1,$0.x2)+$0.thickness/2 }.max() ?? 0)
        result.ascent = max(result.ascent, result.rules.map { max($0.y1,$0.y2)+$0.thickness/2 }.max() ?? 0)
        result.descent = max(result.descent, -(result.rules.map { min($0.y1,$0.y2)-$0.thickness/2 }.min() ?? 0))
        if left < 0 {
            for i in result.glyphs.indices { result.glyphs[i].x -= left }
            for i in result.grids.indices { result.grids[i].x -= left }
            for i in result.rules.indices { result.rules[i].x1 -= left; result.rules[i].x2 -= left }
        }
        result.width = right-left
        return result
    }
    private func build(_ node: MathExpression, size: Double, display: Bool) -> MathBox {
        let small = max(2, size * 0.72), gap = size * 0.16, rule = max(0.25, size * 0.045)
        switch node {
        case .grid(let grid): return layoutGrid(grid, size: size)
        case .token(let text, let italic, let spacing):
            var value = glyph(text, size: size, italic: italic); value.spacing = spacing; return value
        case .largeOperator(let text, _): return glyph(text, size: display && text != "lim" ? size * 1.35 : size)
        case .space(let em): return .init(width: size * em)
        case .row(let values):
            var result = MathBox(), previous = 0.0
            var followsOperator = true
            for value in values {
                var child = box(value, size: size, display: display)
                if followsOperator, case .token(let text,_,_) = value, ["−", "+"].contains(text) { child.spacing = 0 }
                let x = result.width + (result.glyphs.isEmpty ? 0 : max(previous, child.spacing) * size)
                result.add(child, x: x); previous = child.spacing
                if case .token(_,_,let spacing) = value { followsOperator = spacing > 0 }
                else { followsOperator = false }
            }
            return result
        case .fraction(let numerator, let denominator):
            let a = box(numerator, size: display ? size : max(2, size * 0.82), display: false)
            let b = box(denominator, size: display ? size : max(2, size * 0.82), display: false)
            let width = max(a.width, b.width) + gap * 2, axis = size * 0.25
            var result = MathBox(width: width)
            result.add(a, x: (width-a.width)/2, y: axis + gap + rule/2 + a.descent)
            result.add(b, x: (width-b.width)/2, y: axis - gap - rule/2 - b.ascent)
            result.rules = [.init(x1: 0, y1: axis, x2: width, y2: axis, thickness: rule)] + result.rules
            return result
        case .root(let inner):
            let child = box(inner, size: size, display: display)
            let hook = size * 0.65, roof = child.ascent + gap
            var result = MathBox()
            result.add(child, x: hook + gap)
            result.width += gap; result.ascent = roof + rule/2; result.descent = max(child.descent, size*0.1)
            let points = [(0.0,size*0.18),(hook*0.22,size*0.3),(hook*0.5,-result.descent),(hook,roof),(result.width,roof)]
            result.rules += zip(points,points.dropFirst()).map { .init(x1:$0.0, y1:$0.1, x2:$1.0, y2:$1.1, thickness:rule) }
            return result
        case .fenced(let left, let inner, let right):
            let child = box(inner, size: size, display: display)
            if !child.grids.isEmpty { return fencedGrid(child, left: left, right: right, size: size) }
            let height = max(size, child.ascent + child.descent + gap)
            func fence(_ text: String) -> MathBox {
                guard !text.isEmpty else { return MathBox() }
                let normal = glyph(text, size: size)
                return glyph(text, size: size * max(1, height / max(1,normal.ascent+normal.descent)))
            }
            let a = fence(left), b = fence(right), center = (child.ascent-child.descent)/2
            var result = MathBox()
            result.add(a,x:0,y:center-(a.ascent-a.descent)/2)
            result.add(child,x:result.width + gap/2)
            result.add(b,x:result.width + gap/2,y:center-(b.ascent-b.descent)/2)
            return result
        case .scripts(let base, let sub, let sup):
            let core = box(base, size: size, display: display)
            let low = sub.map { box($0,size:small,display:false) }, high = sup.map { box($0,size:small,display:false) }
            var result = core
            if display, case .largeOperator(_, let limits) = base, limits {
                let width = max(core.width, low?.width ?? 0, high?.width ?? 0)
                result = MathBox(width: width); result.add(core,x:(width-core.width)/2)
                if let high { result.add(high,x:(width-high.width)/2,y:core.ascent+gap+high.descent) }
                if let low { result.add(low,x:(width-low.width)/2,y:-core.descent-gap-low.ascent) }
            } else {
                var up = max(size*0.45, core.ascent - size*0.3), down = max(size*0.25,core.descent + size*0.1)
                if let low, let high {
                    let shortfall = gap - ((up-high.descent)-(-down+low.ascent))
                    if shortfall > 0 { up += shortfall/2; down += shortfall/2 }
                }
                if let high { result.add(high,x:core.width+size*0.04,y:up) }
                if let low { result.add(low,x:core.width+size*0.04,y:-down) }
            }
            return result
        }
    }
    private static func italic(_ source: String) -> String {
        let greek = Dictionary(uniqueKeysWithValues: zip(Array("αβγδεζηθικλμνξοπρστυφχψω"), Array("𝛼𝛽𝛾𝛿𝜀𝜁𝜂𝜃𝜄𝜅𝜆𝜇𝜈𝜉𝜊𝜋𝜌𝜎𝜏𝜐𝜑𝜒𝜓𝜔")))
        return source.map { char -> String in
            if let value = greek[char] { return String(value) }
            guard let value = char.asciiValue else { return String(char) }
            if char == "h" { return "ℎ" }
            if (65...90).contains(value) { return String(UnicodeScalar(0x1D434 + Int(value)-65)!) }
            if (97...122).contains(value) { return String(UnicodeScalar(0x1D44E + Int(value)-97)!) }
            return String(char)
        }.joined()
    }
}

/// Preserve existing metrics for ordinary text; equations and scripts can enlarge a row.
struct TextRowMetrics {
    let baseline: Double
    let height: Double
    init(_ runs: [StyledRun], size: Double, leading: Double, fonts: FontCatalog) {
        var above = size, below = leading-size
        for run in runs {
            if run.link != nil, run.equation != nil {
                let rule = fonts.linkUnderline(run,size:size)
                below = max(below,run.baseline(0,size:size)+rule.offset+rule.thickness/2)
            }
            if let rule = fonts.underline(run,size:size) {
                below = max(below,run.baseline(0,size:size)+rule.offset+rule.thickness/2)
            }
            if let equation = run.equation {
                let box = fonts.equation(equation, size: run.fontSize(size))
                let shift = -run.baseline(0,size:size)
                above = max(above,box.ascent + shift + size*0.06); below = max(below,box.descent - shift + size*0.06)
            } else if run.script != nil {
                let font = fonts[run.style].pdf, actualSize = run.fontSize(size)
                let shift = -run.baseline(0,size:size)
                above = max(above,font.ascent(forSize:actualSize)+shift)
                below = max(below,font.descent(forSize:actualSize)-shift)
            }
        }
        baseline = above; height = above+below
    }
}

struct PositionedEquation: Codable {
    let blockID: Int
    let page: Int
    let column: Int
    let source: String
    let syntax: Equation.Syntax
    let display: Bool
    let x: Double
    let baseline: Double
    let box: MathBox
}

enum EquationGeometry {
    static func record(in layout: inout PageLayout, fonts: FontCatalog) {
        layout.equations = []
        for line in layout.lines {
            var regions: [(runs:[StyledRun],x:Double,spacing:Double)] = [(line.runs,line.x,line.wordSpacing)]
            if let marker = line.marker, let runs = marker.runs { regions.append((runs,marker.x,0)) }
            for region in regions {
                var x = region.x
                for run in region.runs {
                    if let value = run.equation {
                        layout.equations.append(.init(blockID: line.blockID, page: line.page, column: line.column,
                            source: value.source, syntax: value.syntax, display: value.display, x: x,
                            baseline: run.baseline(line.baseline,size:line.size), box: fonts.equation(value, size: run.fontSize(line.size))))
                    }
                    x += fonts.width(run, size: line.size) + run.extraWidth(region.spacing)
                }
            }
        }
    }
}
