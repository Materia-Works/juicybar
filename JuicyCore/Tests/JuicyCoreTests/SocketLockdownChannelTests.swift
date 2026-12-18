import XCTest
@testable import JuicyCore

/// Real sockets on loopback. The server is a stand-in lockdownd (plaintext, then TLS in place).
final class SocketLockdownChannelTests: XCTestCase {
    func testPlainExchangeRoundTrip() async throws {
        let server = try LoopbackLockdownd { _ in ["Request": "QueryType", "Type": "com.apple.mobile.lockdown"] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 5)
        defer { channel.close() }
        let reply = try await channel.exchange(["Request": "QueryType"])
        XCTAssertEqual(reply["Type"] as? String, "com.apple.mobile.lockdown")
    }

    func testSilentDeviceTimesOutAtTheDeadline() async throws {
        let server = try LoopbackLockdownd(silent: true) { _ in [:] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 0.4)
        defer { channel.close() }
        let start = Date()
        do {
            _ = try await channel.exchange(["Request": "QueryType"])
            XCTFail("expected a timeout")
        } catch { XCTAssertEqual(error as? LockdownError, .timeout) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testClosedPortIsUnreachable() async throws {
        let server = try LoopbackLockdownd { _ in [:] }
        let port = server.port
        server.stop()
        do {
            _ = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: port, connectTimeout: 1, total: 2)
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LockdownError, .unreachable) }
    }

    func testConnectionDroppedMidReplyIsConnectionLost() async throws {
        let server = try LoopbackLockdownd(dropAfterRequest: true) { _ in [:] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 3)
        defer { channel.close() }
        do {
            _ = try await channel.exchange(["Request": "QueryType"])
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LockdownError, .connectionLost) }
    }

    /// The same connection switches from plaintext to TLS in place, presenting the host identity that
    /// was built in memory from the PEM pair record.
    func testUpgradesToTLSInPlaceAndPresentsTheHostCertificate() async throws {
        let server = try LoopbackLockdownd(tlsIdentity: try TLSIdentity.make(from: Synthetic.record())) { request in
            request["Request"] as? String == "StartSession"
                ? ["Request": "StartSession", "SessionID": "S", "EnableSessionSSL": true]
                : ["Request": "GetValue", "Value": ["BatteryCurrentCapacity": 77]]
        }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 8)
        defer { channel.close() }
        let session = try await channel.exchange(["Request": "StartSession"])
        XCTAssertEqual(session["EnableSessionSSL"] as? Bool, true)
        try await channel.startTLS(using: Synthetic.record())
        let battery = try await channel.exchange(["Request": "GetValue"])
        XCTAssertEqual((battery["Value"] as? [String: Any])?["BatteryCurrentCapacity"] as? Int, 77)
        XCTAssertEqual(server.clientPresentedCertificate, true)
    }

    /// Hostile peer: a header announcing a huge frame is refused at once, without waiting for (or
    /// allocating) the announced body.
    func testAbsurdFrameLengthFromThePeerIsMalformedAndImmediate() async throws {
        let server = try LoopbackLockdownd(rawReply: Data([0xff, 0xff, 0xff, 0xff])) { _ in [:] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 5)
        defer { channel.close() }
        let start = Date()
        do {
            _ = try await channel.exchange(["Request": "QueryType"])
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LockdownError, .malformedReply("bad frame length")) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }

    /// Hostile peer: a well-formed frame whose body is not a plist dictionary.
    func testNonPlistBodyFromThePeerIsMalformed() async throws {
        let server = try LoopbackLockdownd(rawReply: Data([0, 0, 0, 4]) + Data("junk".utf8)) { _ in [:] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 5)
        defer { channel.close() }
        do {
            _ = try await channel.exchange(["Request": "QueryType"])
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LockdownError, .malformedReply("not a plist dictionary")) }
    }

    /// A peer that asks for TLS but then does not speak it: the upgrade fails closed, and quickly.
    func testPeerThatAsksForTLSButDoesNotSpeakItFailsClosed() async throws {
        let server = try LoopbackLockdownd { _ in ["Request": "StartSession", "SessionID": "S", "EnableSessionSSL": true] }
        let channel = try await SocketLockdownChannel.connect(host: "127.0.0.1", port: server.port, connectTimeout: 2, total: 5)
        defer { channel.close() }
        _ = try await channel.exchange(["Request": "StartSession"])
        let start = Date()
        do {
            try await channel.startTLS(using: Synthetic.record())
            XCTFail("expected the TLS upgrade to fail")
        } catch { XCTAssertEqual(error as? LockdownError, .tlsFailed) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }
}
