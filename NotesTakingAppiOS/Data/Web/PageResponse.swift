import Foundation

/// The parts of one HTTP/1.1 response a page lookup reads. Anything malformed throws.
struct PageResponseHead {
    let status: Int
    /// Header names in lower case.
    let headers: [String: String]

    var isRedirect: Bool { [301, 302, 303, 307, 308].contains(status) }

    /// A 2xx answer of HTML, sent without a content coding the app did not ask for.
    var isPage: Bool {
        let type = headers["content-type"]?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces)
        let coding = headers["content-encoding"]?.lowercased() ?? "identity"
        return (200..<300).contains(status) && type?.lowercased() == "text/html" && coding == "identity"
    }

    init(_ text: String) throws {
        let lines = text.components(separatedBy: "\r\n")
        let status = (lines.first ?? "").split(separator: " ", maxSplits: 2)
        guard status.count >= 2, status[0].hasPrefix("HTTP/1."), status[1].count == 3,
              let code = Int(status[1]) else { throw PageConnectionFailure() }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw PageConnectionFailure() }
            let name = line[..<colon].lowercased()
            if headers[name] == nil {
                headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        self.status = code
        self.headers = headers
    }
}

/// Takes the body out of its framing as the bytes arrive: chunked, of a declared length, or ended by the close.
struct PageBodyDecoder {
    private enum Framing { case chunked, length(Int), close }

    private static let maxSizeLine = 1_024
    private var framing: Framing
    private var pending = Data()
    /// Bytes left of the current chunk, and whether the line break after it is still to come.
    private var chunkLeft = 0
    private var breakLeft = false
    private(set) var finished = false

    init(_ head: PageResponseHead) throws {
        if let coding = head.headers["transfer-encoding"] {
            guard coding.lowercased() == "chunked" else { throw PageConnectionFailure() }
            framing = .chunked
        } else if let declared = head.headers["content-length"] {
            guard let length = Int(declared), length >= 0 else { throw PageConnectionFailure() }
            framing = .length(length)
        } else {
            framing = .close
        }
    }

    mutating func decode(_ data: Data) throws -> Data {
        switch framing {
        case .close:
            return data
        case .length(let left):
            let taken = data.prefix(left)
            framing = .length(left - taken.count)
            finished = left == taken.count
            return Data(taken)
        case .chunked:
            return try decodeChunks(data)
        }
    }

    private mutating func decodeChunks(_ data: Data) throws -> Data {
        pending.append(data)
        var body = Data()
        while !finished, !pending.isEmpty {
            if chunkLeft > 0 {
                let taken = pending.prefix(chunkLeft)
                body.append(taken)
                chunkLeft -= taken.count
                pending = Data(pending.dropFirst(taken.count))
                breakLeft = chunkLeft == 0
            } else if breakLeft {
                guard pending.count >= 2 else { break }
                guard pending.prefix(2) == Data("\r\n".utf8) else { throw PageConnectionFailure() }
                pending = Data(pending.dropFirst(2))
                breakLeft = false
            } else {
                guard let line = pending.range(of: Data("\r\n".utf8)) else {
                    guard pending.count <= Self.maxSizeLine else { throw PageConnectionFailure() }
                    break
                }
                let text = String(bytes: pending[pending.startIndex..<line.lowerBound], encoding: .ascii) ?? ""
                let digits = text.split(separator: ";", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                guard !digits.isEmpty, digits.allSatisfy(\.isHexDigit), let size = Int(digits, radix: 16) else {
                    throw PageConnectionFailure()
                }
                pending = Data(pending[line.upperBound...])
                chunkLeft = size
                finished = size == 0
            }
        }
        return body
    }
}
