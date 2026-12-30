import Testing
@testable import AsaCore

@Suite struct SpreadsTests {
    @Test func pairsThePagesAfterTheCover() {
        #expect(Spreads.make(count: 6, wide: { _ in false }, shift: false) == [[0], [1, 2], [3, 4], [5]])
        #expect(Spreads.make(count: 6, wide: { _ in false }, shift: true) == [[0, 1], [2, 3], [4, 5]])
        #expect(Spreads.make(count: 0, wide: { _ in false }, shift: false).isEmpty)
        #expect(Spreads.make(count: 1, wide: { _ in false }, shift: true) == [[0]])
    }

    @Test func movesThePairsAfterAWidePageAtTheStart() {
        #expect(Spreads.make(count: 6, wide: { $0 == 1 }, shift: false) == [[0], [1], [2, 3], [4, 5]])
        #expect(Spreads.make(count: 6, wide: { $0 == 1 }, shift: true) == [[0], [1], [2], [3, 4], [5]])
        #expect(Spreads.make(count: 5, wide: { $0 == 0 }, shift: true) == [[0], [1], [2, 3], [4]])
    }

    @Test func keepsAWidePageAlone() {
        // The page 3 is two pages in one image.
        let spreads = Spreads.make(count: 7, wide: { $0 == 3 }, shift: false)
        #expect(spreads == [[0], [1, 2], [3], [4, 5], [6]])
        #expect(Spreads.index(of: 5, in: spreads) == 3)
        #expect(Spreads.index(of: 3, in: spreads) == 2)
        #expect(Spreads.index(of: 99, in: spreads) == 4)
        #expect(Spreads.index(of: -1, in: spreads) == 0)
    }

    @Test func turnsByOneSpreadAndEndsAtTheLastPage() {
        let spreads = Spreads.make(count: 5, wide: { _ in false }, shift: false)
        #expect(spreads == [[0], [1, 2], [3, 4]])
        #expect(Spreads.turn(from: 0, by: 1, in: spreads) == 1)
        #expect(Spreads.turn(from: 2, by: 1, in: spreads) == 4, "The last spread stands at its last page.")
        #expect(Spreads.turn(from: 4, by: -1, in: spreads) == 1)
        #expect(Spreads.turn(from: 0, by: -1, in: spreads) == 0)
        // The device turned while page 4 of 5 showed alone. The last page shows now, and a turn goes past it.
        #expect(Spreads.turn(from: 3, by: 1, in: spreads) == 4)
        #expect(Spreads.turn(from: 0, by: 1, in: []) == 0)
    }
}
