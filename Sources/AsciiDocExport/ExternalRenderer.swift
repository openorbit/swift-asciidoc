// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

#if os(macOS) || os(Linux) || os(Windows)
import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Subprocess

public enum PDFEngine: String, CaseIterable, Sendable {
    case fop
    case pdflatex
}

public struct ExportResult: Sendable {
    public let output: URL
    /// Present when intermediates were requested. Failed conversions also retain their work directory.
    public let intermediates: URL?
}

public struct ExportError: Error, LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }
}

/// Converts rendered DocBook or LaTeX using installed executables and bundled stylesheets.
/// Tool overrides are executable paths or names, never shell command strings.
public struct ExternalRenderer: Sendable {
    private let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.environment = environment
    }

    public func pdf(
        source: String,
        engine: PDFEngine,
        sourceDirectory: URL,
        output: URL,
        keepIntermediates: Bool = false,
        shellEscape: Bool = false
    ) async throws -> ExportResult {
        let directory = sourceDirectory.standardizedFileURL
        let tools: [String: URL]
        switch engine {
        case .fop:
            tools = ["xsltproc": try tool("XSLTPROC_CMD", candidates: ["xsltproc"]),
                     "fop": try tool("FOP_CMD", candidates: ["fop"])]
        case .pdflatex:
            tools = ["pdflatex": try tool("PDFLATEX_CMD", candidates: ["pdflatex"])]
        }
        return try await inWorkspace(output: output, keep: keepIntermediates) { work in
            let generatedPDF = work.appendingPathComponent("document.pdf")
            switch engine {
            case .fop:
                let xml = work.appendingPathComponent("document.xml")
                try absoluteDocBookImages(source, relativeTo: directory).write(to: xml, atomically: true, encoding: .utf8)
                let fo = work.appendingPathComponent("document.fo")
                let stylesheet = try Self.stylesheet("docbook-xsl-ns-1.79.2/fo/docbook.xsl")
                let images = try Self.stylesheet("docbook-xsl-ns-1.79.2/images")
                try await execute(tools["xsltproc"]!, arguments: [
                    "--nonet", "--stringparam", "fop1.extensions", "1",
                    "--stringparam", "callout.graphics.path", images.appendingPathComponent("callouts", isDirectory: true).absoluteString,
                    "--stringparam", "admon.graphics.path", images.appendingPathComponent("", isDirectory: true).absoluteString,
                    "--output", fo.path, stylesheet.path, xml.path
                ], directory: directory)
                try await execute(tools["fop"]!, arguments: ["-fo", fo.path, "-pdf", generatedPDF.path], directory: directory)
            case .pdflatex:
                let tex = work.appendingPathComponent("document.tex")
                try source.write(to: tex, atomically: true, encoding: .utf8)
                let arguments = [shellEscape ? "-shell-escape" : "-no-shell-escape",
                                 "-interaction=nonstopmode", "-halt-on-error", "-file-line-error",
                                 "-output-directory", work.path, tex.path]
                // Run from the source directory so relative images and includes still resolve.
                for _ in 0..<2 {
                    try await execute(tools["pdflatex"]!, arguments: arguments, directory: directory)
                }
            }
            guard FileManager.default.fileExists(atPath: generatedPDF.path) else {
                throw ExportError(message: "\(engine.rawValue) completed without producing a PDF.")
            }
            return generatedPDF
        }
    }

    public func html(
        docbook: String,
        sourceDirectory: URL,
        output: URL,
        keepIntermediates: Bool = false
    ) async throws -> ExportResult {
        let saxon = try saxonCommand()
        let assetsName = "asciidoc-xsltng-2.7.1"
        return try await inWorkspace(output: output, keep: keepIntermediates) { work in
            let xml = work.appendingPathComponent("document.xml")
            try absoluteDocBookImages(docbook, relativeTo: sourceDirectory, outputBase: output).write(to: xml, atomically: true, encoding: .utf8)
            let html = work.appendingPathComponent("document.html")
            let stylesheet = try Self.stylesheet("xsltng-html.xsl")
            try await execute(saxon.executable, arguments: saxon.arguments + [
                "-s:\(xml.path)", "-xsl:\(stylesheet.path)", "-o:\(html.path)"
            ], directory: sourceDirectory)
            guard FileManager.default.fileExists(atPath: html.path) else {
                throw ExportError(message: "Saxon completed without producing HTML.")
            }
            let assets = try Self.stylesheet("docbook-xsltng-2.7.1/resources")
            let destination = output.deletingLastPathComponent().appendingPathComponent(assetsName)
            if !FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.copyItem(at: assets, to: destination)
            }
            let notices = try Self.stylesheet("THIRD-PARTY-NOTICES.txt")
            try Data(contentsOf: notices).write(
                to: destination.appendingPathComponent("THIRD-PARTY-NOTICES.txt"), options: .atomic)
            return html
        }
    }

    static func stylesheet(_ relativePath: String) throws -> URL {
        guard let root = Bundle.module.url(forResource: "Stylesheets", withExtension: nil) else {
            throw ExportError(message: "Bundled DocBook stylesheets are missing. Install the package resource bundle alongside the executable.")
        }
        let url = root.appendingPathComponent(relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ExportError(message: "Bundled stylesheet resource is missing: \(relativePath)")
        }
        return url
    }

    private func inWorkspace(
        output: URL,
        keep: Bool,
        convert: (URL) async throws -> URL
    ) async throws -> ExportResult {
        let output = output.standardizedFileURL
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("asciidoc-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        do {
            let generated = try await convert(work)
            // Only replace the requested output after every conversion step has succeeded.
            let data = try Data(contentsOf: generated)
            guard !data.isEmpty else {
                throw ExportError(message: "The conversion tool produced an empty output file.")
            }
            try data.write(to: output, options: .atomic)
            if !keep { try? FileManager.default.removeItem(at: work) }
            return ExportResult(output: output, intermediates: keep ? work : nil)
        } catch {
            throw ExportError(message: "\(error.localizedDescription)\nIntermediate files retained at \(work.path)")
        }
    }

    private func execute(_ executable: URL, arguments: [String], directory: URL) async throws {
        do {
            let result = try await Subprocess.run(
                .path(.init(executable.path)),
                arguments: .init(arguments),
                environment: .custom(Dictionary(uniqueKeysWithValues: environment.map { (.init(stringLiteral: $0.key), $0.value) })),
                workingDirectory: .init(directory.path),
                output: .string(limit: 4 * 1024 * 1024),
                error: .string(limit: 4 * 1024 * 1024)
            )
            guard result.terminationStatus.isSuccess else {
                throw ExportError(message: "\(executable.lastPathComponent) failed (\(result.terminationStatus)).\n\(result.standardError)\n\(result.standardOutput)")
            }
            if !result.standardError.isEmpty {
                FileHandle.standardError.write(Data(result.standardError.utf8))
            }
        } catch let error as ExportError {
            throw error
        } catch {
            throw ExportError(message: "Could not run \(executable.path): \(error.localizedDescription)")
        }
    }

    private func saxonCommand() throws -> (executable: URL, arguments: [String]) {
        if let command = environment["SAXON_CMD"], !command.isEmpty {
            return (try tool("SAXON_CMD", candidates: []), [])
        }
        if let jar = environment["SAXON_JAR"], !jar.isEmpty {
            guard FileManager.default.fileExists(atPath: jar) else {
                throw ExportError(message: "SAXON_JAR does not exist: \(jar)")
            }
            return (try tool("JAVA_CMD", candidates: ["java"]), ["-jar", URL(fileURLWithPath: jar).path])
        }
        return (try tool("SAXON_CMD", candidates: ["saxon", "saxon-he", "saxon12he", "saxon11he", "saxon10he"]), [])
    }

    private func tool(_ override: String, candidates: [String]) throws -> URL {
        let names = environment[override].flatMap { $0.isEmpty ? nil : [$0] } ?? candidates
        #if os(Windows)
        let separator: Character = ";"
        let extensions = [""] + (environment["PATHEXT"] ?? ".EXE;.COM;.BAT;.CMD").split(separator: ";").map(String.init)
        #else
        let separator: Character = ":"
        let extensions = [""]
        #endif
        let paths = (environment["PATH"] ?? "").split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        for name in names {
            let roots = name.contains("/") || name.contains("\\") ? [""] : paths
            for root in roots {
                for ext in extensions {
                    let url = root.isEmpty ? URL(fileURLWithPath: name + ext)
                        : URL(fileURLWithPath: root).appendingPathComponent(name + ext)
                    var isDirectory: ObjCBool = false
                    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                       !isDirectory.boolValue, FileManager.default.isExecutableFile(atPath: url.path) {
                        return url.standardizedFileURL
                    }
                }
            }
        }
        throw ExportError(message: "Required tool not found: \(names.joined(separator: ", ")). Install it on PATH or set \(override) to its executable path.")
    }

    private func absoluteDocBookImages(_ source: String, relativeTo directory: URL, outputBase: URL? = nil) throws -> String {
        let xml = try XMLDocument(xmlString: source, options: [.nodePreserveAll])
        let baseDirectory = URL(fileURLWithPath: directory.path, isDirectory: true)
        if let outputBase, let root = xml.rootElement() {
            // xslTNG makes image links relative to the document base. Use the final
            // HTML location rather than the temporary XML/HTML workspace.
            root.removeAttribute(forName: "xml:base")
            let base = XMLNode(kind: .attribute)
            base.name = "xml:base"
            base.stringValue = outputBase.standardizedFileURL.absoluteString
            root.addAttribute(base)
        }
        for node in try xml.nodes(forXPath: "//@fileref") {
            guard let value = node.stringValue, !value.isEmpty, URL(string: value)?.scheme == nil else { continue }
            node.stringValue = URL(fileURLWithPath: value, relativeTo: baseDirectory).standardizedFileURL.absoluteString
        }
        return xml.xmlString
    }
}
#endif
