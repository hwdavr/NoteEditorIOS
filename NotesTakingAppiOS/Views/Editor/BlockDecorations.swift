import SwiftUI
import UIKit

/// Where a typed line is on screen: its whole height, the middle of its first row, and the side its marker is on.
struct PlacedLine {
    let block: LineBlock
    let top: CGFloat
    let bottom: CGFloat
    let center: CGFloat
    let trailing: Bool
}

/// The background or bar shared by adjacent lines of one kind.
private struct LineRun {
    let type: BlockType
    let top: CGFloat
    var bottom: CGFloat
    let trailing: Bool
}

/// What is drawn around typed lines, and a screen-reader element per line that names its type. A to-do is read by its
/// checkbox. Neither layer takes touches.
final class BlockDecorations {
    let behind = UIView()
    let beside = UIView()
    private var runs: [UIView] = []
    private var lines: [BlockLineView] = []

    init() {
        for layer in [behind, beside] {
            layer.isUserInteractionEnabled = false
            layer.clipsToBounds = true
        }
    }

    func show(_ placed: [PlacedLine], of body: StyledText, width: CGFloat, convert: (CGRect) -> CGRect) {
        showRuns(placed, width: width, convert: convert)
        let numbers = body.lineNumbers()
        let spoken = placed.filter { $0.block.type != .todo }
        while lines.count < spoken.count {
            let view = BlockLineView()
            beside.addSubview(view)
            lines.append(view)
        }
        for (index, view) in lines.enumerated() {
            guard index < spoken.count else {
                view.isHidden = true
                continue
            }
            let line = spoken[index]
            view.isHidden = false
            view.frame = convert(CGRect(x: 0, y: line.top, width: width, height: line.bottom - line.top))
            view.show(line, number: numbers[line.block.start] ?? 1,
                      startsRun: startsRun(line.block, in: body),
                      text: body.spokenLine(from: line.block.start))
        }
    }

    private func startsRun(_ block: LineBlock, in body: StyledText) -> Bool {
        block.start == 0 || body.block(containing: block.start - 1)?.type != block.type
    }

    /// A callout's background and a quote's bar run through every line of the same kind that follows.
    private func showRuns(_ placed: [PlacedLine], width: CGFloat, convert: (CGRect) -> CGRect) {
        var found: [LineRun] = []
        for line in placed where line.block.type == .callout || line.block.type == .quote {
            if let last = found.last, last.type == line.block.type, line.top <= last.bottom + 1 {
                found[found.count - 1].bottom = line.bottom
            } else {
                found.append(
                    LineRun(type: line.block.type, top: line.top, bottom: line.bottom, trailing: line.trailing)
                )
            }
        }
        while runs.count < found.count {
            let view = UIView()
            behind.addSubview(view)
            runs.append(view)
        }
        for (index, view) in runs.enumerated() {
            guard index < found.count else {
                view.isHidden = true
                continue
            }
            let run = found[index]
            let callout = run.type == .callout
            let barStart = run.trailing ? width - BlockLook.barX - BlockLook.barWidth : BlockLook.barX
            view.isHidden = false
            view.frame = convert(CGRect(x: callout ? 0 : barStart, y: run.top,
                                        width: callout ? width : BlockLook.barWidth,
                                        height: run.bottom - run.top))
            view.backgroundColor = UIColor(callout ? ThemeColors.calloutFill : ThemeColors.textSecondary)
            view.layer.cornerRadius = callout ? BlockLook.calloutCorner : 0
        }
    }
}

/// One typed line's marker. The view covers the line, so a screen reader reads it as the line.
private final class BlockLineView: UIView {
    private let symbol = UILabel()
    private let icon = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        symbol.textAlignment = .center
        symbol.textColor = UIColor(ThemeColors.textPrimary)
        symbol.adjustsFontSizeToFitWidth = true
        symbol.isAccessibilityElement = false
        icon.contentMode = .center
        icon.isAccessibilityElement = false
        addSubview(symbol)
        addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    required init?(coder: NSCoder) { return nil }

    func show(_ line: PlacedLine, number: Int, startsRun: Bool, text: String) {
        let type = line.block.type
        accessibilityLabel = type.spoken(text)
        accessibilityIdentifier = type.identifier
        let inset = type == .callout ? BlockLook.calloutInset : 0
        let markerStart = line.trailing ? bounds.width - inset - BlockLook.marker : inset
        // The callout icon sits at the top of the whole callout; other markers on their line's first row.
        let markerTop = type == .callout ? BlockLook.calloutIconTop : line.center - line.top - BlockLook.marker / 2
        let area = CGRect(x: markerStart, y: markerTop, width: BlockLook.marker, height: BlockLook.marker)
        symbol.frame = area
        icon.frame = area
        symbol.text = type.symbol(number: number)
        symbol.font = .systemFont(ofSize: type == .bulleted ? 18 : BlockLook.bodySize)
        let name = type.iconName(isOpen: line.block.isOpen, startsRun: startsRun)
        icon.image = name.flatMap { UIImage(systemName: $0) }
        icon.tintColor = UIColor(type == .callout ? ThemeColors.primary : ThemeColors.textPrimary)
    }
}
