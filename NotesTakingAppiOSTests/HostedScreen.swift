import SwiftUI
import Testing
import UIKit

/// A production screen drawn in the unit-test process and read through its accessibility elements: the identifiers,
/// frames, values and enabled states an XCUITest reads, without launching the app.
///
/// It proves how a state is laid out. Launch, navigation, networking and the software keyboard stay with the XCUITests.
/// Never host a state that opens the keyboard by itself: the keyboard moves the screens of tests running beside it.
@MainActor
final class HostedScreen {
    @MainActor struct Element {
        let node: NSObject
        let identifier: String

        var frame: CGRect { node.accessibilityFrame }
        var label: String { node.accessibilityLabel ?? "" }
        var value: String? { node.accessibilityValue }
        var isEnabled: Bool { !node.accessibilityTraits.contains(.notEnabled) }
    }

    /// The design viewport. Safe areas come from the simulator, so another device fails instead of moving the layout.
    static let viewport = CGSize(width: 390, height: 844)

    private static let pollInterval = Duration.milliseconds(50)
    private let window: UIWindow

    init(_ view: some View) throws {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first, "The test host has no window scene")
        try #require(scene.screen.bounds.size == Self.viewport, "Layout tests need a 390 x 844 pt simulator")
        // SwiftUI builds its accessibility elements only once accessibility is active in the process.
        _ = UIApplication.shared.accessibilityActivate()
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.viewport)
        window.rootViewController = UIHostingController(rootView: view.transaction { $0.disablesAnimations = true })
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
    }

    var bounds: CGRect { window.bounds }

    /// For a sheet that focuses its field, compared with a frame that draws the keyboard closed.
    func closeKeyboard() { window.endEditing(true) }

    /// How much of the drawn window below the status bar is near white, as light surfaces are. The dark theme's own
    /// accent is lighter than mid grey and is not counted.
    func lightShare() -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: Self.viewport, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        guard let source = image.cgImage else { return 1 }
        let width = source.width, rows = source.height
        var pixels = [UInt8](repeating: 0, count: width * rows * 4)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: rows, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(source, in: CGRect(x: 0, y: 0, width: width, height: rows))
        }
        var light = 0
        var counted = 0
        for offset in stride(from: width * 62 * 4, to: width * rows * 4, by: 4) {
            counted += 1
            let brightness = 0.299 * Double(pixels[offset]) + 0.587 * Double(pixels[offset + 1])
                + 0.114 * Double(pixels[offset + 2])
            if brightness > 0.75 * 255 { light += 1 }
        }
        return Double(light) / Double(max(1, counted))
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// The elements on screen now, by identifier; the first one where an identifier repeats.
    func elements() -> [String: Element] {
        Dictionary(allElements().filter { !$0.identifier.isEmpty }.map { ($0.identifier, $0) }) { first, _ in first }
    }

    /// Every element that carries `identifier`, such as the rows of a list.
    func elements(named identifier: String) -> [Element] { allElements().filter { $0.identifier == identifier } }

    /// Whether any element, named or not, has a label that contains `fragment`.
    func showsText(_ fragment: String) -> Bool { allElements().contains { $0.label.contains(fragment) } }

    /// Where the first element whose label contains `fragment` is, for text that has no identifier.
    func frame(showing fragment: String) -> CGRect? { allElements().first { $0.label.contains(fragment) }?.frame }

    private func allElements() -> [Element] {
        var found: [Element] = []
        var visited: Set<ObjectIdentifier> = []
        collect(window, into: &found, visited: &visited)
        return found
    }

    func exists(_ identifier: String) -> Bool { elements()[identifier] != nil }

    /// The element once it is on screen and has stopped moving.
    func element(_ identifier: String, timeout: Duration = .seconds(10)) async throws -> Element {
        let deadline = ContinuousClock.now + timeout
        var previous: CGRect?
        while ContinuousClock.now < deadline {
            if let element = elements()[identifier] {
                if element.frame == previous { return element }
                previous = element.frame
            } else {
                previous = nil
            }
            try await Task.sleep(for: Self.pollInterval)
        }
        let present = elements().keys.sorted().joined(separator: ", ")
        return try #require(nil as Element?, "\(identifier) did not settle on screen; present: \(present)")
    }

    /// Whether the element leaves the screen, for a state that replaces the one drawn first.
    func disappears(_ identifier: String, timeout: Duration = .seconds(5)) async throws -> Bool {
        let deadline = ContinuousClock.now + timeout
        while exists(identifier) {
            guard ContinuousClock.now < deadline else { return false }
            try await Task.sleep(for: Self.pollInterval)
        }
        return true
    }

    /// Whether a touch at the element's centre reaches that element, not something drawn over it.
    func isHittable(_ element: Element) -> Bool {
        let centre = CGPoint(x: element.frame.midX, y: element.frame.midY)
        guard bounds.contains(centre) else { return false }
        guard let hit = window.accessibilityHitTest(centre, event: nil) as? NSObject else { return false }
        return Self.identifier(of: hit) == element.identifier
    }

    /// Runs the element's action the way an assistive technology does.
    func activate(_ element: Element) { _ = element.node.accessibilityActivate() }

    /// Children come first: SwiftUI names a hosted UIKit view, such as a text field, while it builds the elements of
    /// the view's container.
    private func collect(_ node: NSObject, into found: inout [Element], visited: inout Set<ObjectIdentifier>) {
        guard !node.accessibilityElementsHidden, visited.insert(ObjectIdentifier(node)).inserted else { return }
        for child in Self.children(of: node) { collect(child, into: &found, visited: &visited) }
        if let view = node as? UIView {
            for subview in view.subviews where !subview.isHidden { collect(subview, into: &found, visited: &visited) }
        }
        found.append(Element(node: node, identifier: Self.identifier(of: node) ?? ""))
    }

    private static func children(of node: NSObject) -> [NSObject] {
        if let elements = node.accessibilityElements, !elements.isEmpty {
            return elements.compactMap { $0 as? NSObject }
        }
        let count = node.accessibilityElementCount()
        guard count != NSNotFound, count > 0 else { return [] }
        return (0..<count).compactMap { node.accessibilityElement(at: $0) as? NSObject }
    }

    /// SwiftUI's elements answer `accessibilityIdentifier` without declaring `UIAccessibilityIdentification`.
    private static func identifier(of node: NSObject) -> String? {
        if let identified = node as? UIAccessibilityIdentification { return identified.accessibilityIdentifier }
        let property = #selector(getter: UIAccessibilityIdentification.accessibilityIdentifier)
        guard node.responds(to: property) else { return nil }
        return node.perform(property)?.takeUnretainedValue() as? String
    }
}
