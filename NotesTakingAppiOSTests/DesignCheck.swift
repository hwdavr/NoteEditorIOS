import SwiftUI
import Testing
import UIKit
@testable import NotesTakingAppiOS

private let tolerance: CGFloat = 4
private let sizeShare: CGFloat = 0.05
private let mostLightInDark = 0.08
/// The preview that draws a dark state, where its name is not the State ID without `-dark`.
private let previewNames = [
    "restoring-dark": "launch-restoring-session",
    "onboarding-pending-dark": "onboarding-authentication-pending",
    "onboarding-error-dark": "onboarding-authentication-error",
    "home-ready-dark": "folder-filter-populated",
    "home-search-dark": "home-search-results",
    "home-loading-dark": "loading",
    "home-empty-dark": "empty-folders",
    "home-error-dark": "load-error",
    "folders-ready-dark": "folders-tree-ready",
    "folders-loading-dark": "folders-tree-loading",
    "folders-empty-dark": "folders-tree-empty",
    "folders-error-dark": "folders-tree-failed",
    "folders-search-dark": "folders-search-results",
    "collection-list-dark": "collection-all-notes",
    "item-options-dark": "folders-note-actions-enabled",
    "add-sheet-dark": "folders-add-sheet",
    "add-name-dark": "folders-add-name-note",
    "rename-dialog-dark": "folders-rename-sheet",
    "description-dialog-dark": "folders-description-sheet",
    "item-error-dialog-dark": "folders-action-error-dialog",
    "move-dark": "folders-move-picker",
    "editor-blocks-dark": "editor-blocks-ready",
    "editor-format-row-dark": "editor-format-row-cursor",
    "formula-sheet-dark": "formula-edit-existing",
    "editor-checklist-dark": "editor-checklist-ready",
    "editor-formula-dark": "formula-rendered"
]
private let designFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../.scratch/2026-12-26-note-editor-code-blocks/design").standardized

private struct DesignNode: Decodable {
    let name: String
    let path: String
    let frame: CGRect

    private enum CodingKeys: String, CodingKey { case name, path, left = "x", top = "y", width, height }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decode(String.self, forKey: .name)
        path = try values.decode(String.self, forKey: .path)
        frame = try CGRect(
            x: values.decode(CGFloat.self, forKey: .left), y: values.decode(CGFloat.self, forKey: .top),
            width: values.decode(CGFloat.self, forKey: .width), height: values.decode(CGFloat.self, forKey: .height)
        )
    }
}

private struct DesignLayout: Decodable { let nodes: [DesignNode] }

private func designNodes(_ state: String) throws -> [DesignNode] {
    let data = try Data(contentsOf: designFolder.appendingPathComponent("mockup_\(state).layout.json"))
    return try JSONDecoder().decode(DesignLayout.self, from: data).nodes
}

extension HostedScreen {
    private func differences(_ state: String, _ control: DesignControl) async throws -> [String] {
        let name = "\(control.id)[\(control.index)]"
        let matches = elements(named: control.id)
        guard matches.count > control.index else {
            return acceptedMissingControls[state]?.contains(name) == true ? [] : ["\(name) is not in the app"]
        }
        let app = matches[control.index].frame
        let nodes = try designNodes(state).filter { $0.path.hasSuffix("/" + control.node) }
        let accepted = acceptedDifferences[state] ?? [:]
        let node = nodes.count > control.nodeIndex ? nodes[control.nodeIndex] : nil

        func check(_ what: String, _ drawn: CGFloat?, _ actual: CGFloat, size: Bool = false) -> String? {
            let approved = accepted["\(name) \(what)"]
            guard let expected = approved ?? drawn else { return "\(name): the design has no node \(control.node)" }
            let allowed = size ? max(tolerance, expected * sizeShare) : tolerance
            if abs(expected - actual) <= allowed { return nil }
            return "\(name) \(what): \(approved == nil ? "design" : "accepted") \(expected), app \(actual)"
        }
        let centreY = node?.frame.midY
        switch control.compare {
        case .inside:
            guard let node else { return ["\(name): the design has no node \(control.node)"] }
            let drawn = node.frame
            if drawn.insetBy(dx: -tolerance, dy: -tolerance).contains(app) { return [] }
            return ["\(name): app \(app) is not inside the drawn \(drawn)"]
        case .row:
            return [check("centre y", centreY, app.midY)].compactMap { $0 }
        case .centre:
            return [
                check("centre x", node?.frame.midX, app.midX), check("centre y", centreY, app.midY)
            ].compactMap { $0 }
        case .box:
            return [
                check("left", node?.frame.minX, app.minX), check("top", node?.frame.minY, app.minY),
                check("width", node?.frame.width, app.width, size: true),
                check("height", node?.frame.height, app.height, size: true)
            ].compactMap { $0 }
        }
    }

    /// Structural check of one state against its approved design frame: every `required` identifier is on screen, the
    /// screen's identified controls are where the frame draws them, and a `-dark` state is drawn dark. It reports
    /// every difference at once.
    func expectDesign(_ state: String, _ required: [String]) async throws {
        for identifier in required { _ = try await element(identifier) }
        try await Task.sleep(for: .milliseconds(600))
        closeKeyboard()
        try await Task.sleep(for: .milliseconds(600))
        let screen = state.hasSuffix("-dark") ? String(state.dropLast(5)) : state
        var found: [String] = []
        for control in try #require(screenControls[screen], "No controls are listed for \(screen)") {
            found += try await differences(state, control)
        }
        #expect(found.isEmpty, "\(state) differs from its design:\n\(found.joined(separator: "\n"))")
        if state.hasSuffix("-dark") {
            let share = lightShare()
            #expect(share <= mostLightInDark, "\(state): \(Int(share * 100))% of the screen is light")
        }
    }
}

/// Draws the screen of `state` from the preview that shows it, and checks it against the design.
@MainActor func expectStateMatchesDesign(_ state: String, _ required: String...) async throws {
    let dark = state.hasSuffix("-dark")
    let name = previewNames[state] ?? (dark ? String(state.dropLast(5)) : state)
    let view = try #require(reviewState(name), "No preview draws \(state)")
    let screen = try HostedScreen(view.preferredColorScheme(dark ? .dark : .light))
    defer { screen.close() }
    try await screen.expectDesign(state, required)
}
