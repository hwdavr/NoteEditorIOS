import Foundation

/// The plain text a page offered about itself; `nil` for a field it did not give.
struct PageDetails: Equatable, Sendable {
    let title: String?
    let description: String?
}

/// Looks up the page at an address. `nil` for every page that cannot or must not be read.
protocol PageDetailsLookup: Sendable {
    func details(for address: String) async -> PageDetails?
}

/// The lookup Save waits for: HTTPS only, and never longer than the deadline (web-bookmarks#AC-015).
struct LookUpPageDetails: Sendable {
    let lookup: any PageDetailsLookup
    var deadline: Duration = .seconds(3)
    /// Waits on a monotonic clock; tests pass their own.
    var wait: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0, clock: .continuous) }

    func canLookUp(_ address: String) -> Bool { address.lowercased().hasPrefix("https://") }

    /// The page's details, or `nil` when the deadline passes or the caller gives up first. Work still running then,
    /// such as a blocked name lookup, is cancelled and left behind, not waited for.
    func callAsFunction(_ address: String) async -> PageDetails? {
        guard canLookUp(address) else { return nil }
        let answer = FirstAnswer<PageDetails?>()
        let work = Task { answer.give(await lookup.details(for: address)) }
        let timer = Task {
            await wait(deadline)
            if !Task.isCancelled { answer.give(nil) }
        }
        defer {
            work.cancel()
            timer.cancel()
        }
        return await withTaskCancellationHandler {
            await answer.value()
        } onCancel: {
            answer.give(nil)
        }
    }
}

/// Holds the first value given to it; later ones are ignored.
final class FirstAnswer<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var first: Value?
    private var waiting: CheckedContinuation<Value, Never>?

    func give(_ value: Value) {
        lock.lock()
        guard first == nil else { return lock.unlock() }
        first = value
        let resumed = waiting
        waiting = nil
        lock.unlock()
        resumed?.resume(returning: value)
    }

    /// Awaited by one caller.
    func value() async -> Value {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let first {
                lock.unlock()
                continuation.resume(returning: first)
            } else {
                waiting = continuation
                lock.unlock()
            }
        }
    }
}
