import SwiftUI

/// Geometry of the approved 390 x 844 design frames. Screens lay content out in frame coordinates, so they ignore
/// the native safe area (47-59 pt at the top, 34 pt at the bottom, depending on the device) and reserve the
/// design's own status-bar chrome instead; content then lands where the design puts it on every device.
enum DesignChrome {
    /// Height of the design frames' status-bar band; the first content row starts below it.
    static let statusBarHeight: CGFloat = 62
}
