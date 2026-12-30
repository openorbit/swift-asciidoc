// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF

extension NativePDFTestFixtures {
    private static let ink = PDFColor.rgb(red: 0.12, green: 0.16, blue: 0.19)
    static func renderProbes(_ probes: [TextEvidence], fonts: ProbeFontCatalog) -> Data {
        let pdf = PDFDocument(metadata: .init(title: "Native PDF typography probes", author: "AsciiDoc-Swift"))
        let page = pdf.addPage(size: .a4)
        page.draw { context in
            func label(_ text: String, x: Double = 58, y: Double, size: Double = 9, style: ProbeFontStyle = .code) {
                context.setFont(fonts[style].pdf, size: size)
                context.setFillColor(ink)
                context.show(text, at: .init(x: x, y: y))
            }
            label("TYPESETTING / MEASURE AND PAINT", y: 794, style: .code)
            label("Can the font metrics be trusted?", y: 755, size: 21, style: .bold)
            label("Blue: reported width. Red: emitted glyph advance.", y: 726, style: .regular)
            label("Each row uses the fork's positioned text API.", y: 709, style: .regular)
            for (index, evidence) in probes.enumerated() {
                let top = 655 - Double(index) * 145
                label("PROBE \(index + 1)", y: top + 17)
                context.setFont(fonts[.regular].pdf, size: evidence.size)
                context.setFillColor(ink)
                context.show(evidence.text, at: .init(x: 58, y: top - 20))
                for (width, color) in [(evidence.upstreamMeasuredWidth, PDFColor.blue), (evidence.emittedAdvance, PDFColor.red)] {
                    context.setStrokeColor(color)
                    context.setLineWidth(0.8)
                    context.stroke(.line(from: .init(x: 58 + width, y: top - 25), to: .init(x: 58 + width, y: top + 1)))
                }
                label(String(format: "Measured %.3f pt / emitted %.3f pt / delta %+.3f pt",
                    evidence.upstreamMeasuredWidth, evidence.emittedAdvance, evidence.widthDiscrepancy), y: top - 47, size: 8)
                let multiScalar = evidence.glyphs.filter { $0.clusterText.unicodeScalars.count > 1 }.count
                let offsets = evidence.glyphs.filter { $0.offsetX != 0 || $0.offsetY != 0 }.count
                label("Multi-scalar clusters: \(multiScalar). Positioned glyphs: \(offsets).", y: top - 64, size: 8)
            }
            label("Compare extracted text with metrics.json; glyph appearance alone is insufficient.", y: 51, size: 8, style: .regular)
        }
        return pdf.data()
    }
}
