import Foundation

/// Reads values from an AsyncStream in order. The 10 s bound only turns a broken implementation (a
/// value that is never produced) into a failure instead of a hang; a passing run never waits on it.
final class StreamReader<T: Sendable>: @unchecked Sendable {
    private var iterator: AsyncStream<T>.Iterator
    init(_ stream: AsyncStream<T>) { iterator = stream.makeAsyncIterator() }
    func next() async -> T? {
        var it = iterator
        let value = await withTaskGroup(of: T?.self) { group in
            group.addTask { await it.next() }
            group.addTask { try? await Task.sleep(nanoseconds: 10_000_000_000); return nil }
            defer { group.cancelAll() }
            return await group.next()!
        }
        iterator = it
        return value
    }
}
