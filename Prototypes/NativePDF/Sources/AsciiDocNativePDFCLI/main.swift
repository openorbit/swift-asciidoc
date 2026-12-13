import Foundation
import AsciiDocCore
import AsciiDocNativePDF

@main
struct NativePDFCommand {
    static func main() {
        do { try run() }
        catch {
            let message = "asciidoc-native-pdf: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(message.utf8))
            exit(EXIT_FAILURE)
        }
    }

    static func run() throws {
        var columns = 1
        var gap = 24.0
        var notes: NativePDFNotePlacement?
        var sink: NativePDFNoteSink?
        var bodyStart: String?
        var chapterStarts: NativePDFBookLayout.ChapterStart?
        var positional: [String] = []
        var arguments = CommandLine.arguments.dropFirst().makeIterator()
        while let argument = arguments.next() {
            switch argument {
            case "--help":
                print("Usage: asciidoc-native-pdf [--columns count] [--column-gap points] [--body-start id [--chapter-starts flow|page|recto]] [--notes footnotes|document-endnotes|section-endnotes | --note-sink expression] input.adoc output.pdf")
                return
            case "--columns":
                guard let text = arguments.next(), let value = Int(text), (1...8).contains(value) else { throw UsageError.invalidArguments }
                columns = value
            case "--body-start":
                guard bodyStart == nil, let id = arguments.next(), !id.isEmpty else { throw UsageError.invalidArguments }
                bodyStart = id
            case "--chapter-starts":
                guard chapterStarts == nil, let text = arguments.next(),
                      let value = NativePDFBookLayout.ChapterStart(rawValue: text) else { throw UsageError.invalidArguments }
                chapterStarts = value
            case "--notes":
                guard notes == nil, sink == nil, let text = arguments.next(), let value = NativePDFNotePlacement(rawValue: text) else { throw UsageError.invalidArguments }
                notes = value
            case "--note-sink":
                guard notes == nil, sink == nil, let text = arguments.next() else { throw UsageError.invalidArguments }
                sink = try NativePDFNoteSink(expression: text)
            case "--column-gap":
                guard let text = arguments.next(), let value = Double(text), value.isFinite, value >= 0 else { throw UsageError.invalidArguments }
                gap = value
            default:
                guard !argument.hasPrefix("--") else { throw UsageError.invalidArguments }
                positional.append(argument)
            }
        }
        guard positional.count == 2, chapterStarts == nil || bodyStart != nil else { throw UsageError.invalidArguments }
        let input = URL(fileURLWithPath: positional[0])
        let output = URL(fileURLWithPath: positional[1])
        guard input.standardizedFileURL != output.standardizedFileURL else { throw UsageError.invalidArguments }
        let document = AdocParser().parse(text: try String(contentsOf: input, encoding: .utf8),
            preprocessorOptions: .init(sourceURL: input), xadOptions: .init(enabled: true))
        let book = bodyStart.map { NativePDFBookLayout(bodyStartID: $0, chapterStarts: chapterStarts ?? .page) }
        let result = try NativePDFRenderer(options: .init(columns: columns, columnGap: gap, notePlacement: notes ?? .footnotes, noteSink: sink, bookLayout: book)).render(document, sourceURL: input)
        for warning in result.warnings { FileHandle.standardError.write(Data("asciidoc-native-pdf: warning: \(warning)\n".utf8)) }
        try result.data.write(to: output, options: .atomic)
        print("Rendered \(result.pageCount) page(s) to \(output.path)")
    }
}

enum UsageError: Error, LocalizedError {
    case invalidArguments
    var errorDescription: String? { "Usage: asciidoc-native-pdf [--columns count] [--column-gap points] [--body-start id [--chapter-starts flow|page|recto]] [--notes footnotes|document-endnotes|section-endnotes | --note-sink expression] input.adoc output.pdf (input and output must differ)." }
}
