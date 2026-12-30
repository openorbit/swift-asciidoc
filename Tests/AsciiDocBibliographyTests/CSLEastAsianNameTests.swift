// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL East Asian name order")
struct CSLEastAsianNameTests {
    func item(_ family: String, _ given: String) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["family":.string(family),"given":.string(given)])])])
    }
    func nodes(_ family: String, _ given: String, options: String = "", parts: String = "") throws -> [AdocInline] {
        let rule = "<names variable=\"author\"><name \(options)>\(parts)</name></names>"
        return try CSLTests().style(rule,bibliography:rule).format(items:[item(family,given)],citations:[.init(items:[.init(id:"a")])],linkCitations:false).bibliography[0].body
    }
    @Test(arguments:[("我妻","栄"),("山田","たろう"),("山田","タロウ"),("김","민수"),("毛","泽东")])
    func nativeScriptsKeepFamilyFirstWithoutInitialization(_ example: (String,String)) throws {
        #expect(try nodes(example.0,example.1,options:#"initialize-with=". " name-as-sort-order="all" sort-separator=" / ""#).plainText() == example.0+example.1)
        #expect(try nodes(example.0,example.1,options:#"form="short""#).plainText() == example.0)
    }
    @Test func formattingAndAffixesRemainWithTheirOwnPart() throws {
        let parts = #"<name-part name="family" font-weight="bold" prefix="[" suffix="]"/><name-part name="given" font-style="italic"/>"#
        let result = try nodes("我妻","栄",parts:parts)
        #expect(HtmlInlineRenderer().render(result,context:.init()) == "[<strong>我妻</strong>]<em>栄</em>")
        #expect(DocBookInlineRenderer().render(result,context:.init()).contains("我妻"))
        #expect(LatexInlineRenderer().render(result,context:.init()) == #"[\textbf{我妻}]\textit{栄}"#)
        let runs = try SemanticFlow.runs(result,style:.regular)
        #expect(runs.contains { $0.text == "我妻" && $0.style == .bold })
        #expect(runs.contains { $0.text == "栄" && $0.style == .italic })
    }
    @Test func sortingUsesFullGivenNamesAndLeavesTheSourceUntouched() throws {
        let source = try item("山田","たろう"), original = source.fields
        let person = try #require(source["author"]?.array?.first?.object)
        #expect(CSLNameParts.sortKey(person,demotion:"display-and-sort",initializeWith:". ") == ["山田","","たろう",""])
        #expect(CSLNameParts.sortKey(person,demotion:"never",short:true) == ["山田","","",""])
        _ = try nodes("山田","たろう")
        #expect(source.fields == original)
    }
    @Test(arguments:[("Mao","Zedong"),("山田","Taro"),("Smith","太郎"),("Иванов","Иван"),("Παππάς","Νίκος")])
    func otherScriptsAndMixedNamesKeepTheirExistingRules(_ example: (String,String)) throws {
        #expect(try nodes(example.0,example.1).plainText() == example.1+" "+example.0)
        #expect(try nodes(example.0,example.1,options:#"name-as-sort-order="all""#).plainText() == example.0+", "+example.1)
    }
    @Test func particlesSuffixesAndLiteralNamesAreNotDiscardedOrReinterpreted() throws {
        for field in ["suffix","dropping-particle","non-dropping-particle","literal"] {
            let person: [String:CSLValue] = ["family":.string("山田"),"given":.string("太郎"),field:.string("extra")]
            #expect(!CSLNameParts.familyFirst(person))
        }
        #expect(!CSLNameParts.familyFirst(["family":.string("  "),"given":.string("太郎")]))
        #expect(try nodes("<b>山田</b>","太郎").plainText() == "山田太郎")
    }
}
