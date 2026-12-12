//
// Copyright (c) 2025 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
//

#if canImport(SwiftUI)
import AsciiDocCore
import SwiftUI

/// The continuous semantic AsciiDoc editing surface.
///
/// The native text view displays a TextKit projection of the ISM and commits
/// edits directly to `AsciiDocEditorDocument`. It does not edit serialized
/// AsciiDoc source.
public struct AsciiDocEditorView: View {
    @Binding private var document: AsciiDocEditorDocument
    private let imageHooks: AsciiDocImageStoreHooks
    private let referenceHooks: AsciiDocReferenceHooks
    @State private var selection: AsciiDocEditorSelection?
    @State private var isShowingProperties = false
    @State private var isShowingReferencePicker = false
    @State private var isShowingCaptionPopover = false
    @State private var captionDraft = ""
    @State private var isShowingCustomAttributePrompt = false
    @State private var customAttributeName = ""

    public init(
        document: Binding<AsciiDocEditorDocument>,
        imageHooks: AsciiDocImageStoreHooks = .init(),
        referenceHooks: AsciiDocReferenceHooks = .init()
    ) {
        _document = document
        self.imageHooks = imageHooks
        self.referenceHooks = referenceHooks
    }

    public var body: some View {
        VStack(spacing: 0) {
            semanticToolbar
            Divider()
            PlatformSemanticTextView(
                document: $document,
                selection: $selection,
                imageHooks: imageHooks,
                referenceHooks: referenceHooks
            )
        }
        .background(.background)
        .sheet(isPresented: $isShowingProperties) {
            DocumentPropertiesSheet(document: $document) {
                isShowingProperties = false
            }
        }
        .sheet(isPresented: $isShowingReferencePicker) {
            ReferencePickerSheet(
                referenceHooks: referenceHooks,
                onSelect: { item in
                    insertReference(item)
                    isShowingReferencePicker = false
                },
                onCancel: {
                    isShowingReferencePicker = false
                }
            )
        }
        .sheet(isPresented: $isShowingCustomAttributePrompt) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Insert Attribute Reference")
                    .font(.headline)
                TextField("Attribute name (e.g. product, version)", text: $customAttributeName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { isShowingCustomAttributePrompt = false }
                    Button("Insert") {
                        if let selection {
                            self.selection = document.insertAttributeReference(customAttributeName, at: selection)
                        }
                        isShowingCustomAttributePrompt = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(customAttributeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(minWidth: 320)
        }
    }

    private var semanticToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu(blockStyleTitle) {
                    if selectedBlockIndex == nil {
                        Text(selection?.field.path == "title" ? "Document Title" : "Select text")
                    } else {
                        Menu("Heading") {
                            ForEach(1...5, id: \.self) { level in
                                Button("Heading \(level)") { setBlockStyle(.heading, headingLevel: level) }
                            }
                        }
                        .disabled(!canSetBlockStyle(.heading))
                        ForEach(AsciiDocEditorBlockKind.allCases.filter { $0 != .heading }) { kind in
                            Button(kind.title) { setBlockStyle(kind, headingLevel: nil) }
                                .disabled(!canSetBlockStyle(kind))
                        }
                    }
                }
                .help("Semantic paragraph or block style")

                Menu {
                    Button("Table", systemImage: "tablecells") { insertBlock(.table) }
                    Button("Image…", systemImage: "photo") { insertImageFromPicker() }
                    Button("Equation", systemImage: "function") { insertBlock(.equation) }
                    Button("Code Listing", systemImage: "chevron.left.forwardslash.chevron.right") { insertBlock(.listing) }
                    Button("Admonition", systemImage: "info.circle") { insertBlock(.admonition) }
                    Button("Verse", systemImage: "text.quote") { insertBlock(.verse) }
                    Divider()
                    Button("Bulleted List", systemImage: "list.bullet") { insertBlock(.unorderedList) }
                    Button("Numbered List", systemImage: "list.number") { insertBlock(.orderedList) }
                    Button("Description List", systemImage: "list.bullet.rectangle") { insertBlock(.descriptionList) }
                    Divider()
                    Button("Heading", systemImage: "textformat.size") { insertBlock(.heading) }
                    Button("XAD Directive", systemImage: "rectangle.3.group") { insertBlock(.xadDirective) }
                } label: {
                    Label("Insert", systemImage: "plus")
                }
                .help("Insert a table, image, equation, list, or XAD block")

                Menu {
                    if document.documentAttributes.isEmpty {
                        Text("No attributes defined yet")
                    } else {
                        ForEach(document.documentAttributes, id: \.key) { item in
                            Button("{\(item.key)}" + (item.value.isEmpty ? "" : " — \(item.value)")) {
                                if let selection {
                                    self.selection = document.insertAttributeReference(item.key, at: selection)
                                }
                            }
                        }
                        Divider()
                    }
                    Button("Custom Attribute…") {
                        customAttributeName = ""
                        isShowingCustomAttributePrompt = true
                    }
                } label: {
                    Label("Attribute", systemImage: "curlybraces")
                }
                .disabled(selection == nil)
                .help("Insert an inline attribute pill")

                if !referenceHooks.categories.isEmpty {
                    Button {
                        isShowingReferencePicker = true
                    } label: {
                        Label("Reference", systemImage: "link.badge.plus")
                    }
                    .buttonStyle(.borderless)
                    .help("Insert an inline reference")
                }

                Button {
                    isShowingProperties = true
                } label: {
                    Label("Properties", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderless)
                .help("Edit document attributes, authors, and XAD version changelog")

                Divider().frame(height: 20)

                ForEach(AsciiDocInlineMarkup.allCases) { markup in
                    Button {
                        applyInline(markup)
                    } label: {
                        Image(systemName: markup.symbol)
                    }
                    .buttonStyle(.borderless)
                    .help(markup.title)
                    .accessibilityLabel(markup.title)
                    .disabled(!canApplyInline)
                }

                if let index = selectedBlockIndex, let kind = document.blockKind(at: index) {
                    if document.supportsCaption(at: index) {
                        Divider().frame(height: 20)
                        Button {
                            captionDraft = document.blockTitle(at: index) ?? ""
                            isShowingCaptionPopover = true
                        } label: {
                            Label(
                                (document.blockTitle(at: index)?.isEmpty == false) ? "Caption ✓" : "Caption",
                                systemImage: "captions.bubble"
                            )
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .popover(isPresented: $isShowingCaptionPopover) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Block Caption")
                                    .font(.headline)
                                TextField("Caption for this \(kind.title.lowercased())", text: $captionDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 260)
                                HStack {
                                    if document.blockTitle(at: index) != nil {
                                        Button("Clear", role: .destructive) {
                                            document.setBlockTitle(nil, at: index)
                                            isShowingCaptionPopover = false
                                        }
                                    }
                                    Spacer()
                                    Button("Done") {
                                        document.setBlockTitle(captionDraft, at: index)
                                        isShowingCaptionPopover = false
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            .padding(14)
                        }
                        .help("Set or edit block caption")
                    }
                    if kind == .table {
                        Divider().frame(height: 20)
                        tableControls(for: index)
                    } else if kind == .equation {
                        Divider().frame(height: 20)
                        equationControls(for: index)
                    } else if kind == .admonition, document.admonitionKind(at: index) != nil {
                        Divider().frame(height: 20)
                        admonitionControls(for: index)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
        }
        .background(.bar)
    }

    @ViewBuilder
    private func tableControls(for index: Int) -> some View {
        let coordinates = selectedTableCellCoordinates
        let hasHeader = document.tableHasHeaderRow(at: index)
        Button("+ Row") {
            document.appendTableRow(at: index)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Add a row to this table")

        Button("− Row") {
            document.removeTableRow(at: index, rowIndex: coordinates?.row)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Remove the current row from this table")

        Button("+ Col") {
            document.appendTableColumn(at: index)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Add a column to this table")

        Button("− Col") {
            document.removeTableColumn(at: index, columnIndex: coordinates?.column)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Remove the current column from this table")

        Button {
            document.toggleTableHeaderRow(at: index)
        } label: {
            Label("Header", systemImage: hasHeader ? "checkmark.square" : "square")
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help("Toggle table header row")
    }

    @ViewBuilder
    private func equationControls(for index: Int) -> some View {
        let current = document.mathKind(at: index) ?? .latex
        Picker(
            "Notation",
            selection: Binding(
                get: { current },
                set: { document.setMathKind($0, at: index) }
            )
        ) {
            Text("LaTeX").tag(AdocMathKind.latex)
            Text("AsciiMath").tag(AdocMathKind.asciimath)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 150)
        .help("Equation notation")
    }

    @ViewBuilder
    private func admonitionControls(for index: Int) -> some View {
        let current = document.admonitionKind(at: index) ?? .note
        Picker(
            "Admonition",
            selection: Binding(
                get: { current },
                set: { document.setAdmonitionKind($0, at: index) }
            )
        ) {
            ForEach(AsciiDocAdmonitionKind.allCases) { kind in
                Text(kind.rawValue).tag(kind)
            }
        }
        .labelsHidden()
        .frame(maxWidth: 130)
        .help("Admonition kind")
    }

    private var selectedTableCellCoordinates: (row: Int, column: Int)? {
        guard let path = selection?.field.path, path.hasPrefix("cell:") else { return nil }
        let parts = path.split(separator: ":")
        guard parts.count == 3, let row = Int(parts[1]), let column = Int(parts[2]) else { return nil }
        return (row, column)
    }

    private func insertBlock(_ kind: AsciiDocEditorBlockKind) {
        selection = document.insertBlock(kind: kind, after: selectedBlockIndex)
    }

    private func insertImageFromPicker() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.title = "Insert Image"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let storeImage = imageHooks.storeImage,
           let data = try? Data(contentsOf: url),
           let storedTarget = try? storeImage(data, url.lastPathComponent) {
            selection = document.insertImageBlock(
                target: storedTarget,
                alt: url.deletingPathExtension().lastPathComponent,
                after: selectedBlockIndex
            )
        } else {
            selection = document.insertImageBlock(
                target: url.path,
                alt: url.deletingPathExtension().lastPathComponent,
                after: selectedBlockIndex
            )
        }
        #else
        insertBlock(.image)
        #endif
    }

    private var selectedBlockIndex: Int? {
        guard let index = selection?.field.blockIndex, document.blocks.indices.contains(index) else { return nil }
        return index
    }

    private var blockStyleTitle: String {
        guard let selection else { return "Style" }
        if selection.field.blockIndex == -1 { return "Title" }
        guard let index = selectedBlockIndex, let kind = document.blockKind(at: index) else { return "Style" }
        if kind == .heading { return "Heading \(document.headingLevel(at: index) ?? 1)" }
        return kind.title
    }

    private var canApplyInline: Bool {
        guard let selection, selection.range.length > 0 else { return false }
        return document.semanticText(for: selection.field) != nil
    }

    private func applyInline(_ markup: AsciiDocInlineMarkup) {
        guard let selection else { return }
        _ = document.applySemanticInline(markup, to: selection.field, visibleRange: selection.range)
    }

    private func canSetBlockStyle(_ kind: AsciiDocEditorBlockKind) -> Bool {
        guard let index = selectedBlockIndex else { return false }
        return document.blockKind(at: index) == kind || document.canTransformBlock(at: index, to: kind)
    }

    private func setBlockStyle(_ kind: AsciiDocEditorBlockKind, headingLevel: Int?) {
        guard let selection, selectedBlockIndex != nil else { return }
        let updatedSelection = document.setBlockStyle(kind, headingLevel: headingLevel, at: selection)
        self.selection = updatedSelection
    }

    private func insertReference(_ item: AsciiDocReferenceItem) {
        let targetSelection: AsciiDocEditorSelection
        if let selection {
            targetSelection = selection
        } else if let lastIndex = document.blocks.indices.last {
            let key = AsciiDocEditorFieldKey(blockIndex: lastIndex, path: "text")
            let length = (document.text(for: key) as NSString?)?.length ?? 0
            targetSelection = AsciiDocEditorSelection(field: key, range: NSRange(location: length, length: 0))
        } else {
            targetSelection = document.insertBlock(kind: .paragraph, after: nil)
        }
        self.selection = document.insertInlineReference(
            macroName: item.categoryID,
            target: item.target,
            label: item.label,
            at: targetSelection
        )
    }
}

/// Compatibility name retained for the existing product and demo app.
public struct AsciiDocBlockEditor: View {
    @Binding private var document: AsciiDocEditorDocument
    private let imageHooks: AsciiDocImageStoreHooks
    private let referenceHooks: AsciiDocReferenceHooks

    public init(
        document: Binding<AsciiDocEditorDocument>,
        imageHooks: AsciiDocImageStoreHooks = .init(),
        referenceHooks: AsciiDocReferenceHooks = .init()
    ) {
        _document = document
        self.imageHooks = imageHooks
        self.referenceHooks = referenceHooks
    }

    public var body: some View {
        AsciiDocEditorView(document: $document, imageHooks: imageHooks, referenceHooks: referenceHooks)
    }
}

private struct DocumentPropertiesSheet: View {
    private enum PropertiesTab: String, CaseIterable, Identifiable {
        case attributes = "Attributes"
        case revisions = "Versions & Changelog"
        case authors = "Authors"

        var id: Self { self }
    }

    @Binding var document: AsciiDocEditorDocument
    let onClose: () -> Void

    @State private var selectedTab: PropertiesTab = .attributes
    @State private var newAttrKey = ""
    @State private var newAttrValue = ""
    @State private var newRevNumber = ""
    @State private var newRevDate = ""
    @State private var newRevRemark = ""
    @State private var newAuthorName = ""
    @State private var newAuthorEmail = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Document Properties")
                    .font(.headline)
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(.borderedProminent)
            }

            Picker("Section", selection: $selectedTab) {
                ForEach(PropertiesTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch selectedTab {
                case .attributes:
                    attributesTab
                case .revisions:
                    revisionsTab
                case .authors:
                    authorsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 400)
    }

    private var customAttributes: [(key: String, value: String)] {
        document.documentAttributes.filter { !AsciiDocEditorDocument.isAutomaticAttribute($0.key) }
    }

    private var automaticAttributes: [(key: String, value: String)] {
        document.documentAttributes.filter { AsciiDocEditorDocument.isAutomaticAttribute($0.key) }
    }

    private var attributesTab: some View {
        let trimmedNewKey = newAttrKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAutomaticNewKey = !trimmedNewKey.isEmpty && AsciiDocEditorDocument.isAutomaticAttribute(trimmedNewKey)

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    TextField("Attribute key", text: $newAttrKey)
                        .textFieldStyle(.roundedBorder)
                    TextField("Value", text: $newAttrValue)
                        .textFieldStyle(.roundedBorder)
                    Button("Add") {
                        document.setAttribute(newAttrKey, value: newAttrValue)
                        newAttrKey = ""
                        newAttrValue = ""
                    }
                    .disabled(trimmedNewKey.isEmpty || isAutomaticNewKey)
                }
                if isAutomaticNewKey {
                    Text("`:\(trimmedNewKey):` is an automatic document attribute and cannot be manually overridden here.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            List {
                Section("Custom Attributes") {
                    if customAttributes.isEmpty {
                        Text("No custom attributes yet.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(customAttributes, id: \.key) { item in
                            EditableAttributeRow(
                                key: item.key,
                                value: item.value,
                                onUpdate: { newKey, newValue in
                                    document.renameAttribute(from: item.key, to: newKey, value: newValue)
                                },
                                onDelete: {
                                    document.removeAttribute(item.key)
                                }
                            )
                        }
                    }
                }

                if !automaticAttributes.isEmpty {
                    Section("Automatic Document Attributes") {
                        ForEach(automaticAttributes, id: \.key) { item in
                            HStack(spacing: 8) {
                                Image(systemName: "lock.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(":\(item.key):")
                                    .font(.system(.caption, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(minWidth: 120, alignment: .leading)
                                Text(item.value.isEmpty ? "(flag)" : item.value)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                Spacer()
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var revisionsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Version (e.g. 1.0)", text: $newRevNumber)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField("Date (e.g. 2026-11-28)", text: $newRevDate)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                TextField("Changelog remark", text: $newRevRemark)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    document.addRevision(number: newRevNumber, date: newRevDate, remark: newRevRemark)
                    newRevNumber = ""
                    newRevDate = ""
                    newRevRemark = ""
                }
                .disabled(newRevNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && newRevRemark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            List {
                if document.revisions.isEmpty {
                    Text("No versions or changelog entries yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(document.revisions.enumerated()), id: \.offset) { index, rev in
                        HStack(spacing: 8) {
                            TextField(
                                "Version",
                                text: Binding(
                                    get: { rev.number ?? "" },
                                    set: { document.updateRevision(at: index, number: $0, date: rev.date ?? "", remark: rev.remark ?? "") }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 85)

                            TextField(
                                "Date",
                                text: Binding(
                                    get: { rev.date ?? "" },
                                    set: { document.updateRevision(at: index, number: rev.number ?? "", date: $0, remark: rev.remark ?? "") }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 115)

                            TextField(
                                "Changelog remark",
                                text: Binding(
                                    get: { rev.remark ?? "" },
                                    set: { document.updateRevision(at: index, number: rev.number ?? "", date: rev.date ?? "", remark: $0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)

                            Button(role: .destructive) {
                                document.removeRevision(at: index)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }

    private var authorsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Full name", text: $newAuthorName)
                    .textFieldStyle(.roundedBorder)
                TextField("Email (optional)", text: $newAuthorEmail)
                    .textFieldStyle(.roundedBorder)
                Button("Add") {
                    document.addAuthor(fullname: newAuthorName, email: newAuthorEmail)
                    newAuthorName = ""
                    newAuthorEmail = ""
                }
                .disabled(newAuthorName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            List {
                if document.authors.isEmpty {
                    Text("No authors yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(document.authors.enumerated()), id: \.offset) { index, author in
                        HStack(spacing: 8) {
                            TextField(
                                "Full name",
                                text: Binding(
                                    get: { author.fullname ?? "" },
                                    set: { document.updateAuthor(at: index, fullname: $0, email: author.address) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)

                            TextField(
                                "Email",
                                text: Binding(
                                    get: { author.address ?? "" },
                                    set: { document.updateAuthor(at: index, fullname: author.fullname ?? "", email: $0) }
                                )
                            )
                            .textFieldStyle(.roundedBorder)

                            Button(role: .destructive) {
                                document.removeAuthor(at: index)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .padding(.top, 8)
    }
}

private struct EditableAttributeRow: View {
    let key: String
    let value: String
    let onUpdate: (String, String) -> Void
    let onDelete: () -> Void

    @State private var draftKey: String
    @State private var draftValue: String
    @FocusState private var isKeyFocused: Bool

    init(key: String, value: String, onUpdate: @escaping (String, String) -> Void, onDelete: @escaping () -> Void) {
        self.key = key
        self.value = value
        self.onUpdate = onUpdate
        self.onDelete = onDelete
        self._draftKey = State(initialValue: key)
        self._draftValue = State(initialValue: value)
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("Key", text: $draftKey)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
                .focused($isKeyFocused)
                .onSubmit(commitKeyChange)
                .onChange(of: isKeyFocused) { _, focused in
                    if !focused { commitKeyChange() }
                }

            TextField("Value (empty for flag)", text: $draftValue)
                .textFieldStyle(.roundedBorder)
                .onChange(of: draftValue) { _, updated in
                    if updated != value {
                        onUpdate(key, updated)
                    }
                }

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .onChange(of: key) { _, newValue in
            if draftKey != newValue { draftKey = newValue }
        }
        .onChange(of: value) { _, newValue in
            if draftValue != newValue { draftValue = newValue }
        }
    }

    private func commitKeyChange() {
        let trimmed = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !AsciiDocEditorDocument.isAutomaticAttribute(trimmed) else {
            draftKey = key
            return
        }
        if trimmed != key {
            onUpdate(trimmed, draftValue)
        }
    }
}

private struct ReferencePickerSheet: View {
    let referenceHooks: AsciiDocReferenceHooks
    let onSelect: (AsciiDocReferenceItem) -> Void
    let onCancel: () -> Void

    @State private var selectedCategoryID: String? = nil
    @State private var searchQuery = ""

    private var filteredItems: [AsciiDocReferenceItem] {
        referenceHooks.searchReferences?(selectedCategoryID, searchQuery) ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Insert Internal Reference")
                    .font(.headline)
                Spacer()
                Button("Cancel", action: onCancel)
            }

            HStack(spacing: 6) {
                categoryFilterButton(title: "All", systemImage: "square.grid.2x2", id: nil, tint: .accent)
                ForEach(referenceHooks.categories) { category in
                    categoryFilterButton(
                        title: category.displayName,
                        systemImage: category.systemImage,
                        id: category.id,
                        tint: category.tint
                    )
                }
            }

            TextField("Search by name, title, or identifier…", text: $searchQuery)
                .textFieldStyle(.roundedBorder)

            List {
                if filteredItems.isEmpty {
                    Text("No matching items.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredItems) { item in
                        let category = referenceHooks.category(for: item.categoryID)
                        Button {
                            onSelect(item)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: category?.systemImage ?? "link")
                                    .foregroundStyle(color(for: category?.tint ?? .accent))
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if let subtitle = item.subtitle, !subtitle.isEmpty {
                                        Text(subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let category {
                                    Text(category.displayName)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(color(for: category.tint).opacity(0.14), in: Capsule())
                                        .foregroundStyle(color(for: category.tint))
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 420)
    }

    private func categoryFilterButton(
        title: String,
        systemImage: String,
        id: String?,
        tint: AsciiDocReferenceTint
    ) -> some View {
        let isSelected = selectedCategoryID == id
        let chipColor = color(for: tint)
        return Button {
            selectedCategoryID = id
        } label: {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    isSelected ? chipColor.opacity(0.18) : Color.secondary.opacity(0.08),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? chipColor : .primary)
        }
        .buttonStyle(.plain)
    }

    private func color(for tint: AsciiDocReferenceTint) -> Color {
        switch tint {
        case .accent: .accentColor
        case .blue: .blue
        case .purple: .purple
        case .green: .green
        case .orange: .orange
        case .teal: .teal
        }
    }
}

#if os(macOS)
import AppKit

private struct PlatformSemanticTextView: NSViewRepresentable {
    @Binding var document: AsciiDocEditorDocument
    @Binding var selection: AsciiDocEditorSelection?
    let imageHooks: AsciiDocImageStoreHooks
    let referenceHooks: AsciiDocReferenceHooks

    func makeNSView(context: Context) -> NSScrollView {
        let textView = AsciiDocNSTextEditorView(textKit2Frame: .zero)
        textView.imageHooks = imageHooks
        textView.referenceHooks = referenceHooks
        textView.editorDocument = document
        textView.onDocumentChange = { updated in
            document = updated
        }
        textView.onSelectionChange = { selection = $0 }

        let scrollView = NSScrollView()
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? AsciiDocNSTextEditorView else { return }
        textView.imageHooks = imageHooks
        textView.referenceHooks = referenceHooks
        textView.onDocumentChange = { updated in
            document = updated
        }
        textView.onSelectionChange = { selection = $0 }
        if textView.editorDocument != document {
            textView.editorDocument = document
            if let selection {
                textView.applySelection(selection)
            }
        }
    }
}

#elseif canImport(UIKit)
import UIKit

private struct PlatformSemanticTextView: UIViewRepresentable {
    @Binding var document: AsciiDocEditorDocument
    @Binding var selection: AsciiDocEditorSelection?
    let imageHooks: AsciiDocImageStoreHooks
    let referenceHooks: AsciiDocReferenceHooks

    func makeUIView(context: Context) -> AsciiDocUITextEditorView {
        let textView = AsciiDocUITextEditorView(textKit2Frame: .zero)
        textView.imageHooks = imageHooks
        textView.referenceHooks = referenceHooks
        textView.editorDocument = document
        textView.onDocumentChange = { updated in
            document = updated
        }
        textView.onSelectionChange = { selection = $0 }
        return textView
    }

    func updateUIView(_ textView: AsciiDocUITextEditorView, context: Context) {
        textView.imageHooks = imageHooks
        textView.referenceHooks = referenceHooks
        textView.onDocumentChange = { updated in
            document = updated
        }
        textView.onSelectionChange = { selection = $0 }
        if textView.editorDocument != document {
            textView.editorDocument = document
            if let selection {
                textView.applySelection(selection)
            }
        }
    }
}
#endif
#endif
