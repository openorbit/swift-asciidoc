import Foundation
import Testing
@testable import AsciiDocCore

@Suite("XAD JSON scalar identity")
struct XADScalarTypeTests {
    @Test
    func zeroAndOneRemainNumbersBesideActualBooleans() throws {
        let source = "= Types\n:values: {zero:0,one:1,no:false,yes:true,nested:[0,1,false,true]}\n\nBody."
        let document = AdocParser().parse(text: source, xadOptions: .init(enabled: true))
        guard case .dictionary(let values) = try #require(document.typedAttributes["values"]) else {
            Issue.record("Expected typed dictionary"); return
        }
        #expect(values["zero"] == .number(0))
        #expect(values["one"] == .number(1))
        #expect(values["no"] == .bool(false))
        #expect(values["yes"] == .bool(true))
        #expect(values["nested"] == .array([.number(0), .number(1), .bool(false), .bool(true)]))
    }

    @Test
    func bridgedScalarsPreserveTheirTypes() {
        #expect(XADAttributeValue.fromJSON(NSNumber(value: 1)) == .number(1))
        #expect(XADAttributeValue.fromJSON(NSNumber(value: true)) == .bool(true))
        #expect(XADAttributeValue.fromJSON(1.5) == .number(1.5))
        #expect(XADAttributeValue.fromJSON("1") == .string("1"))
    }
}
