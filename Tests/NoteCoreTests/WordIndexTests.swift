import Testing
@testable import NoteCore

final class WordIndexTests {
    @Test func SuggestsWordsPresentInDocument() {
        var index = WordIndex()
        index.rebuild(from: "the mango is sweet. mango mango.\nbanana")
        #expect(index.suggestions(for: "man", limit: 8) == ["mango"])
    }

    @Test func IgnoresWordsShorterThanTwoCharacters() {
        var index = WordIndex()
        index.rebuild(from: "a b c ab")
        #expect(index.suggestions(for: "a", limit: 8) == ["ab"])
    }

    @Test func RanksByFrequencyThenAlphabetically() {
        var index = WordIndex()
        index.rebuild(from: "apple apricot apple banana")
        #expect(index.suggestions(for: "ap", limit: 8) == ["apple", "apricot"])
        #expect(index.suggestions(for: "ban", limit: 8) == ["banana"])
    }

    @Test func SuggestionIsCaseInsensitiveButPreservesMostCommonCasing() {
        var index = WordIndex()
        index.rebuild(from: "Mango mango Mango MANGO")
        #expect(index.suggestions(for: "man", limit: 8) == ["Mango"])
    }

    @Test func PrefixMustMatchFromTheStart() {
        var index = WordIndex()
        index.rebuild(from: "mango tango")
        #expect(index.suggestions(for: "ango", limit: 8) == [])
    }

    @Test func LimitIsRespected() {
        var index = WordIndex()
        index.rebuild(from: "aa ab ac ad ae af ag ah")
        #expect(index.suggestions(for: "a", limit: 3).count == 3)
    }

    @Test func VietnameseAndEmojiAreTreatedSensibly() {
        var index = WordIndex()
        index.rebuild(from: "Tiếng Việt rất đẹp 👋 ngon quá")
        #expect(index.suggestions(for: "tiế", limit: 8) == ["Tiếng"])
        #expect(index.suggestions(for: "việ", limit: 8) == ["Việt"])
    }

    @Test func RebuildReplacesPreviousContent() {
        var index = WordIndex()
        index.rebuild(from: "alpha")
        index.rebuild(from: "beta")
        #expect(index.suggestions(for: "al", limit: 8) == [])
        #expect(index.suggestions(for: "be", limit: 8) == ["beta"])
    }

    @Test func DoesNotSuggestTheWordBeingTyped() {
        var index = WordIndex()
        index.rebuild(from: "mango mango mangosteen")
        #expect(index.suggestions(for: "mango", limit: 8) == ["mangosteen"])
        #expect(index.suggestions(for: "Mango", limit: 8) == ["mangosteen"])
    }

    @Test func WordCountCountsDistinctWordsRegardlessOfCasing() {
        var index = WordIndex()
        index.rebuild(from: "Mango mango mangosteen")
        #expect(index.wordCount == 2)
    }

    @Test func UnderscoreAndDigitsCountAsWordCharacters() {
        var index = WordIndex()
        index.rebuild(from: "note_id v2 42abc")
        #expect(index.suggestions(for: "note_", limit: 8) == ["note_id"])
        #expect(index.suggestions(for: "42", limit: 8) == ["42abc"])
    }

    @Test func DecomposedVietnameseIsOneWord() {
        var index = WordIndex()
        // "Tiếng" with combining circumflex + acute instead of precomposed ế
        let decomposed = "Tie\u{0302}\u{0301}ng Vie\u{0323}\u{0302}t"
        index.rebuild(from: decomposed)
        #expect(index.suggestions(for: "tie\u{0302}\u{0301}", limit: 8) == ["Tie\u{0302}\u{0301}ng"])
        #expect(index.wordCount == 2)
    }

    @Test func EqualCountsRankAlphabeticallyRegardlessOfInsertionOrder() {
        var index = WordIndex()
        index.rebuild(from: "zebra apple mango")
        #expect(index.suggestions(for: "z", limit: 8) == ["zebra"])

        index.rebuild(from: "apple apricot")
        #expect(index.suggestions(for: "a", limit: 8) == ["apple", "apricot"])

        index.rebuild(from: "apricot apple")
        #expect(index.suggestions(for: "a", limit: 8) == ["apple", "apricot"])
    }

    @Test func CasingTieIsDeterministic() {
        var index = WordIndex()
        index.rebuild(from: "Mango mango")
        let first = index.suggestions(for: "man", limit: 8)
        let second = index.suggestions(for: "man", limit: 8)
        #expect(first == second)
        #expect(first == ["Mango"])
    }

    @Test func EmptyPrefixAndNonPositiveLimitReturnNothing() {
        var index = WordIndex()
        index.rebuild(from: "apple apricot")
        #expect(index.suggestions(for: "", limit: 8).isEmpty)
        #expect(index.suggestions(for: "ap", limit: 0).isEmpty)
        #expect(index.suggestions(for: "ap", limit: -1).isEmpty)
    }
}
