// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF

enum FontStyle: String, Codable, CaseIterable, Sendable { case regular, bold, italic, boldItalic, light, lightItalic, code, math }

final class FontFace {
    let pdf: TrueTypeFont
    init(data: Data) throws { pdf = try TrueTypeFont(data: data) }
}

final class FontCatalog {
    let mathBounds: MathFontBounds
    private var equations: [EquationKey: MathBox] = [:]
    private struct EquationKey: Hashable { let source: String; let syntax: String; let display: Bool; let size: Double }
    private let faces: [FontStyle: FontFace]
    init(fonts: NativePDFFontSet? = nil) throws {
        let files = try fonts ?? NativePDFFontSet.bundled()
        let mathData = try Data(contentsOf: files.math ?? NativePDFFontSet.bundledMath())
        mathBounds = try MathFontBounds(data: mathData)
        var loaded: [FontStyle:FontFace] = try [.math: FontFace(data: mathData),.regular: FontFace(data: Data(contentsOf: files.regular)),
            .bold: FontFace(data: Data(contentsOf: files.bold)),
            .italic: FontFace(data: Data(contentsOf: files.italic)),
            .code: FontFace(data: Data(contentsOf: files.monospace))]
        if let combined = files.boldItalic { loaded[.boldItalic] = try FontFace(data:Data(contentsOf:combined)) }
        if let light = files.light { loaded[.light] = try FontFace(data:Data(contentsOf:light)) }
        if let lightItalic = files.lightItalic { loaded[.lightItalic] = try FontFace(data:Data(contentsOf:lightItalic)) }
        faces = loaded
    }
    subscript(_ style: FontStyle) -> FontFace { faces[style]! }
    func width(_ runs: [StyledRun], size: Double) -> Double {
        runs.reduce(0) { $0 + width($1, size: size) }
    }
    func width(_ run: StyledRun, size: Double) -> Double {
        if let value = run.equation { return equation(value, size: run.fontSize(size)).width }
        return run.textSegments(size).reduce(0) { $0 + self[run.style].pdf.width(of:$1.text,size:$1.size) }
    }
    /// Distance below the run's (possibly shifted) baseline and stroke width.
    /// Equations reserve the complete box descent before drawing the line.
    func underline(_ run: StyledRun, size: Double) -> (offset: Double, thickness: Double)? {
        guard run.underline == true else { return nil }
        let actualSize = run.fontSize(size)
        let descent = run.equation.map { equation($0,size:actualSize).descent } ?? 0
        return (descent + actualSize * 0.12, max(0.35,actualSize * 0.05))
    }
    func linkOverhang(_ run: StyledRun, size: Double) -> (left:Double,right:Double) {
        guard run.oblique == true else { return (0,0) }
        let font = self[run.style].pdf, size = run.fontSize(size)
        return (font.descent(forSize:size)*StyledRun.obliqueShear,font.ascent(forSize:size)*StyledRun.obliqueShear)
    }
    func linkUnderline(_ run: StyledRun, size: Double) -> (offset:Double,thickness:Double) {
        let actualSize = run.fontSize(size)
        let descent = run.equation.map { equation($0,size:actualSize).descent } ?? 0
        return (descent+actualSize*0.12,0.5)
    }
    func equation(_ value: Equation, size: Double) -> MathBox {
        let key = EquationKey(source: value.source, syntax: value.syntax.rawValue, display: value.display, size: size)
        if let existing = equations[key] { return existing }
        let box = EquationTypesetter(fonts: self).layout(value, size: size)
        equations[key] = box
        return box
    }
    func validateEquations(_ blocks: [FlowBlock], style: NativePDFStyle) throws {
        for block in blocks {
            let runs = block.runs + (block.bibliography?.labelRuns ?? []) + block.footnotes.flatMap(\.runs) + (block.table?.cellRuns?.flatMap { $0.flatMap { $0 } } ?? [])
            for run in runs {
                guard faces[run.style] != nil else {
                    if run.style == .boldItalic { throw NativePDFError.invalidStyle("Custom fonts require a boldItalic face for combined emphasis.") }
                    throw NativePDFError.invalidStyle("Custom fonts require a \(run.style.rawValue) face for the selected text styling.")
                }
                guard let value = run.equation else { continue }
                let box = equation(value, size: style[block.kind].size > 0 ? style[block.kind].size : style[.body].size)
                for glyph in box.glyphs {
                    guard let encoded = self[.math].pdf.encodeGlyphRun(glyph.text, size: glyph.size),
                          !encoded.glyphs.isEmpty, encoded.glyphs.allSatisfy({ $0.operand != [0,0] }) else {
                        throw NativePDFError.unsupported("The math font has no glyph for \(glyph.text).")
                    }
                }
            }
        }
    }
}

public enum NativePDFError: Error, LocalizedError, Sendable {
    case invalidFont
    case missingResource(String)
    case unsupported(String)
    case cannotFitGrapheme(String)
    case invalidPageGeometry
    case invalidStyle(String)
    case layoutDidNotConverge(Int)
    case pageNotesDidNotConverge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidFont: "Invalid or unsupported font."
        case .missingResource(let name): "Missing bundled resource: \(name)."
        case .unsupported(let message), .invalidStyle(let message): message
        case .cannotFitGrapheme(let text): "The text region cannot fit the character \(text)."
        case .layoutDidNotConverge(let passes): "Generated content did not converge after \(passes) layout passes."
        case .pageNotesDidNotConverge(let passes): "Page footnote layout did not converge after \(passes) passes."
        case .invalidPageGeometry: "Invalid page geometry or physical length."
        }
    }
}
