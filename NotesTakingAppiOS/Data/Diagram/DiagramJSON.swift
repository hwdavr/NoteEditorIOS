import Foundation

private struct Answer: Decodable {
    let status: String
    let width: Double?
    let height: Double?
    let shapes: [Shape]?
    let svg: String?
}

private struct Shape: Decodable {
    let type: String
    let commands: [[Value]]?
    let fill: String?
    let stroke: String?
    let width: Double?
    let dashes: [Double]?
    let left: Double?
    let baseline: Double?
    let text: String?
    let size: Double?
    let bold: Bool?
    let italic: Bool?
    let anchor: String?

    enum CodingKeys: String, CodingKey {
        case type, commands, fill, stroke, width, dashes, text, size, bold, italic, anchor
        case left = "x"
        case baseline = "y"
    }
}

/// A path command is its letter followed by its numbers.
private enum Value: Decodable {
    case letter(String)
    case number(Double)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else {
            self = .letter(try container.decode(String.self))
        }
    }
}

/// The shared script's answer. Anything that cannot be drawn exactly as given is a failed render.
enum DiagramJSON {
    static func render(from output: String) -> DiagramRender {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(output.utf8)) else { return .failed }
        switch answer.status {
        case "ready": return diagram(answer).map(DiagramRender.ready) ?? .failed
        case "empty": return .empty
        case "invalid": return .invalid
        case "unsupported": return .unsupported
        default: return .failed
        }
    }

    private static func diagram(_ answer: Answer) -> Diagram? {
        guard let width = answer.width, let height = answer.height, width > 0, height > 0,
              let raw = answer.shapes, let svg = answer.svg else { return nil }
        let shapes = raw.compactMap(shape)
        guard shapes.count == raw.count else { return nil }
        return Diagram(size: CGSize(width: width, height: height), shapes: shapes, svg: svg)
    }

    private static func shape(_ raw: Shape) -> DiagramShape? {
        switch raw.type {
        case "path": path(raw).map(DiagramShape.path)
        case "text": label(raw).map(DiagramShape.label)
        default: nil
        }
    }

    private static func path(_ raw: Shape) -> DiagramPath? {
        guard let commands = raw.commands else { return nil }
        let steps = commands.compactMap(step)
        let fill = raw.fill.flatMap(DiagramRole.init(rawValue:))
        let stroke = raw.stroke.flatMap(DiagramRole.init(rawValue:))
        guard steps.count == commands.count, (fill == nil) == (raw.fill == nil),
              (stroke == nil) == (raw.stroke == nil) else { return nil }
        return DiagramPath(
            steps: steps, fill: fill, stroke: stroke, strokeWidth: raw.width ?? 0,
            dashes: (raw.dashes ?? []).map { CGFloat($0) }
        )
    }

    private static func label(_ raw: Shape) -> DiagramLabel? {
        guard let left = raw.left, let baseline = raw.baseline, let text = raw.text, let size = raw.size, size > 0,
              let bold = raw.bold, let italic = raw.italic,
              let anchor = raw.anchor.flatMap(DiagramAnchor.init(rawValue:)),
              let fill = raw.fill.flatMap(DiagramRole.init(rawValue:)) else { return nil }
        return DiagramLabel(
            origin: CGPoint(x: left, y: baseline), text: text, size: size, bold: bold, italic: italic,
            anchor: anchor, fill: fill
        )
    }

    private static func step(_ command: [Value]) -> DiagramStep? {
        guard case .letter(let letter) = command.first else { return nil }
        let numbers = command.dropFirst().compactMap { value -> Double? in
            if case .number(let number) = value { return number }
            return nil
        }
        guard numbers.count == command.count - 1 else { return nil }
        let points = stride(from: 0, to: numbers.count / 2 * 2, by: 2).map {
            CGPoint(x: numbers[$0], y: numbers[$0 + 1])
        }
        switch (letter, numbers.count) {
        case ("M", 2): return .move(points[0])
        case ("L", 2): return .line(points[0])
        case ("C", 6): return .curve(points[0], points[1], points[2])
        case ("Z", 0): return .close
        default: return nil
        }
    }
}
