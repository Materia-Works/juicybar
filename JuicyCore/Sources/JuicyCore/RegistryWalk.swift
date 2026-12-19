import Foundation

/// The IORegistry iteration loop, without IOKit, so it can be tested.
///
/// IOKit invalidates an iterator when the registry changes mid-walk; `next` then returns nothing, which
/// looks exactly like the end of the list. A truncated walk would report "no accessories" and evict every
/// accessory row until the next sweep, so the walk is reset and repeated while the iterator says it was
/// invalidated.
public enum RegistryWalk {
    /// - Parameters:
    ///   - next: the next element, or nil at the end (or when the iterator was invalidated).
    ///   - isValid: whether the iterator is still valid after `next` returned nil.
    ///   - reset: restarts the iterator from the top.
    ///   - maxAttempts: walks to try; if every one is invalidated, the last (partial) result is returned.
    public static func collect<T>(next: () -> T?, isValid: () -> Bool, reset: () -> Void,
                                  maxAttempts: Int = 5) -> [T] {
        var result: [T] = []
        for attempt in 1...max(1, maxAttempts) {
            result = []
            while let element = next() { result.append(element) }
            if isValid() || attempt == maxAttempts { break }
            reset()
        }
        return result
    }
}
