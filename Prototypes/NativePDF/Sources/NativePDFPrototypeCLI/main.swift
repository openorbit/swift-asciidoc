import Foundation
import NativePDFSpecimens

@main
struct PrototypeCommand {
    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.contains("--help") {
            print("Usage: native-pdf-prototype [--columns count] [--column-gap points] [output-directory] [input.adoc]")
            return
        }
        var columns = 1
        var gap = 24.0
        var positional: [String] = []
        var iterator = arguments.makeIterator()
        while let argument = iterator.next() {
            switch argument {
            case "--columns":
                guard let text = iterator.next(), let value = Int(text), (1...8).contains(value) else { throw UsageError.invalidArguments }
                columns = value
            case "--column-gap":
                guard let text = iterator.next(), let value = Double(text), value.isFinite, value >= 0 else { throw UsageError.invalidArguments }
                gap = value
            default:
                guard !argument.hasPrefix("--") else { throw UsageError.invalidArguments }
                positional.append(argument)
            }
        }
        guard positional.count <= 2 else { throw UsageError.invalidArguments }
        let output = URL(fileURLWithPath: positional.first ?? "output/pdf/native-pdf-prototype", isDirectory: true)
        let input = positional.count > 1 ? URL(fileURLWithPath: positional[1]) : nil
        let result = try NativePDFSpike.run(outputDirectory: output, input: input, columns: columns, columnGap: gap)
        print("Pages: \(result.pages)")
        print("Column specimen pages: \(result.columnSpecimenPages)")
        print("List specimen pages: \(result.listSpecimenPages)")
        print("Verbatim specimen pages: \(result.verbatimSpecimenPages)")
        print("Image specimen pages: \(result.imageSpecimenPages)")
        print("Table specimen pages: \(result.tableSpecimenPages)")
        print("Styled specimen pages: \(result.styledSpecimenPages)")
        print("Navigation specimen pages: \(result.navigationSpecimenPages)")
        print("Generated lists specimen pages: \(result.generatedSpecimenPages)")
        print("Footnote specimen pages: \(result.footnoteSpecimenPages) (columns), \(result.singleColumnFootnoteSpecimenPages) (single)")
        print("Note continuation specimen pages: \(result.noteContinuationSpecimenPages)")
        print("Endnote specimen pages: \(result.documentEndnoteSpecimenPages) (document), \(result.sectionEndnoteSpecimenPages) (section)")
        print("XAD note-policy specimen pages: \(result.counterNoteSpecimenPages) (counter), \(result.sinkNoteSpecimenPages) (sink)")
        print("Page-wide footnote specimen pages: \(result.pageFootnoteSpecimenPages)")
        print("Running text specimen pages: \(result.runningSpecimenPages)")
        print("Book specimen pages: \(result.bookSpecimenPages)")
        print("Page-label format specimen pages: \(result.pageLabelSpecimenPages)")
        print("Paragraph typography specimen pages: \(result.paragraphSpecimenPages)")
        print("Caption policy specimen pages: \(result.captionSpecimenPages)")
        print("Probe width mismatches: \(result.widthMismatches)")
        print("Multi-scalar glyph clusters: \(result.multiScalarClusters)")
        print("Output: \(result.outputDirectory.path)")
    }
}

enum UsageError: Error { case invalidArguments }
