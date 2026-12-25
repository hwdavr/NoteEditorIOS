import CoreGraphics
import Testing

/// Layout checks shared by the in-process editor state tests.
extension HostedScreen {
    private static let topBarCentreBand: ClosedRange<CGFloat> = 40 ... 140
    private static let bottomBarCentreBand: ClosedRange<CGFloat> = 740 ... 844

    /// Back is in the top bar, below the status bar, and nothing covers it.
    func expectTopBar(sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let back = try await element("editor_back")
        #expect(isHittable(back), "editor_back is not hittable", sourceLocation: sourceLocation)
        #expect(
            Self.topBarCentreBand.contains(back.frame.midY),
            "editor_back centre y \(back.frame.midY) is outside the top bar", sourceLocation: sourceLocation
        )
    }

    /// Undo and Redo are disabled and sit in the bottom bar.
    func expectHistoryDisabled(sourceLocation: SourceLocation = #_sourceLocation) async throws {
        for identifier in ["editor_tool_undo", "editor_tool_redo"] {
            let tool = try await element(identifier)
            #expect(!tool.isEnabled, "\(identifier) is enabled", sourceLocation: sourceLocation)
            #expect(
                Self.bottomBarCentreBand.contains(tool.frame.midY),
                "\(identifier) centre y \(tool.frame.midY) is outside the bottom bar", sourceLocation: sourceLocation
            )
        }
    }

    func expectInside(_ element: Element, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(
            bounds.insetBy(dx: -0.5, dy: -0.5).contains(element.frame),
            "\(element.identifier) \(element.frame) runs past the screen edge", sourceLocation: sourceLocation
        )
    }

    /// Two dialog actions in one row, equally wide and 16 pt apart, the first on the leading side.
    func expectPairedActions(
        _ first: Element, _ second: Element, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(abs(first.frame.midY - second.frame.midY) <= 4, "The actions are not in one row",
                sourceLocation: sourceLocation)
        #expect(abs(first.frame.width - second.frame.width) <= 1, "The actions have unequal widths",
                sourceLocation: sourceLocation)
        #expect(abs(second.frame.minX - first.frame.maxX - 16) <= 4, "The actions are not 16 pt apart",
                sourceLocation: sourceLocation)
    }

    /// Present, on screen and in this order from the top.
    func expectStacked(_ identifiers: [String], sourceLocation: SourceLocation = #_sourceLocation) async throws {
        var lowest: CGFloat = 0
        for identifier in identifiers {
            let element = try await element(identifier)
            expectInside(element, sourceLocation: sourceLocation)
            #expect(element.frame.minY >= lowest, "\(identifier) is out of order", sourceLocation: sourceLocation)
            lowest = element.frame.minY
        }
    }
}
