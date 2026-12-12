// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF
import CHarfBuzzProbe

enum FontStyle: String, Codable, CaseIterable, Sendable {
    case regular, bold, italic, code
}

struct GlyphEvidence: Codable {
    let id: UInt32
    let cluster: UInt32
    let clusterText: String
    let advance: Int32
    let offsetX: Int32
    let offsetY: Int32
    let nominalAdvance: Int32
}

struct TextEvidence: Codable {
    let text: String
    let size: Double
    let style: FontStyle
    let upstreamMeasuredWidth: Double
    let referenceShapedWidth: Double
    let unitsPerEm: Double
    /// What an unpositioned Tj sequence would advance, using the PDF /W rounding.
    let nominalAdvance: Double
    /// Advance of the positioned glyph run actually used by show.
    let emittedAdvance: Double
    let glyphs: [GlyphEvidence]
    var widthDiscrepancy: Double { emittedAdvance - upstreamMeasuredWidth }
}

/// Independent shaping evidence; uses no swift-pdf internal APIs.
final class FontFace {
    let pdf: TrueTypeFont
    private let blob: OpaquePointer
    private let face: OpaquePointer
    private let font: OpaquePointer
    private let unitsPerEm: Double

    init(data: Data) throws {
        pdf = try TrueTypeFont(data: data)
        guard let blob = data.withUnsafeBytes({ bytes in
            hb_blob_create(bytes.baseAddress?.assumingMemoryBound(to: CChar.self),
                UInt32(bytes.count), HB_MEMORY_MODE_DUPLICATE, nil, nil)
        }) else { throw PrototypeError.invalidFont }
        self.blob = blob
        face = hb_face_create(blob, 0)
        font = hb_font_create(face)
        hb_ot_font_set_funcs(font)
        unitsPerEm = Double(hb_face_get_upem(face))
    }

    deinit {
        hb_font_destroy(font)
        hb_face_destroy(face)
        hb_blob_destroy(blob)
    }

    func evidence(_ text: String, size: Double, style: FontStyle) -> TextEvidence {
        let buffer = hb_buffer_create()
        defer { hb_buffer_destroy(buffer) }
        text.withCString { hb_buffer_add_utf8(buffer, $0, Int32(text.utf8.count), 0, Int32(text.utf8.count)) }
        hb_buffer_guess_segment_properties(buffer)
        hb_shape(font, buffer, nil, 0)
        var count: UInt32 = 0
        let infos = hb_buffer_get_glyph_infos(buffer, &count)!
        let positions = hb_buffer_get_glyph_positions(buffer, &count)!
        let bytes = Array(text.utf8)
        let boundaries = Array(Set((0..<Int(count)).map { Int(infos[$0].cluster) } + [bytes.count])).sorted()
        let glyphs = (0..<Int(count)).map { index -> GlyphEvidence in
            let info = infos[index]
            let position = positions[index]
            let start = Int(info.cluster)
            let end = boundaries.first(where: { $0 > start }) ?? bytes.count
            return GlyphEvidence(id: info.codepoint, cluster: info.cluster,
                clusterText: String(decoding: bytes[start..<end], as: UTF8.self),
                advance: position.x_advance, offsetX: position.x_offset, offsetY: position.y_offset,
                nominalAdvance: hb_font_get_glyph_h_advance(font, info.codepoint))
        }
        // swift-pdf emits each nominal width as a rounded, 1000-em integer in /W.
        let nominal = glyphs.reduce(0.0) { $0 + (Double($1.nominalAdvance) * 1000 / unitsPerEm).rounded() }
        let emitted = pdf.encodeGlyphRun(text, size: size)!.advance.x
        return TextEvidence(text: text, size: size, style: style,
            upstreamMeasuredWidth: pdf.width(of: text, size: size),
            referenceShapedWidth: glyphs.reduce(0.0) { $0 + Double($1.advance) } * size / unitsPerEm,
            unitsPerEm: unitsPerEm, nominalAdvance: nominal * size / 1000,
            emittedAdvance: emitted, glyphs: glyphs)
    }
}

final class FontCatalog {
    private let faces: [FontStyle: FontFace]

    init() throws {
        let names: [FontStyle: String] = [.regular: "NotoSerif-Regular", .bold: "NotoSerif-Bold",
            .italic: "NotoSerif-Italic", .code: "NotoSansMono-Regular"]
        var loaded: [FontStyle: FontFace] = [:]
        for (style, name) in names {
            guard let url = Bundle.module.url(forResource: name, withExtension: "ttf", subdirectory: "Resources/Fonts") else {
                throw PrototypeError.missingResource(name)
            }
            loaded[style] = try FontFace(data: Data(contentsOf: url))
        }
        faces = loaded
    }

    subscript(_ style: FontStyle) -> FontFace { faces[style]! }
    func width(_ runs: [StyledRun], size: Double) -> Double {
        runs.reduce(0) { $0 + self[$1.style].pdf.width(of: $1.text, size: size) }
    }
}

enum PrototypeError: Error {
    case invalidFont
    case missingResource(String)
    case unsupported(String)
    case cannotFitGrapheme(String)
    case invalidPageGeometry
}
