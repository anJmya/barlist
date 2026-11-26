import Testing
@testable import BarlistKit

/// S-031: type-select in the tree.
struct TypeSelectTests {
    let titles = ["Входящие", "Работа", "Ремонт", "Ёлка", "купить хлеб", "Купить молоко"]

    @Test func letterGoesToTheFirstMatchBelowTheSelection() {
        var select = TypeSelect()
        #expect(select.type("р", at: 10, titles: titles, selected: nil) == 1)
        var other = TypeSelect()
        #expect(other.type("к", at: 10, titles: titles, selected: 0) == 4)
    }

    @Test func lettersWithinASecondBuildOnePrefix() {
        var select = TypeSelect()
        #expect(select.type("р", at: 10, titles: titles, selected: 0) == 1)
        #expect(select.type("е", at: 10.5, titles: titles, selected: 1) == 2)
        #expect(select.prefix == "ре")
    }

    @Test func theSameLetterAfterAPauseGoesToTheNextMatchAndWraps() {
        var select = TypeSelect()
        #expect(select.type("к", at: 10, titles: titles, selected: 0) == 4)
        #expect(select.type("к", at: 12, titles: titles, selected: 4) == 5)
        #expect(select.type("к", at: 14, titles: titles, selected: 5) == 4)
    }

    @Test func caseAndYoAreIgnored() {
        var select = TypeSelect()
        #expect(select.type("Е", at: 10, titles: titles, selected: 0) == 3)
        var upper = TypeSelect()
        #expect(upper.type("КУПИТЬ М", at: 10, titles: titles, selected: 0) == 5)
    }

    @Test func noMatchSelectsNothingAndBlankIsIgnored() {
        var select = TypeSelect()
        #expect(select.type("я", at: 10, titles: titles, selected: 2) == nil)
        var blank = TypeSelect()
        #expect(blank.type(" ", at: 10, titles: titles, selected: 2) == nil)
        #expect(blank.type("р", at: 10, titles: [], selected: nil) == nil)
    }
}
