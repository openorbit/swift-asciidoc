import AsciiDocCore
@testable import AsciiDocNativePDF

func makeBlocks(_ source: String) throws -> [FlowBlock] {
    try SemanticFlow.blocks(from: AdocParser().parse(text: source, xadOptions: .init(enabled: true)))
}
