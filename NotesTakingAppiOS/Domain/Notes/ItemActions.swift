import Foundation

/// One change of an owned item. Every change carries the item version this device last synced.
enum ItemChange: Equatable, Sendable {
    case favorite(Bool)
    case rename(String)
    case description(String)
    /// `parentId` is `nil` for the top level (My Notes).
    case move(parentId: String?)
    /// A soft delete of the item and its descendants.
    case archive
}

protocol ItemChanging: Sendable {
    /// Sends one request for `change` in the session `identity`; a rejected request is renewed and replayed at most
    /// once. Returns `true` only when the server merged the change: a conflict, an HTTP error or a missing response
    /// returns `false` and leaves the item unchanged.
    func apply(
        _ change: ItemChange,
        itemID: String,
        version: Int64,
        for identity: SessionIdentity
    ) async throws -> Bool
}
