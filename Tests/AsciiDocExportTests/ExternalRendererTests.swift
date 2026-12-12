import Foundation
import XCTest
@testable import AsciiDocExport

#if os(macOS) || os(Linux)
final class ExternalRendererTests: XCTestCase {
    private let docbook = "<article xmlns=\"http://docbook.org/ns/docbook\"><title>Test</title><para>Hello</para></article>"

    private func fixture() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("asciidoc export tests \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func executable(in root: URL, name: String, script: String) throws -> String {
        let url = root.appendingPathComponent(name)
        try ("#!/bin/sh\nset -eu\n" + script).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    func testMissingToolReportsInstallationHintWithoutReplacingOutput() async throws {
        let root = try fixture()
        let output = root.appendingPathComponent("existing.pdf")
        try Data("original".utf8).write(to: output)
        do {
            _ = try await ExternalRenderer(environment: ["PATH": ""]).pdf(
                source: "", engine: .pdflatex, sourceDirectory: root, output: output)
            XCTFail("Expected missing-tool error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("PDFLATEX_CMD"))
            XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "original")
        }
    }

    func testPDFLatexRunsTwiceWithSourceWorkingDirectoryAndLiteralPaths() async throws {
        let root = try fixture()
        let tool = try executable(in: root, name: "fake latex", script: #"""
        printf '%s\n' "$PWD" "$@" >> "$TRACE"
        while [ "$1" != "-output-directory" ]; do shift; done
        printf 'converted' > "$2/document.pdf"
        """#)
        let trace = root.appendingPathComponent("trace")
        let result = try await ExternalRenderer(environment: ["PDFLATEX_CMD": tool, "TRACE": trace.path]).pdf(
            source: "test", engine: .pdflatex, sourceDirectory: root,
            output: root.appendingPathComponent("out with spaces/result.pdf"), keepIntermediates: true)
        defer { if let work = result.intermediates { try? FileManager.default.removeItem(at: work) } }
        let calls = try String(contentsOf: trace, encoding: .utf8)
        XCTAssertEqual(calls.components(separatedBy: "-no-shell-escape").count - 1, 2)
        XCTAssertEqual(calls.components(separatedBy: root.path + "\n").count - 1, 2)
        XCTAssertEqual(try String(contentsOf: result.output, encoding: .utf8), "converted")
        XCTAssertNotNil(result.intermediates)
    }

    func testNonzeroExitReportsStderrAndRetainsIntermediates() async throws {
        let root = try fixture()
        let tool = try executable(in: root, name: "broken latex", script: "echo 'missing TeX package' >&2\nexit 9\n")
        let output = root.appendingPathComponent("existing.pdf")
        try Data("original".utf8).write(to: output)
        do {
            _ = try await ExternalRenderer(environment: ["PDFLATEX_CMD": tool]).pdf(
                source: "test", engine: .pdflatex, sourceDirectory: root, output: output)
            XCTFail("Expected conversion failure")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("missing TeX package"))
            XCTAssertTrue(message.contains("9"))
            let path = try XCTUnwrap(message.components(separatedBy: "Intermediate files retained at ").last)
            defer { try? FileManager.default.removeItem(atPath: path) }
            XCTAssertTrue(FileManager.default.fileExists(atPath: path + "/document.tex"))
            XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "original")
        }
    }

    func testSuccessfulExitWithoutOutputIsAnError() async throws {
        let root = try fixture()
        let tool = try executable(in: root, name: "empty latex", script: "exit 0\n")
        do {
            _ = try await ExternalRenderer(environment: ["PDFLATEX_CMD": tool]).pdf(
                source: "test", engine: .pdflatex, sourceDirectory: root, output: root.appendingPathComponent("out.pdf"))
            XCTFail("Expected missing-output error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("without producing a PDF"))
            if let path = error.localizedDescription.components(separatedBy: "Intermediate files retained at ").last {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
    }

    func testEmptyOutputDoesNotReplaceExistingOutput() async throws {
        let root = try fixture()
        let tool = try executable(in: root, name: "empty output latex", script: #"""
        while [ "$1" != "-output-directory" ]; do shift; done
        : > "$2/document.pdf"
        """#)
        let output = root.appendingPathComponent("existing.pdf")
        try Data("original".utf8).write(to: output)
        do {
            _ = try await ExternalRenderer(environment: ["PDFLATEX_CMD": tool]).pdf(
                source: "test", engine: .pdflatex, sourceDirectory: root, output: output)
            XCTFail("Expected empty-output error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("empty output file"))
            XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "original")
            if let path = error.localizedDescription.components(separatedBy: "Intermediate files retained at ").last {
                try? FileManager.default.removeItem(atPath: path)
            }
        }
    }

    func testFOPReceivesAbsoluteImageReferencesAndBundledStylesheet() async throws {
        let root = try fixture()
        let xsltproc = try executable(in: root, name: "fake xsltproc", script: #"""
        printf '%s\n' "$@" > "$TRACE"
        while [ "$1" != "--output" ]; do shift; done
        /bin/cp "$4" "$2"
        """#)
        let fop = try executable(in: root, name: "fake fop", script: #"""
        /bin/cp "$2" "$4"
        """#)
        let xml = "<article><imagedata fileref=\"images/a b.png\"/></article>"
        let trace = root.appendingPathComponent("trace")
        let result = try await ExternalRenderer(environment: ["XSLTPROC_CMD": xsltproc, "FOP_CMD": fop, "TRACE": trace.path]).pdf(
            source: xml, engine: .fop, sourceDirectory: root, output: root.appendingPathComponent("out.pdf"))
        let converted = try String(contentsOf: result.output, encoding: .utf8)
        XCTAssertTrue(converted.contains(root.appendingPathComponent("images/a b.png").absoluteString))
        XCTAssertTrue(try String(contentsOf: trace, encoding: .utf8).contains("docbook-xsl-ns-1.79.2/fo/docbook.xsl"))
        XCTAssertNil(result.intermediates)
    }

    func testSaxonJarFallbackAndBrowserAssetsAreBundled() async throws {
        let root = try fixture()
        let jar = root.appendingPathComponent("Saxon HE.jar")
        try Data().write(to: jar)
        let java = try executable(in: root, name: "fake java", script: #"""
        printf '%s\n' "$@" > "$TRACE"
        for arg in "$@"; do
          case "$arg" in -s:*) /bin/cp "${arg#-s:}" "$TRACE.xml" ;; esac
          case "$arg" in -o:*) printf '<html>converted</html>' > "${arg#-o:}" ;; esac
        done
        """#)
        let trace = root.appendingPathComponent("trace")
        let result = try await ExternalRenderer(environment: ["JAVA_CMD": java, "SAXON_JAR": jar.path, "TRACE": trace.path]).html(
            docbook: docbook, sourceDirectory: root, output: root.appendingPathComponent("out.html"))
        let arguments = try String(contentsOf: trace, encoding: .utf8)
        XCTAssertTrue(arguments.hasPrefix("-jar\n" + jar.path + "\n"))
        XCTAssertTrue(arguments.contains("xsltng-html.xsl"))
        XCTAssertTrue(try String(contentsOfFile: trace.path + ".xml", encoding: .utf8)
            .contains("xml:base=\"" + result.output.absoluteString + "\""))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("asciidoc-xsltng-2.7.1/css/docbook.css").path))
        let notices = try String(contentsOf: root.appendingPathComponent("asciidoc-xsltng-2.7.1/THIRD-PARTY-NOTICES.txt"), encoding: .utf8)
        XCTAssertTrue(notices.contains("BSD 3-Clause License"))
        XCTAssertTrue(notices.contains("Copyright (c) 2012 Lea Verou"))
        XCTAssertEqual(try String(contentsOf: result.output, encoding: .utf8), "<html>converted</html>")
    }

    func testBundledFOImportsResolveLocally() throws {
        let entry = try ExternalRenderer.stylesheet("docbook-xsl-ns-1.79.2/fo/docbook.xsl")
        let expression = try NSRegularExpression(pattern: #"<xsl:(?:include|import)\s+href=["']([^"']+)["']"#)
        var pending = [entry]
        var visited = Set<URL>()
        while let file = pending.popLast() {
            guard visited.insert(file).inserted else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let range = try XCTUnwrap(Range(match.range(at: 1), in: text))
                let child = URL(fileURLWithPath: String(text[range]), relativeTo: file.deletingLastPathComponent()).standardizedFileURL
                XCTAssertTrue(FileManager.default.fileExists(atPath: child.path), "Missing import: \(child.path)")
                pending.append(child)
            }
        }
        XCTAssertGreaterThan(visited.count, 30)
    }
}
#endif
