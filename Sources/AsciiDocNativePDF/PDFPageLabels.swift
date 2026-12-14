// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF

/// Translate finalized numbering sequences to the PDF number tree. PDF's native
/// range format supports a prefix followed by a number. Other authored formats
/// use fixed per-page labels so suffixes/repeated tokens remain exact.
enum PDFPageLabelBridge {
    static func ranges(for layout: PageLayout) throws -> [PDFPageLabel] {
        guard layout.pageLabels.count == layout.pageCount else {
            throw NativePDFError.unsupported("PDF page labels require finalized page numbering.")
        }
        var result: [PDFPageLabel] = []
        var nextPage = 0
        for sequence in layout.pageSequences {
            guard sequence.startPage == nextPage, sequence.pageCount > 0,
                  sequence.pageCount <= layout.pageCount - nextPage,
                  let style = NativePDFPageNumbering.Style(rawValue: sequence.style) else {
                throw NativePDFError.unsupported("PDF page-label sequences must cover all physical pages in order.")
            }
            let policy = NativePDFPageNumbering(style: style, start: sequence.start, format: sequence.format)
            for offset in 0..<sequence.pageCount {
                guard try policy.label(page: offset) == layout.pageLabels[nextPage + offset] else {
                    throw NativePDFError.unsupported("PDF viewer labels differ from finalized printed labels.")
                }
            }
            let parts = sequence.format.components(separatedBy: "{n}")
            if parts.count == 2, parts[1].isEmpty {
                let pdfStyle: PDFPageLabel.Style
                switch style {
                case .decimal: pdfStyle = .decimal
                case .lowerRoman: pdfStyle = .lowerRoman
                case .upperRoman: pdfStyle = .upperRoman
                }
                result.append(.init(pageIndex: nextPage, style: pdfStyle,
                    prefix: parts[0].isEmpty ? nil : parts[0], start: sequence.start))
            } else {
                for offset in 0..<sequence.pageCount {
                    let page = nextPage + offset
                    result.append(.init(pageIndex: page, style: nil, prefix: layout.pageLabels[page]))
                }
            }
            nextPage += sequence.pageCount
        }
        guard nextPage == layout.pageCount else {
            throw NativePDFError.unsupported("PDF page-label sequences must cover all physical pages.")
        }
        return result
    }
}
