import Testing
@testable import AsciiDocCore

@Suite("Math")
struct MathTests {

    @Test
    func block_stem_macro_parses_as_math_block() throws {
        let src = """
    [stem]
    stem::[x^2 + y^2]
    """
        let parser = AdocParser()
        let doc = parser.parse(text: src)

        guard case .math(let math) = doc.blocks.first else { Issue.record("expected math block"); return }
        #expect(math.display == true)
        #expect(math.kind == .latex)
        #expect(math.body == "x^2 + y^2")
    }

    @Test
    func block_asciimath_macro_uses_kind() throws {
        let src = "asciimath::[sqrt(16) = 4]"
        let parser = AdocParser()
        let doc = parser.parse(text: src)

        guard case .math(let math) = doc.blocks.first else { Issue.record("expected math block"); return }
        #expect(math.kind == .asciimath)
        #expect(math.body == "sqrt(16) = 4")
    }
}

@Suite("Delimited math")
struct DelimitedMathTests {
    @Test(arguments: ["stem", "latexmath", "asciimath"])
    func rawFencesPreserveSourceMetadataAndFollowingContent(_ syntax: String) throws {
        let source = """
        [[eq-sample]]
        .A formula
        [\(syntax)]
        ++++
        \\frac{x_1}{y^2}

        = this remains raw
        ++++

        After the equation.
        """
        let document = AdocParser().parse(text: source)
        #expect(document.blocks.count == 2)
        guard case .math(let equation) = try #require(document.blocks.first) else { Issue.record("Expected math"); return }
        #expect(equation.body == "\\frac{x_1}{y^2}\n\n= this remains raw")
        #expect(equation.kind == (syntax == "asciimath" ? .asciimath : .latex))
        #expect(equation.id == "eq-sample")
        #expect(equation.title?.plain == "A formula")
        #expect(equation.span != nil)
        guard case .paragraph(let paragraph) = document.blocks[1] else { Issue.record("Expected following prose"); return }
        #expect(paragraph.text.plain == "After the equation.")
    }

    @Test
    func unterminatedFencesReportAWarning() throws {
        let document = AdocParser().parse(text: "[stem]\n++++\nx^2")
        guard case .math(let equation) = try #require(document.blocks.first) else { Issue.record("Expected math"); return }
        #expect(equation.body == "x^2")
        #expect(document.warnings.contains { $0.message == "Unterminated math block." })
    }
}

@Suite("Math macro brackets")
struct MathMacroBracketTests {
    @Test
    func pairedBracketsRemainInsideTheEquation() throws {
        let text = AdocText(plain: #"stem:[\left[x+1\right]] after"#)
        guard case .math(_, let body, _, _) = try #require(text.inlines.first) else { Issue.record("Expected math"); return }
        #expect(body == #"\left[x+1\right]"#)
        #expect(text.inlines.last == .text(" after",span:nil))
    }

    @Test(arguments:["https://example.com", "link:https://example.com"])
    func linksPreserveNestedMathLabels(_ prefix: String) throws {
        let text = AdocText(plain: prefix + #"[stem:[\frac{a}{b}]]"#)
        let first = try #require(text.inlines.first)
        let nodes: [AdocInline]
        switch first {
        case .link(_,let children,_): nodes = children
        case .inlineMacro(_,_,let body,_): nodes = AdocText(plain:body).inlines
        default: Issue.record("Expected a link"); return
        }
        guard case .math(_,let body,_,_) = try #require(nodes.first) else { Issue.record("Expected math label"); return }
        #expect(body == #"\frac{a}{b}"#)
        #expect(text.inlines.count == 1)
    }
}

@Suite("Math in table cells")
struct TableMathSourceTests {
    @Test
    func psvPreservesCommandsAndOnlyUnescapesSeparatorsAndBackslashes() throws {
        let source = #"""
        |===
        | stem:[\frac{a}{\sqrt{b}}] | A\|B | C\\D | tail\
        |===
        """#
        let document = AdocParser().parse(text:source)
        guard case .table(let table) = try #require(document.blocks.first) else { Issue.record("Expected table"); return }
        #expect(table.rows[0].cells.map(\.text) == [#"stem:[\frac{a}{\sqrt{b}}]"#, "A|B", #"C\D"#, "tail\\"])
    }
}
