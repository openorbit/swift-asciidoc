// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

public enum CSLCitationDiagnostic: Sendable, Equatable {
    /// The complete citation cluster has no printed text.
    case noPrintedForm
}

public enum CSLBibliographyDiagnostic: Sendable, Equatable {
    /// A numbered style reserved a slot but produced no label or body text.
    case noPrintedForm(citationNumber: Int)
}

enum CSLDiagnosticRendering {
    static let noPrintedForm = "[CSL STYLE ERROR: reference with no printed form.]"
    static func diagnostic(_ nodes: [AdocInline]) -> CSLCitationDiagnostic? {
        nodes.plainText().isEmpty ? .noPrintedForm : nil
    }
    static func citation(_ nodes: [AdocInline]) -> [AdocInline] {
        diagnostic(nodes) == nil ? nodes : [.text(noPrintedForm,span:nil)]
    }
}
