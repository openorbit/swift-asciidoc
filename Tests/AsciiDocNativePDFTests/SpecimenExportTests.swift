import Foundation
import Testing

@Suite("Native PDF regression artifacts")
struct SpecimenExportTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NATIVE_PDF_ARTIFACTS"] != nil))
    func exportRegressionArtifacts() throws {
        let path = try #require(ProcessInfo.processInfo.environment["NATIVE_PDF_ARTIFACTS"])
        let probes = try NativePDFTestFixtures.export(outputDirectory: URL(fileURLWithPath: path, isDirectory: true))
        #expect(probes.allSatisfy { abs($0.widthDiscrepancy) <= 0.02 })
        #expect(probes.flatMap(\.glyphs).contains { $0.clusterText.unicodeScalars.count > 1 })
    }
}
