import CoreGraphics
import Testing
@testable import NotesTakingAppiOS

/// Structural checks, in process, of the Home folder row and the empty message against the folder filter frames.
/// The expected values come from the frames' layout files; the design's status bar is taller than the simulator's,
/// so vertical distances are measured from the selected heading, not from the top of the screen.
@MainActor @Suite(.serialized)
struct HomeFolderRowLayoutTests {
    private let tolerance: CGFloat = 4

    // state:folder-border-populated
    @Test func folderRowReachesTheScreenEdge() async throws {
        try await withHome("folder-border-populated", heading: "Notes") { _, row in
            expectRowMatchesDesign(row)
        }
    }

    // state:folder-border-plans-selected
    @Test func folderRowReachesTheScreenEdgeWithPlansSelected() async throws {
        try await withHome("folder-border-plans-selected", heading: "Notes in Plans") { _, row in
            expectRowMatchesDesign(row)
        }
    }

    // state:folder-border-empty-selected
    @Test func emptyFolderMatchesTheDesign() async throws {
        try await withHome("folder-border-empty-selected", heading: "Notes in Empty") { screen, row in
            expectRowMatchesDesign(row)
            let heading = try await screen.element("home_notes_heading").frame
            let message = try await screen.element("notes_empty_message").frame
            #expect(abs(message.minX - 28) <= tolerance, "empty message left: design 28, app \(message.minX)")
            let offset = message.minY - heading.minY
            #expect(abs(offset - 50) <= tolerance, "empty message below the heading: design 50, app \(offset)")
        }
    }

    /// The row's frame is its visible area: the frame of the scroll view, which clips the cards.
    private func expectRowMatchesDesign(_ row: CGRect) {
        #expect(row.minX <= 16 + tolerance, "folder row left: design 16, app \(row.minX)")
        #expect(abs(row.maxX - 390) <= tolerance, "folder row right edge: design 390, app \(row.maxX)")
        #expect(abs(row.height - 103) <= 5.15, "folder row height: design 103, app \(row.height)")
    }

    private func withHome(
        _ state: String, heading: String, _ check: (HostedScreen, CGRect) async throws -> Void
    ) async throws {
        let screen = try HostedScreen(try #require(reviewState(state), "No preview draws \(state)"))
        defer { screen.close() }
        let firstCard = try await screen.element("home_all_notes_card").frame
        #expect(abs(firstCard.minX - 16) <= tolerance, "first card left: design 16, app \(firstCard.minX)")
        try await waitForSelection(screen, heading: heading)
        try await check(screen, try await screen.element("notes_folder_preview").frame)
    }

    /// The preview selects its folder once the fixture has loaded; the heading names the selection.
    private func waitForSelection(_ screen: HostedScreen, heading: String) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while screen.elements()["home_notes_heading"]?.label != heading, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        try #require(screen.elements()["home_notes_heading"]?.label == heading, "\(heading) is not shown")
    }
}
