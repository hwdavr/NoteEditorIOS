import Testing
@testable import NotesTakingAppiOS

struct SearchQueryTests {
    // home-tab#AC-041
    @Test func everyWordMatchesInAnyOrderAndAsPartOfALongerWord() {
        // Arrange
        let fields = [SearchQuery.fold("Groceries plan"), SearchQuery.fold("Milk, eggs")]
        let query = SearchQuery("eggs gro")

        // Act
        let matches = query.matches(foldedFields: fields)

        // Assert
        #expect(matches)
    }

    @Test func aNoteWithOneMissingWordDoesNotMatch() {
        // Arrange
        let fields = [SearchQuery.fold("Groceries plan"), SearchQuery.fold("Milk, eggs")]
        let query = SearchQuery("eggs hammer")

        // Act
        let matches = query.matches(foldedFields: fields)

        // Assert
        #expect(!matches)
    }

    // home-tab#AC-042
    @Test func caseAndAccentsAreIgnoredOnBothSides() {
        // Arrange
        let accentedNote = [SearchQuery.fold("Café")]
        let plainNote = [SearchQuery.fold("cafe")]

        // Act
        let findsAccented = SearchQuery("cafe").matches(foldedFields: accentedNote)
        let findsPlain = SearchQuery("CAFÉ").matches(foldedFields: plainNote)

        // Assert
        #expect(findsAccented)
        #expect(findsPlain)
    }
}
