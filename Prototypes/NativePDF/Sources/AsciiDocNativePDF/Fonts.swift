// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF

enum FontStyle: String, Codable, CaseIterable, Sendable { case regular, bold, italic, code }

final class FontFace {
    let pdf: TrueTypeFont
    init(data: Data) throws { pdf = try TrueTypeFont(data: data) }
}

final class FontCatalog {
    private let faces: [FontStyle: FontFace]
    init(fonts: NativePDFFontSet? = nil) throws {
        let files = try fonts ?? NativePDFFontSet.bundled()
        faces = try [.regular: FontFace(data: Data(contentsOf: files.regular)),
            .bold: FontFace(data: Data(contentsOf: files.bold)),
            .italic: FontFace(data: Data(contentsOf: files.italic)),
            .code: FontFace(data: Data(contentsOf: files.monospace))]
    }
    subscript(_ style: FontStyle) -> FontFace { faces[style]! }
    func width(_ runs: [StyledRun], size: Double) -> Double {
        runs.reduce(0) { $0 + self[$1.style].pdf.width(of: $1.text, size: $1.fontSize(size)) }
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
