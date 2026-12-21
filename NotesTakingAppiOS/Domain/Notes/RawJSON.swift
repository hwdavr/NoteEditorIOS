import Foundation

/// Extracts exact JSON value slices after JSONSerialization has validated the complete document.
enum RawJSON {
    private enum ObjectEntry {
        case end
        case value(name: String, range: Range<Int>, isLast: Bool)
    }

    static func arrayProperty(_ raw: String, key: String) -> [String]? {
        let bytes = Array(raw.utf8)
        var position = 0
        space(bytes, &position)
        guard consume(123, bytes, &position) else { return nil }
        while true {
            space(bytes, &position)
            if consume(125, bytes, &position) { return nil }
            let keyStart = position
            guard let keyEnd = stringEnd(bytes, from: position),
                  let name = try? JSONDecoder().decode(String.self, from: Data(bytes[keyStart..<keyEnd])) else {
                return nil
            }
            position = keyEnd
            space(bytes, &position)
            guard consume(58, bytes, &position) else { return nil }
            space(bytes, &position)
            if name == key { return array(bytes, &position) }
            guard let end = valueEnd(bytes, from: position) else { return nil }
            position = end
            space(bytes, &position)
            if consume(125, bytes, &position) { return nil }
            guard consume(44, bytes, &position) else { return nil }
        }
    }

    static func replacingStringProperty(_ raw: String, key: String, value: String) -> String? {
        let bytes = Array(raw.utf8)
        var position = 0
        var names = Set<String>()
        var selected: Range<Int>?
        space(bytes, &position)
        guard consume(123, bytes, &position) else { return nil }
        objectScan: while true {
            guard let entry = nextObjectEntry(in: bytes, position: &position, names: &names) else { return nil }
            switch entry {
            case .end:
                break objectScan
            case let .value(name, range, isLast):
                if name == key {
                    guard bytes[range.lowerBound] == 34 else { return nil }
                    selected = range
                }
                if isLast { break objectScan }
            }
        }
        guard let selected, let replacement = try? JSONEncoder().encode(value) else { return nil }
        var output = Array(bytes[..<selected.lowerBound])
        output.append(contentsOf: replacement)
        output.append(contentsOf: bytes[selected.upperBound...])
        return String(bytes: output, encoding: .utf8)
    }

    private static func nextObjectEntry(
        in bytes: [UInt8], position: inout Int, names: inout Set<String>
    ) -> ObjectEntry? {
        space(bytes, &position)
        if consume(125, bytes, &position) { return .end }
        guard let name = uniqueName(in: bytes, position: &position, names: &names) else { return nil }
        space(bytes, &position)
        guard consume(58, bytes, &position) else { return nil }
        space(bytes, &position)
        let start = position
        guard let end = valueEnd(bytes, from: start) else { return nil }
        position = end
        space(bytes, &position)
        if consume(125, bytes, &position) { return .value(name: name, range: start..<end, isLast: true) }
        guard consume(44, bytes, &position) else { return nil }
        return .value(name: name, range: start..<end, isLast: false)
    }

    private static func uniqueName(in bytes: [UInt8], position: inout Int, names: inout Set<String>) -> String? {
        let start = position
        guard let end = stringEnd(bytes, from: start),
              let name = try? JSONDecoder().decode(String.self, from: Data(bytes[start..<end])),
              names.insert(name).inserted else { return nil }
        position = end
        return name
    }

    private static func array(_ bytes: [UInt8], _ position: inout Int) -> [String]? {
        guard consume(91, bytes, &position) else { return nil }
        var result: [String] = []
        while true {
            space(bytes, &position)
            if consume(93, bytes, &position) { return result }
            let start = position
            guard let end = valueEnd(bytes, from: start) else { return nil }
            guard let value = String(bytes: bytes[start..<end], encoding: .utf8) else { return nil }
            result.append(value)
            position = end
            space(bytes, &position)
            if consume(93, bytes, &position) { return result }
            guard consume(44, bytes, &position) else { return nil }
        }
    }

    private static func valueEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count else { return nil }
        if bytes[start] == 34 { return stringEnd(bytes, from: start) }
        if bytes[start] != 123 && bytes[start] != 91 {
            var index = start
            while index < bytes.count && ![9, 10, 13, 32, 44, 93, 125].contains(bytes[index]) { index += 1 }
            return index > start ? index : nil
        }
        var depth = 0
        var index = start
        while index < bytes.count {
            let current = bytes[index]
            if current == 34 {
                guard let end = stringEnd(bytes, from: index) else { return nil }
                index = end
                continue
            }
            if current == 123 || current == 91 { depth += 1 }
            if current == 125 || current == 93 {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return nil
    }

    private static func stringEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        guard start < bytes.count, bytes[start] == 34 else { return nil }
        var index = start + 1
        while index < bytes.count {
            if bytes[index] == 92 { index += 2; continue }
            if bytes[index] == 34 { return index + 1 }
            index += 1
        }
        return nil
    }

    private static func space(_ bytes: [UInt8], _ position: inout Int) {
        while position < bytes.count && [9, 10, 13, 32].contains(bytes[position]) { position += 1 }
    }

    private static func consume(_ value: UInt8, _ bytes: [UInt8], _ position: inout Int) -> Bool {
        guard position < bytes.count, bytes[position] == value else { return false }
        position += 1
        return true
    }
}
