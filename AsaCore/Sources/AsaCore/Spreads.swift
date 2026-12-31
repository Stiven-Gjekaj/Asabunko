import Foundation

/// The pairs of pages of a reader on a wide screen.
public enum Spreads {
    /// The pages of each spread, in the order of the book. The first page is alone, as the cover of a book is.
    /// A wide page, such as a page of two pages in one image, is alone. With `shift`, each pair moves by one page,
    /// for a book where the scan puts the pairs on the other pages. When a wide page at the start of the book
    /// stops that move, the first page after the wide page is alone, so that the pairs after it move.
    public static func make(count: Int, wide: (Int) -> Bool, shift: Bool) -> [[Int]] {
        guard shift else { return make(count: count, wide: wide, alone: 0) }
        let moved = make(count: count, wide: wide, alone: nil)
        guard moved == make(count: count, wide: wide, alone: 0), let first = (0..<count).first(where: wide) else { return moved }
        return make(count: count, wide: wide, alone: first + 1)
    }

    /// The spreads, with the page `alone` in no pair.
    private static func make(count: Int, wide: (Int) -> Bool, alone: Int?) -> [[Int]] {
        var spreads: [[Int]] = []
        var index = 0
        while index < count {
            if index == alone || wide(index) || index + 1 >= count || wide(index + 1) {
                spreads.append([index])
                index += 1
            } else {
                spreads.append([index, index + 1])
                index += 2
            }
        }
        return spreads
    }

    /// The spread that has the page. A page out of the book gives the nearest spread.
    public static func index(of page: Int, in spreads: [[Int]]) -> Int {
        if let found = spreads.firstIndex(where: { $0.contains(page) }) { return found }
        return page < 0 ? 0 : max(spreads.count - 1, 0)
    }
}
