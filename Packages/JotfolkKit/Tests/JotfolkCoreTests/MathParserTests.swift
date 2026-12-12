import Testing
@testable import JotfolkCore

struct MathParserTests {
    @Test func fractionsAndPowers() {
        let node = MathParser.parse(#"\frac{a+b}{2}x^2"#)
        #expect(node == .row([
            .fraction(.row([.variable("a"), .symbol("+"), .variable("b")]), .symbol("2")),
            .scripts(base: .variable("x"), sup: .symbol("2"), sub: nil),
        ]))
    }

    @Test func greekRootsAndOperators() {
        #expect(MathParser.parse(#"\sqrt{\pi}"#) == .root(.variable("π"), index: nil))
        #expect(MathParser.parse(#"\sqrt[3]{8}"#) == .root(.symbol("8"), index: .symbol("3")))
        #expect(MathParser.parse(#"a \leq b"#) == .row([.variable("a"), .symbol("≤"), .variable("b")]))
        #expect(MathParser.parse(#"\Delta"#) == .symbol("Δ"))
    }

    @Test func sumsLimitsAndText() {
        #expect(MathParser.parse(#"\sum_{i=1}^{n} i"#) == .row([
            .bigOperator("∑", upper: .variable("n"), lower: .row([.variable("i"), .symbol("="), .symbol("1")])),
            .variable("i"),
        ]))
        #expect(MathParser.parse(#"\lim_{x \to 0}"#) == .bigOperator("lim", upper: nil, lower: .row([.variable("x"), .symbol("→"), .symbol("0")])))
        #expect(MathParser.parse(#"\text{si } x"#) == .row([.text("si "), .variable("x")]))
        #expect(MathParser.parse("3.14") == .symbol("3.14"))
    }

    @Test func fencesAndUnknownCommands() {
        #expect(MathParser.parse(#"\left( x \right)"#) == .fenced(open: "(", close: ")", .variable("x")))
        #expect(MathParser.parse(#"\foo"#) == .text(#"\foo"#))
        // A stray brace or caret never crashes.
        _ = MathParser.parse("}{^_\\")
        _ = MathParser.parse(#"\frac{1"#)
    }
}
