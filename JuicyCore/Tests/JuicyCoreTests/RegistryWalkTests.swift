import XCTest
@testable import JuicyCore

/// A registry iterator over `items` that the registry invalidates after `cutAfter` items on its first
/// `cuts` passes (as IOKit does when the registry changes mid-walk).
private final class FakeIterator {
    let items: [Int]; var cuts: Int; let cutAfter: Int
    private var index = 0, valid = true
    private(set) var resets = 0
    init(_ items: [Int], cuts: Int, cutAfter: Int) { self.items = items; self.cuts = cuts; self.cutAfter = cutAfter }
    func next() -> Int? {
        if cuts > 0 && index == cutAfter { valid = false; return nil }
        guard index < items.count else { return nil }
        defer { index += 1 }
        return items[index]
    }
    func isValid() -> Bool { valid }
    func reset() { resets += 1; index = 0; valid = true; cuts -= 1 }
}

final class RegistryWalkTests: XCTestCase {
    private func walk(_ it: FakeIterator, maxAttempts: Int = 5) -> [Int] {
        RegistryWalk.collect(next: it.next, isValid: it.isValid, reset: it.reset, maxAttempts: maxAttempts)
    }

    func testAnUninterruptedWalkReturnsEverythingOnce() {
        let it = FakeIterator([1, 2, 3, 4, 5], cuts: 0, cutAfter: 0)
        XCTAssertEqual(walk(it), [1, 2, 3, 4, 5])
        XCTAssertEqual(it.resets, 0)
    }

    func testAWalkCutShortByTheRegistryIsRedoneAndReturnsTheEntriesAfterTheCut() {
        let it = FakeIterator([1, 2, 3, 4, 5], cuts: 1, cutAfter: 2)
        XCTAssertEqual(walk(it), [1, 2, 3, 4, 5], "entries after the cut (where the accessories sit) are not lost")
    }

    func testAnIteratorInvalidatedEveryTimeStopsAfterMaxAttempts() {
        let it = FakeIterator([1, 2, 3], cuts: .max, cutAfter: 1)
        XCTAssertEqual(walk(it, maxAttempts: 3), [1])
        XCTAssertEqual(it.resets, 2)
    }
}
