import Foundation

/// Lockdown wire format: a 4-byte big-endian length followed by an XML or binary plist.
enum LockdownFraming {
    /// Replies are tiny; anything bigger than this is not a lockdown reply.
    static let maxFrame = 4 * 1024 * 1024

    static func encode(_ message: [String: Any]) throws -> Data {
        let body = try PropertyListSerialization.data(fromPropertyList: message, format: .xml, options: 0)
        var out = Data(capacity: body.count + 4)
        withUnsafeBytes(of: UInt32(body.count).bigEndian) { out.append(contentsOf: $0) }
        out.append(body)
        return out
    }

    /// Length announced by a 4-byte header; throws when it is absurd.
    static func frameLength(header: Data) throws -> Int {
        guard header.count == 4 else { throw LockdownError.malformedReply("short frame header") }
        let n = header.reduce(0) { ($0 << 8) | Int($1) }
        guard n > 0, n <= maxFrame else { throw LockdownError.malformedReply("bad frame length") }
        return n
    }

    static func decode(body: Data) throws -> [String: Any] {
        guard let dict = (try? PropertyListSerialization.propertyList(from: body, format: nil)) as? [String: Any]
        else { throw LockdownError.malformedReply("not a plist dictionary") }
        return dict
    }
}
