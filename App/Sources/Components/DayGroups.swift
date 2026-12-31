import Foundation

extension Sequence {
    /// The elements in groups of one day each, in their order. The elements must have the order of their dates.
    func byDay(_ date: (Element) -> Date) -> [(day: Date, items: [Element])] {
        var groups: [(day: Date, items: [Element])] = []
        for element in self {
            let day = Calendar.current.startOfDay(for: date(element))
            if groups.last?.day == day { groups[groups.count - 1].items.append(element) } else { groups.append((day, [element])) }
        }
        return groups
    }
}
