import Testing
@testable import NotesTakingAppiOS

struct TreeSearchTests {
    private func folder(_ id: String, name: String?, parent: String? = nil) -> TreeItem {
        TreeItem(id: id, isFolder: true, name: name, parentId: parent, sortKey: id)
    }

    private func note(_ id: String, name: String?, parent: String? = nil, body: String = "") -> TreeItem {
        TreeItem(id: id, isFolder: false, name: name, parentId: parent, sortKey: id, body: body)
    }

    private func ids(_ rows: [TreeMatch]) -> [String] { rows.map(\.item.id) }

    // folders-tab#AC-056
    @Test func everyWordMustAppearInAFieldInAnyOrderAndAsPartOfALongerWord() {
        var search = TreeSearch([note("roadmap", name: "Quarterly roadmap", body: "Final plan approved.")])

        #expect(ids(search.rows(SearchQuery("approved quart"), collapsed: [])) == ["roadmap"])
        #expect(ids(search.rows(SearchQuery("roadm"), collapsed: [])) == ["roadmap"])
        #expect(ids(search.rows(SearchQuery("roadmap zebra"), collapsed: [])).isEmpty)
    }

    // folders-tab#AC-056
    @Test func aFolderMatchesOnlyWhenEveryWordIsInItsName() {
        var search = TreeSearch([
            folder("travel", name: "Travel", parent: nil),
            note("trip", name: "Travel", body: "plan the route")
        ])

        // A folder is searched by its name only: it matches "travel" but not "travel plan", since "plan" is
        // not in its name.
        #expect(ids(search.rows(SearchQuery("travel"), collapsed: [])) == ["travel", "trip"])
        #expect(ids(search.rows(SearchQuery("travel plan"), collapsed: [])) == ["trip"])
    }

    // folders-tab#AC-057
    @Test func caseAndAccentsAreIgnoredOnBothSides() {
        var search = TreeSearch([note("cafe", name: "Café plan"), note("plain", name: "cafe ideas")])

        #expect(ids(search.rows(SearchQuery("cafe"), collapsed: [])) == ["cafe", "plain"])
        #expect(ids(search.rows(SearchQuery("CAFÉ"), collapsed: [])) == ["cafe", "plain"])
        #expect(ids(search.rows(SearchQuery("Ideas"), collapsed: [])) == ["plain"])
    }

    // folders-tab#AC-058
    @Test func siblingsKeepTheListOrderAndNothingIsRanked() {
        var search = TreeSearch([note("zed", name: "Zed plan"), note("alpha", name: "Alpha plan planning")])

        #expect(ids(search.rows(SearchQuery("plan"), collapsed: [])) == ["zed", "alpha"])
    }

    @Test func ancestorsOfAMatchAreKeptAndOpenUnlessCollapsed() {
        var search = TreeSearch([
            folder("work", name: "Work", parent: nil),
            folder("projects", name: "Projects", parent: "work"),
            note("roadmap", name: "Quarterly roadmap", parent: "projects")
        ])

        let open = search.rows(SearchQuery("roadmap"), collapsed: [])
        #expect(ids(open) == ["work", "projects", "roadmap"])
        #expect(open.map(\.depth) == [0, 1, 2])
        #expect(open.first?.expanded == true)

        let collapsed = search.rows(SearchQuery("roadmap"), collapsed: ["projects"])
        #expect(ids(collapsed) == ["work", "projects"])
        #expect(collapsed.last?.expanded == false)
    }
}
