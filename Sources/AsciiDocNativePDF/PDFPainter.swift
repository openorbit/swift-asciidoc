// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import SwiftPDF

enum PDFPainter {
    private static func paintText(_ run: StyledRun, size: Double, x: Double, baseline: Double, height: Double,
                                  context: DrawingContext, fonts: FontCatalog) {
        func segments(x: Double, y: Double) {
            var cursor = x
            for segment in run.textSegments(size) {
                context.setFont(fonts[run.style].pdf,size:segment.size)
                context.show(segment.text,at:.init(x:cursor,y:y))
                cursor += fonts[run.style].pdf.width(of:segment.text,size:segment.size)
            }
        }
        if run.oblique == true {
            context.withState {
                context.translate(x:x,y:height-baseline)
                context.concatenate(.init(a:1,b:0,c:StyledRun.obliqueShear,d:1,tx:0,ty:0))
                segments(x:0,y:0)
            }
        } else { segments(x:x,y:height-baseline) }
    }

    private static func paintEquation(_ box: MathBox, x: Double, baseline: Double, height: Double,
                                      context: DrawingContext, fonts: FontCatalog, stroke: PDFColor) {
        for glyph in box.glyphs {
            context.setFont(fonts[.math].pdf, size: glyph.size)
            if glyph.scaleY == 1 {
                context.show(glyph.text, at: .init(x: x + glyph.x, y: height - baseline + glyph.y))
            } else {
                context.withState {
                    context.translate(x: x + glyph.x, y: height - baseline + glyph.y)
                    context.scale(x: 1, y: glyph.scaleY)
                    context.show(glyph.text, at: .init(x: 0, y: 0))
                }
            }
        }
        context.setStrokeColor(stroke)
        for rule in box.rules {
            context.setLineWidth(rule.thickness)
            context.stroke(.line(from: .init(x: x + rule.x1, y: height - baseline + rule.y1),
                to: .init(x: x + rule.x2, y: height - baseline + rule.y2)))
        }
    }

    static func render(_ layout: PageLayout, fonts: FontCatalog, images: ImageCatalog? = nil, style: NativePDFStyle, decoration: NativePDFDecoration, metadata: NativePDFMetadata) throws -> Data {
        guard layout.images.allSatisfy({ images?.raster(for: $0.assetKey) != nil }) else {
            throw NativePDFError.unsupported("Missing decoded image during PDF emission.")
        }
        let pdf = PDFDocument(metadata: .init(title: metadata.title, author: metadata.author, subject: metadata.subject))
        let ink = style.textColor.pdf
        let teal = style.accentColor.pdf
        pdf.useFlateCompression()
        let pages = (0..<layout.pageCount).map { _ in pdf.addPage(width: layout.width, height: layout.height) }
        try pdf.setPageLabels(PDFPageLabelBridge.ranges(for: layout))
        for number in 0..<layout.pageCount {
            guard !layout.blankPages.contains(number) else { continue }
            let page = pages[number]
            let left = layout.pageLeft(number), right = layout.pageRight(number)
            page.draw { context in
                if let header = decoration.header, layout.top >= max(40, style.runningTextSize * 4), fonts[.code].pdf.width(of: header, size: style.runningTextSize) <= layout.contentWidth {
                    context.setFillColor(teal)
                    context.setFont(fonts[.code].pdf, size: style.runningTextSize)
                    context.show(header, at: .init(x: left, y: layout.height - layout.top / 2))
                    context.setStrokeColor(style.pageRuleColor.pdf)
                    context.setLineWidth(0.5)
                    context.stroke(.line(from: .init(x: left, y: layout.height - layout.top + 12),
                        to: .init(x: layout.width - right, y: layout.height - layout.top + 12)))
                }
                for text in layout.runningText where text.page == number {
                    context.setFillColor(text.band == "header" ? teal : style.mutedColor.pdf)
                    context.setFont(fonts[.regular].pdf, size: style.runningTextSize)
                    context.show(text.text, at: .init(x: text.x, y: layout.height - text.baseline))
                    if text.rule {
                        context.setStrokeColor(style.pageRuleColor.pdf)
                        context.setLineWidth(0.5)
                        context.stroke(.line(from: .init(x: left, y: layout.height - layout.top + 6),
                            to: .init(x: layout.width - right, y: layout.height - layout.top + 6)))
                    }
                }
                let pageNotes = layout.pageFootnoteAreas.first { $0.page == number }
                if decoration.columnRules, layout.columns > 1, pageNotes?.noteOnly != true {
                    context.setStrokeColor(style.columnRuleColor.pdf)
                    context.setLineWidth(0.4)
                    for column in 1..<layout.columns {
                        let x = layout.columnX(column, page: number) - layout.columnGap / 2
                        context.stroke(.line(from: .init(x: x, y: layout.height - layout.top), to: .init(x: x, y: pageNotes.map { layout.height - $0.top } ?? layout.bottom)))
                    }
                }
                for image in layout.images where image.page == number {
                    context.draw(images!.raster(for: image.assetKey)!,
                        in: .init(x: image.x, y: layout.height - image.top - image.height, width: image.width, height: image.height))
                }
                for row in layout.tableRows where row.page == number {
                    for cell in row.cells {
                        let rect = Rectangle(x: cell.x, y: layout.height - row.top - row.height,
                            width: cell.width, height: row.height)
                        context.setFillColor(row.isHeader ? style.tableHeaderBackground.pdf : .white)
                        context.fill(.rect(rect))
                        context.setStrokeColor(style.tableBorder.pdf)
                        context.setLineWidth(0.4)
                        context.stroke(.rect(rect))
                    }
                }
                for fragment in layout.verbatimFragments where fragment.page == number {
                    let rect = Rectangle(x: fragment.x, y: layout.height - fragment.top - fragment.height,
                        width: fragment.width, height: fragment.height)
                    context.setFillColor(style.verbatimBackground.pdf)
                    context.fill(.rect(rect))
                    context.setStrokeColor(style.verbatimBorder.pdf)
                    context.setLineWidth(0.4)
                    context.stroke(.rect(rect))
                    if fragment.continuesFromPrevious {
                        context.setStrokeColor(teal)
                        context.setLineWidth(1.2)
                        context.stroke(.line(from: .init(x: fragment.x + 1, y: layout.height - fragment.top),
                            to: .init(x: fragment.x + 12, y: layout.height - fragment.top)))
                    }
                }
                var noteRegions: Set<Int> = []
                for note in layout.footnotes where note.page == number && noteRegions.insert(note.column).inserted {
                    context.setStrokeColor(style.mutedColor.pdf)
                    context.setLineWidth(0.5)
                    let x = layout.columnX(note.column, page: number)
                    let y = layout.height - note.separatorTop
                    context.stroke(.line(from: .init(x: x, y: y), to: .init(x: x + min(72, (note.spansColumns ? layout.contentWidth : layout.columnWidth) / 3), y: y)))
                }
                for entry in layout.generatedEntries {
                    let pageNumber = layout.lines[entry.numberLineIndex]
                    guard pageNumber.page == number, let index = entry.labelLineIndices.last else { continue }
                    let label = layout.lines[index]
                    let start = label.x + label.width + 5
                    let end = pageNumber.x - 7
                    if end > start {
                        context.setFillColor(style.mutedColor.pdf)
                        let count = min(1000, Int((end - start) / 4))
                        for dot in 0..<count {
                            context.fill(.ellipse(in: Rectangle(x: start + Double(dot) * 4,
                                y: layout.height - label.baseline - 1, width: 0.6, height: 0.6)))
                        }
                    }
                }
                for line in layout.lines where line.page == number {
                    if let fragment = line.sourceFragment, fragment > 0 {
                        context.setStrokeColor(teal)
                        context.setLineWidth(0.7)
                        let x = line.x - 5
                        let y = layout.height - line.baseline + 3
                        context.stroke(.line(from: .init(x: x, y: y + 3), to: .init(x: x, y: y)))
                        context.stroke(.line(from: .init(x: x, y: y), to: .init(x: x + 3, y: y)))
                        context.stroke(.line(from: .init(x: x + 3, y: y), to: .init(x: x + 2, y: y + 1)))
                        context.stroke(.line(from: .init(x: x + 3, y: y), to: .init(x: x + 2, y: y - 1)))
                    }
                    let paint: (DrawingContext) -> Void = { context in
                        if let marker = line.marker {
                            context.setFillColor(ink)
                            if let runs = marker.runs {
                                var markerX = marker.x
                                for run in runs {
                                    let startX = markerX
                                    context.setFillColor(run.link == nil ? ink : teal)
                                    let baseline = run.baseline(line.baseline,size:line.size)
                                    if let equation = run.equation {
                                        let box = fonts.equation(equation,size:run.fontSize(line.size))
                                        paintEquation(box,x:markerX,baseline:baseline,height:layout.height,context:context,fonts:fonts,stroke:run.link == nil ? ink : teal)
                                        markerX += box.width
                                    } else {
                                        paintText(run,size:line.size,x:markerX,baseline:baseline,height:layout.height,context:context,fonts:fonts)
                                        markerX += fonts.width(run,size:line.size)
                                    }
                                    let labelRule = fonts.underline(run,size:line.size) ?? (run.link == nil ? nil : fonts.linkUnderline(run,size:line.size))
                                    if let rule = labelRule {
                                        context.setStrokeColor(run.link == nil ? ink : teal)
                                        context.setLineWidth(rule.thickness)
                                        let y = layout.height-baseline-rule.offset
                                        context.stroke(.line(from:.init(x:startX,y:y),to:.init(x:markerX,y:y)))
                                    }
                                }
                            } else {
                                context.setFont(fonts[.regular].pdf, size: line.size)
                                context.show(marker.text, at: .init(x: marker.x, y: layout.height - line.baseline))
                            }
                        }
                        var x = line.x
                        for run in line.runs {
                            let size = run.fontSize(line.size)
                            let baseline = run.baseline(line.baseline, size: line.size)
                            let width = fonts.width(run, size: line.size) + run.extraWidth(line.wordSpacing)
                            let generated = line.kind == .generatedEntry || line.kind == .generatedPageNumber
                            context.setFillColor((run.link != nil && !generated) || (run.style == .code && !line.kind.isVerbatim) ? teal : ink)
                            if let equation = run.equation {
                                let box = fonts.equation(equation, size: size)
                                paintEquation(box,x:x,baseline:baseline,height:layout.height,context:context,fonts:fonts,stroke:run.link == nil ? ink : teal)
                            } else {
                                paintText(run,size:line.size,x:x,baseline:baseline,height:layout.height,context:context,fonts:fonts)
                            }
                            if let rule = fonts.underline(run,size:line.size) {
                                context.setStrokeColor((run.link != nil && !generated) || (run.style == .code && !line.kind.isVerbatim) ? teal : ink)
                                context.setLineWidth(rule.thickness)
                                let y = layout.height-baseline-rule.offset
                                context.stroke(.line(from:.init(x:x,y:y),to:.init(x:x+width,y:y)))
                            } else if run.link != nil && !generated && run.link?.kind != .footnote && run.link?.kind != .footnoteBacklink {
                                context.setStrokeColor(teal)
                                context.setLineWidth(0.5)
                                let y = layout.height - baseline - fonts.linkUnderline(run,size:line.size).offset
                                context.stroke(.line(from: .init(x: x, y: y), to: .init(x: x + width, y: y)))
                            }
                            x += width
                        }
                    }
                    if let marker = line.marker {
                        context.withActualText(marker.text + " " + line.logicalText, paint)
                    } else if line.wordSpacing > 0 || line.runs.contains(where: { $0.sourceText != nil || $0.equation != nil || $0.smallCaps == true }) {
                        context.withActualText(line.logicalText, paint)
                    } else {
                        paint(context)
                    }
                }
                if layout.bottom >= max(24, style.runningTextSize * 3), decoration.footer != nil || decoration.pageNumbers {
                    context.setFillColor(style.mutedColor.pdf)
                    context.setFont(fonts[.code].pdf, size: style.runningTextSize)
                    let label = decoration.footer ?? ""
                    let number = decoration.pageNumbers ? "\(layout.pageLabels.indices.contains(number) ? layout.pageLabels[number] : String(number + 1)) / \(layout.pageLabels.last ?? String(layout.pageCount))" : ""
                    let numberWidth = fonts[.code].pdf.width(of: number, size: style.runningTextSize)
                    if fonts[.code].pdf.width(of: label, size: style.runningTextSize) + numberWidth + 12 <= layout.contentWidth {
                        context.show(label, at: .init(x: left, y: layout.bottom / 2))
                    }
                    if numberWidth <= layout.contentWidth {
                        context.show(number, at: .init(x: layout.width - right - numberWidth, y: layout.bottom / 2))
                    }
                }
            }
        }
        let destinations = Dictionary(uniqueKeysWithValues: layout.destinations.map { ($0.id, $0) })
        for link in layout.links {
            let target: PDFLinkTarget
            switch link.target.kind {
            case .uri: target = .uri(link.target.value)
            case .registryID:
                guard let destination = layout.registeredObjects.first(where: { $0.object.id == link.target.value }) else {
                    throw NativePDFError.unsupported("Missing generated-list destination: \(link.target.value)")
                }
                target = .destination(.init(pageIndex: destination.page,
                    point: .init(x: destination.x, y: layout.height - destination.top)))
            case .footnote, .footnoteBacklink:
                let id = (link.target.kind == .footnoteBacklink ? "back-" : "") + link.target.value
                guard let destination = layout.noteDestinations.first(where: { $0.id == id }) else {
                    throw NativePDFError.unsupported("Missing footnote destination: \(id)")
                }
                target = .destination(.init(pageIndex: destination.page,
                    point: .init(x: destination.x, y: layout.height - destination.top)))
            case .internalID:
                guard let destination = destinations[link.target.value] else {
                    throw NativePDFError.unsupported("Missing rendered destination: \(link.target.value)")
                }
                target = .destination(.init(pageIndex: destination.page,
                    point: .init(x: destination.x, y: layout.height - destination.top)))
            }
            try pdf.addLink(onPage: link.page,
                in: .init(x: link.x, y: layout.height - link.top - link.height, width: link.width, height: link.height), target: target)
        }
        func outlines(parent: Int?) -> [PDFOutline] {
            layout.bookmarks.enumerated().filter { $0.element.parent == parent }.map { index, item in
                .init(title: item.title, destination: .init(pageIndex: item.page,
                    point: .init(x: item.x, y: layout.height - item.top)), children: outlines(parent: index))
            }
        }
        try pdf.setOutline(outlines(parent: nil))
        return pdf.data()
    }

}
