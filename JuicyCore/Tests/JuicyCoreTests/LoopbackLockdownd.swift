import Foundation
import Security
@testable import JuicyCore

/// Test double: a lockdownd stand-in on 127.0.0.1. Speaks the framed plist protocol, and can switch
/// the same connection to TLS (server side) after a reply that says `EnableSessionSSL`.
final class LoopbackLockdownd: @unchecked Sendable {
    private(set) var port: UInt16 = 0
    private(set) var clientPresentedCertificate: Bool?
    private var listener: Int32
    private let silent, dropAfterRequest: Bool
    private let rawReply: Data?
    private let identity: SecIdentity?
    private let handler: @Sendable ([String: Any]) -> [String: Any]

    /// `rawReply`: hostile peer, answers the first request with these bytes instead of a frame.
    init(silent: Bool = false, dropAfterRequest: Bool = false, rawReply: Data? = nil, tlsIdentity: SecIdentity? = nil,
         handler: @escaping @Sendable ([String: Any]) -> [String: Any]) throws {
        self.silent = silent; self.dropAfterRequest = dropAfterRequest; self.rawReply = rawReply
        self.identity = tlsIdentity; self.handler = handler
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = UInt32(0x7f000001).bigEndian
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        precondition(bound == 0 && Darwin.listen(listener, 4) == 0, "loopback listener")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(listener, $0, &len) }
        }
        port = UInt16(bigEndian: addr.sin_port)
        let fd = listener
        DispatchQueue.global().async { [self] in
            let c = accept(fd, nil, nil)
            if c >= 0 { serve(c); close(c) }
        }
    }

    func stop() { close(listener); listener = -1 }

    // MARK: -

    private func serve(_ fd: Int32) {
        var ctx: SSLContext?
        while true {
            guard let request = readFrame(fd, ctx) else { return }
            if dropAfterRequest { return }
            if silent { Thread.sleep(forTimeInterval: 3); return }
            if let rawReply { _ = writeAll(fd, ctx, rawReply); Thread.sleep(forTimeInterval: 3); return }
            let reply = handler(request)
            guard let frame = try? LockdownFraming.encode(reply), writeAll(fd, ctx, frame) else { return }
            if reply["EnableSessionSSL"] as? Bool == true, let identity {
                ctx = handshake(fd, identity)
                if ctx == nil { return }
            }
        }
    }

    private func readFrame(_ fd: Int32, _ ctx: SSLContext?) -> [String: Any]? {
        guard let head = readExactly(fd, ctx, 4), let n = try? LockdownFraming.frameLength(header: head),
              let body = readExactly(fd, ctx, n) else { return nil }
        return try? LockdownFraming.decode(body: body)
    }

    private func readExactly(_ fd: Int32, _ ctx: SSLContext?, _ n: Int) -> Data? {
        var out = Data(count: n)
        var got = 0
        while got < n {
            let r: Int = out.withUnsafeMutableBytes { raw in
                if let ctx {
                    var processed = 0
                    let s = SSLRead(ctx, raw.baseAddress! + got, n - got, &processed)
                    return s == errSecSuccess || processed > 0 ? processed : -1
                }
                return recv(fd, raw.baseAddress! + got, n - got, 0)
            }
            if r <= 0 { return nil }
            got += r
        }
        return out
    }

    private func writeAll(_ fd: Int32, _ ctx: SSLContext?, _ data: Data) -> Bool {
        var sent = 0
        while sent < data.count {
            let r: Int = data.withUnsafeBytes { raw in
                if let ctx {
                    var processed = 0
                    let s = SSLWrite(ctx, raw.baseAddress! + sent, data.count - sent, &processed)
                    return s == errSecSuccess || processed > 0 ? processed : -1
                }
                return send(fd, raw.baseAddress! + sent, data.count - sent, 0)
            }
            if r <= 0 { return false }
            sent += r
        }
        return true
    }

    private func handshake(_ fd: Int32, _ identity: SecIdentity) -> SSLContext? {
        guard let ctx = SSLCreateContext(nil, .serverSide, .streamType) else { return nil }
        let box = UnsafeMutablePointer<Int32>.allocate(capacity: 1)   // lives as long as the test process
        box.pointee = fd
        SSLSetIOFuncs(ctx, { c, d, l in
            let fd = c.assumingMemoryBound(to: Int32.self).pointee
            var got = 0
            while got < l.pointee {
                let n = recv(fd, d + got, l.pointee - got, 0)
                if n <= 0 { l.pointee = got; return errSSLClosedAbort }
                got += n
            }
            return errSecSuccess
        }, { c, d, l in
            let fd = c.assumingMemoryBound(to: Int32.self).pointee
            var sent = 0
            while sent < l.pointee {
                let n = send(fd, d + sent, l.pointee - sent, 0)
                if n <= 0 { l.pointee = sent; return errSSLClosedAbort }
                sent += n
            }
            return errSecSuccess
        })
        SSLSetConnection(ctx, box)
        SSLSetCertificate(ctx, [identity] as CFArray)
        SSLSetClientSideAuthenticate(ctx, .tryAuthenticate)
        SSLSetSessionOption(ctx, .breakOnClientAuth, true)
        while true {
            let s = SSLHandshake(ctx)
            if s == errSecSuccess { return ctx }
            if s == errSSLPeerAuthCompleted {
                var trust: SecTrust?
                clientPresentedCertificate = SSLCopyPeerTrust(ctx, &trust) == errSecSuccess
                    && trust.map { SecTrustGetCertificateCount($0) > 0 } == true
                continue
            }
            return nil
        }
    }
}
