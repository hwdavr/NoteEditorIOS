import Foundation

/// One visible row of a match tree. `hasChildren` is true when the search keeps something under the item.
struct TreeMatch: Equatable, Sendable {
    let item: TreeItem
    let depth: Int
    let hasChildren: Bool
    let expanded: Bool
}

/// The id and the ids of its parent folders. A cycle of parents ends at the first repeat.
func withAncestors(_ parents: [String: String?], _ id: String) -> Set<String> {
    var ids: Set<String> = []
    var next: String? = id
    while let current = next, ids.insert(current).inserted {
        next = parents[current] ?? nil
    }
    return ids
}

/// Selects the matches of one tree with their parent folders. Siblings keep the order of the list: nothing is ranked.
/// Each item's text is folded on first use and kept, so one value serves one loaded list.
struct TreeSearch: Sendable {
    private let items: [TreeItem]
    private let parents: [String: String?]
    private var foldedFields: [String: [String]] = [:]

    init(_ items: [TreeItem] = []) {
        self.items = items
        parents = Dictionary(items.map { ($0.id, $0.parentId) }) { first, _ in first }
    }

    /// Every kept folder is open unless it is in `collapsed`.
    mutating func rows(_ query: SearchQuery, collapsed: Set<String>) -> [TreeMatch] {
        var kept: Set<String> = []
        for item in items where query.matches(foldedFields: fields(item)) {
            kept.formUnion(withAncestors(parents, item.id))
        }
        let keptItems = items.filter { kept.contains($0.id) }
        let children = Dictionary(grouping: keptItems, by: \.parentId)
        var visited: Set<String> = []
        var rows: [TreeMatch] = []
        func walk(_ item: TreeItem, _ depth: Int, _ shown: Bool) {
            guard visited.insert(item.id).inserted else { return }
            let below = (children[item.id] ?? []).filter { !visited.contains($0.id) }
            let expanded = !below.isEmpty && !collapsed.contains(item.id)
            if shown {
                rows.append(TreeMatch(item: item, depth: depth, hasChildren: !below.isEmpty, expanded: expanded))
            }
            below.forEach { walk($0, depth + 1, shown && expanded) }
        }
        (children[nil] ?? []).forEach { walk($0, 0, true) }
        // Items in a cycle of parents hang under no top-level item; the first of them stands in for one.
        keptItems.forEach { walk($0, 0, true) }
        return rows
    }

    /// A note matches on its title and body, a folder on its name only. Untitled labels are not searched.
    private mutating func fields(_ item: TreeItem) -> [String] {
        if let fields = foldedFields[item.id] { return fields }
        let texts = item.isFolder ? [item.name ?? ""] : [item.name ?? "", item.body]
        let fields = texts.map(SearchQuery.fold)
        foldedFields[item.id] = fields
        return fields
    }
}
