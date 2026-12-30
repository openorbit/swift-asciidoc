// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

struct PageFootnoteConstraints {
    var reservations: [Int: Double] = [:]
    var referenceFloors: [String: Int] = [:]
    var noteOnly: Set<Int> = []
    var budgets: [Int: Double] = [:]
}

struct PageFootnoteArea: Codable {
    var page: Int
    var x: Double
    let top: Double
    let width: Double
    let height: Double
    let noteOnly: Bool
    let referenceIDs: [String]
}

struct PageFootnoteLayout {
    let fonts: FontCatalog
    let images: ImageCatalog?
    let style: NativePDFStyle
    let maximumPasses: Int
    var hyphenator: NativePDFHyphenator? = nil

    func layout(_ blocks: [FlowBlock], geometry: PageGeometry) throws -> PageLayout {
        let capacity = geometry.height - geometry.top - geometry.bottom
        let preferred = capacity * style.footnoteMaximumFraction
        let notes = try MeasuredFootnotes(blocks.flatMap(\.footnotes), fonts: fonts,
            width: geometry.contentWidth, style: style[.footnote as NativePDFTextRole])
        var constraints = PageFootnoteConstraints()
        var observed: [String: Int] = [:]
        for pass in 1...maximumPasses {
            var body = try Paginator(fonts: fonts, imageCatalog: images, style: style,
                pageFootnotes: constraints, hyphenator: hyphenator).layout(blocks, geometry: geometry)
            var refs: [Int: [FootnoteReference]] = [:]
            var retry = false
            for line in body.lines {
                for ref in line.runs.compactMap(\.footnote) {
                    if let previous = observed[ref.occurrenceID], line.page < previous {
                        constraints.referenceFloors[ref.occurrenceID] = previous
                        retry = true
                    }
                    observed[ref.occurrenceID] = max(observed[ref.occurrenceID] ?? 0, line.page)
                    refs[line.page, default: []].append(ref)
                }
            }
            if retry { continue }
            for (page, budget) in body.pageNoteBudgetRequests {
                constraints.budgets[page] = min(constraints.budgets[page] ?? capacity, budget)
            }
            let occupied = Set(body.lines.map(\.page) + body.images.map(\.page))
            var pending: [MeasuredFootnotes.Request] = []
            var plans: [Int: MeasuredFootnotes.Plan] = [:]
            var reservations: [Int: Double] = [:]
            var page = 0
            while page < body.pageCount || !pending.isEmpty {
                let local = refs[page] ?? []
                if constraints.noteOnly.contains(page), pending.isEmpty, local.isEmpty {
                    constraints.noteOnly.remove(page); retry = true; break
                }
                let onlyNotes = !occupied.contains(page) || constraints.noteOnly.contains(page)
                let budget = onlyNotes ? capacity : min(preferred, constraints.budgets[page] ?? capacity)
                guard let plan = notes.plan(pending: pending, references: local, maximumHeight: budget, atomicHeight: budget) else {
                    guard let latest = local.last else {
                        throw NativePDFError.unsupported("The page footnote area cannot fit a continuation.")
                    }
                    // A single atomic line/row must be able to start all of its
                    // notes on a fresh page. Moving that unit cannot fix an
                    // intrinsically too-small sink.
                    let cohort = atomicReferences(containing: latest, layout: body)
                    if pending.isEmpty, notes.plan(pending: [], references: cohort, maximumHeight: preferred, atomicHeight: preferred) == nil {
                        throw NativePDFError.unsupported("The page footnote area cannot fit the initial fragments for an atomic body group.")
                    }
                    let first = local.first { $0.noteID == latest.noteID }!
                    constraints.referenceFloors[first.occurrenceID] = page + 1
                    retry = true
                    break
                }
                if !pending.isEmpty, plan.fragments.isEmpty {
                    guard !onlyNotes else { throw NativePDFError.unsupported("A page footnote continuation cannot make progress; enlarge the page or reduce note leading.") }
                    constraints.noteOnly.insert(page)
                    reservations[page] = capacity
                    retry = true
                    break
                }
                let height = notes.height(plan)
                if height > 0 { reservations[page] = height; plans[page] = plan }
                pending = plan.fragments.compactMap { fragment in
                    let end = fragment.request.start + fragment.count
                    guard end < notes.notes[fragment.request.id]!.lines.count else { return nil }
                    var next = fragment.request; next.start = end; return next
                } + plan.deferred
                page += 1
            }
            if retry { continue }
            if reservations != constraints.reservations {
                constraints.reservations = reservations
                continue
            }
            // Reference floors can leave an empty intermediate page after
            // another note moves. Remove that gap from the constraints and
            // reflow, rather than returning an artificial blank page.
            let used = occupied.union(plans.keys)
            let empty = (0..<(used.max().map { $0 + 1 } ?? 0)).filter { !used.contains($0) }
            if !empty.isEmpty {
                func shifted(_ page: Int) -> Int { page - empty.filter { $0 < page }.count }
                func remap(_ values: [Int: Double]) -> [Int: Double] {
                    Dictionary(uniqueKeysWithValues: values.filter { !empty.contains($0.key) }.map { (shifted($0.key), $0.value) })
                }
                constraints.reservations = remap(constraints.reservations)
                constraints.budgets = remap(constraints.budgets)
                constraints.noteOnly = Set(constraints.noteOnly.filter { !empty.contains($0) }.map(shifted))
                constraints.referenceFloors = constraints.referenceFloors.mapValues(shifted)
                observed = observed.mapValues(shifted)
                continue
            }
            for page in plans.keys.sorted() {
                let plan = plans[page]!
                let height = notes.height(plan)
                body.pageFootnoteAreas.append(.init(page: page, x: geometry.left,
                    top: geometry.height - geometry.bottom - height, width: geometry.contentWidth, height: height,
                    noteOnly: !occupied.contains(page), referenceIDs: (refs[page] ?? []).map(\.occurrenceID)))
                _ = notes.place(plan, page: page, column: 0, layout: &body, fonts: fonts, spansColumns: true)
            }
            body.pageNotePasses = pass
            try NavigationResolver.position(blocks, layout: &body, fonts: fonts)
            return body
        }
        throw NativePDFError.pageNotesDidNotConverge(maximumPasses)
    }

    private func atomicReferences(containing reference: FootnoteReference, layout: PageLayout) -> [FootnoteReference] {
        guard let index = layout.lines.firstIndex(where: { $0.runs.contains { $0.footnote?.occurrenceID == reference.occurrenceID } }) else { return [] }
        if let row = layout.tableRows.first(where: { $0.cells.contains { $0.lineIndices.contains(index) } }) {
            return row.cells.flatMap(\.lineIndices).flatMap { layout.lines[$0].runs.compactMap(\.footnote) }
        }
        let line = layout.lines[index]
        if line.kind == .image {
            return layout.lines.filter { $0.blockID == line.blockID }.flatMap { $0.runs.compactMap(\.footnote) }
        }
        return line.runs.compactMap(\.footnote)
    }
}
