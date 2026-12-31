import Foundation
import Testing
@testable import AsaCore

@Suite struct ChapterGroupsTests {
    @Test func findsTheVolumeInTheFormsOfTheSources() {
        #expect(ChapterGroups.volume(of: "Vol. 2 Ch. 10") == "2")
        #expect(ChapterGroups.volume(of: "Volume 03: The Sea") == "3")
        #expect(ChapterGroups.volume(of: "vol 1.5 extra") == "1.5")
        #expect(ChapterGroups.volume(of: "V.4 Chapter 2") == "4")
        #expect(ChapterGroups.volume(of: "Chapter 12: Revolution") == nil)
        #expect(ChapterGroups.volume(of: "Chapter 7") == nil)
    }

    @Test func groupsTheChaptersByVolumeInTheirOrder() {
        let titles = ["Vol. 1 Ch. 1", "Vol. 1 Ch. 2", "Vol. 2 Ch. 3", "Ch. 4", "Vol. 2 Ch. 5"]
        let volumes = ChapterGroups.volumes(titles)
        #expect(volumes?.map(\.name) == ["Volume 1", "Volume 2", "No volume"])
        #expect(volumes?.map(\.chapters) == [[0, 1], [2, 4], [3]])
    }

    @Test func givesNoVolumesWhenNoTitleHasOne() {
        #expect(ChapterGroups.volumes(["Chapter 1", "Chapter 2"]) == nil)
        #expect(ChapterGroups.volumes([]) == nil)
    }

    @Test func findsTheNumberOfAChapterInItsTitle() {
        #expect(ChapterGroups.number(of: "Vol. 2 Ch. 12: The Sea") == 12)
        #expect(ChapterGroups.number(of: "Chapter 7.5") == 7.5)
        #expect(ChapterGroups.number(of: "Episode 40 - Rain") == 40)
        #expect(ChapterGroups.number(of: "Volume 3 - 21") == 21)
        #expect(ChapterGroups.number(of: "The Last Bell") == nil)
    }

    @Test func findsThePlaceOfAChapterInTheListOfAnotherSource() {
        let old = ["Ch. 1", "Ch. 2", "Ch. 3", "Ch. 4"]
        let new = ["Chapter 0", "Chapter 1", "Chapter 2", "Chapter 3", "Chapter 3.5", "Chapter 4"]
        #expect(ChapterGroups.places(from: old, in: new)[2] == 3, "The same number wins.")
        #expect(ChapterGroups.places(from: ["A", "B", "C", "D"], in: ["W", "X", "Y"])[3] == 2, "With no numbers, the same part of the list.")
        #expect(ChapterGroups.places(from: old, in: [])[0] == 0)
    }

    @Test func keepsAVolumeNumberThatIsTooLarge() {
        #expect(ChapterGroups.volume(of: "Vol. 99999999999999999999") == "1e+20")
    }

    @Test func doesNotTakeTheEndOfAWordForTheWordOfAChapter() {
        #expect(ChapterGroups.number(of: "Step 2 - Chapter 5") == 5)
        #expect(ChapterGroups.number(of: "March 3: Chapter 5") == 5)
        #expect(ChapterGroups.number(of: "Vol.2Ch.3") == 3)
        #expect(ChapterGroups.number(of: "Extra #4") == 4)
    }

    @Test func readsFullWidthDigits() {
        #expect(ChapterGroups.number(of: "Chapter １２") == 12)
        #expect(ChapterGroups.number(of: "第１２話 一") == 12, "A number in Chinese characters is a word here.")
        #expect(ChapterGroups.volume(of: "Vol. １") == "1")
    }

    @Test func findsThePlaceInTheSameVolume() {
        let titles = ["Vol. 1 Ch. 1", "Vol. 1 Ch. 2", "Vol. 2 Ch. 1", "Vol. 2 Ch. 2"]
        #expect(ChapterGroups.places(from: titles, in: titles)[3] == 3)
        #expect(ChapterGroups.places(from: titles, in: ["Ch. 1", "Ch. 2"])[3] == 1, "The other source has no volumes.")
    }

    @Test func findsThePlacesOfALongList() {
        let titles = (0..<3000).map { "Vol. \($0 / 100 + 1) Ch. \($0 % 100 + 1)" }
        #expect(ChapterGroups.places(from: titles, in: titles) == Array(titles.indices))
    }

    @Test func splitsALongListIntoRangesOfFifty() {
        let ranges = ChapterGroups.ranges(count: 120)
        #expect(ranges == [0..<50, 50..<100, 100..<120])
        #expect(ranges.map(ChapterGroups.name) == ["1-50", "51-100", "101-120"])
        #expect(ChapterGroups.ranges(count: 30) == [0..<30])
        #expect(ChapterGroups.ranges(count: 0).isEmpty)
        #expect(ChapterGroups.name(of: 100..<101) == "101")
    }

    @Test func readsAVolumeWithAHugeNumber() {
        #expect(ChapterGroups.volume(of: "Vol. 100000000000000000000") == "1e+20")
    }
}
