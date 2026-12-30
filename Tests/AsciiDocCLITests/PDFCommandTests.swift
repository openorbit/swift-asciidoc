import ArgumentParser
import Foundation
import Testing
@testable import asciidoc_swift

@Suite("PDF command")
struct PDFCommandTests {
    private func inTemporaryDirectory(_ body: (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory)
    }

    @Test
    func nativeEngineUsesSharedAttributesAndAdjacentOutput() async throws {
        try await inTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("document.adoc")
            // Without the locked CLI attribute, the unsupported description list
            // would reach the renderer and fail.
            try """
            = Native CLI

            ifndef::supported[]
            term:: Unsupported description list.
            endif::[]
            ifdef::supported[]
            A supported paragraph.
            endif::[]
            """.write(to: input, atomically: true, encoding: .utf8)
            var command = try PDF.parse(["--engine", "native", "-a", "supported", input.path])
            try await command.run()
            let data = try Data(contentsOf: input.deletingPathExtension().appendingPathExtension("pdf"))
            #expect(data.starts(with: Data("%PDF-".utf8)))
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == ["document.adoc", "document.pdf"])
        }
    }

    @Test(arguments: ["term:: Unsupported description list.",
        "[bibliography]\n* [[[dup]]] First work.\n* [[[dup]]] Second work.",
        "See <<missing>>.\n\n[bibliography]\n* [[[known]]] A work.",
        "= Document\n:csl-files: missing.json\n:csl-style: missing.csl\n\ncite:[a]\n\nbibliography::[]"])
    func renderFailurePreservesExistingOutput(_ source: String) async throws {
        try await inTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("unsupported.adoc")
            let output = directory.appendingPathComponent("existing.pdf")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let original = Data("existing output".utf8)
            try original.write(to: output)
            var command = try PDF.parse(["--engine", "native", "--output", output.path, input.path])
            await #expect(throws: (any Error).self) { try await command.run() }
            #expect(try Data(contentsOf: output) == original)
        }
    }

    @Test
    func samePathAndSymlinkOutputCannotReplaceInput() async throws {
        try await inTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("source.adoc")
            let alias = directory.appendingPathComponent("alias.pdf")
            let original = Data("= Keep the source\n\nBody.".utf8)
            try original.write(to: input)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: input)
            for output in [input, alias] {
                var command = try PDF.parse(["--engine", "native", "--output", output.path, input.path])
                await #expect(throws: (any Error).self) { try await command.run() }
                #expect(try Data(contentsOf: input) == original)
            }
        }
    }

    @Test(arguments: [
        ["--columns", "0"], ["--columns", "9"], ["--column-gap", "nan"],
        ["--notes", "unknown"], ["--notes", "footnotes", "--note-sink", "sink(kind:\"footnote\",scope:\"page\")"],
        ["--chapter-starts", "recto"], ["--body-start", "body", "--chapter-starts", "unknown"],
        ["--keep-intermediates"], ["--shell-escape"], ["--xad-template", "template.adoc"]
    ])
    func invalidNativeOptionsPreserveExistingOutput(_ options: [String]) async throws {
        try await inTemporaryDirectory { directory in
            let input = directory.appendingPathComponent("source.adoc")
            let output = directory.appendingPathComponent("existing.pdf")
            try "= Document\n\n[[body]]\n== Body\n\nA paragraph.".write(to: input, atomically: true, encoding: .utf8)
            let original = Data("existing output".utf8)
            try original.write(to: output)
            var command = try PDF.parse(["--engine", "native", "--output", output.path] + options + [input.path])
            await #expect(throws: ValidationError.self) { try await command.run() }
            #expect(try Data(contentsOf: output) == original)
        }
    }

    @Test
    func nativeLayoutOptionsRequireNativeEngine() async throws {
        var command = try PDF.parse(["--engine", "fop", "--columns", "2"])
        do {
            try await command.run()
            Issue.record("Expected native layout options to be rejected by the FOP engine.")
        } catch let error as ValidationError {
            #expect(error.message == "Native PDF layout options require --engine native.")
        }
    }
}
