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
    func json5ScalarsPreserveTypesThroughNestedContainers() throws {
        let raw = """
        {
          // JSON5 syntax remains supported without a Foundation bridge.
          numbers: [0, 1, -1, 0.0, 1.0, 1.5, 1e2, 0x10,],
          flags: [false, true],
          text: ['0', '1', 'true', 'Ångström'],
          nested: {empty: [], object: {}, missing: null},
        }
        """
        let value = try #require(XADAttributeValue.parse(from: raw, xadOptions: .init(enabled: true)))
        #expect(value == .dictionary([
            "numbers": .array([.number(0), .number(1), .number(-1), .number(0), .number(1), .number(1.5), .number(100), .number(16)]),
            "flags": .array([.bool(false), .bool(true)]),
            "text": .array([.string("0"), .string("1"), .string("true"), .string("Ångström")]),
            "nested": .dictionary(["empty": .array([]), "object": .dictionary([:]), "missing": .null])
        ]))
    }

    @Test
    func typedTreeSurvivesItsParsingBuffer() throws {
        var raw = "[0, 1, false, true, {name:'original'}]"
        let value = try #require(XADAttributeValue.parse(from: raw, xadOptions: .init(enabled: true)))
        raw = "replaced buffer"
        #expect(value == .array([.number(0), .number(1), .bool(false), .bool(true), .dictionary(["name": .string("original")])]))
    }

    @Test(arguments: ["{broken", "[0,,1]", "true", "1", "'text'", "{} trailing"])
    func malformedAndNoncontainerInputsRemainUntyped(_ raw: String) {
        #expect(XADAttributeValue.parse(from: raw, xadOptions: .init(enabled: true)) == nil)
    }

    @Test
    func disabledXADDoesNotParseStructuredValues() {
        #expect(XADAttributeValue.parse(from: "{value:1}", xadOptions: .init(enabled: false)) == nil)
    }
}
