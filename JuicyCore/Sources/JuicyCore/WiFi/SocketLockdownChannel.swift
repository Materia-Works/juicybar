import Foundation
import Security

/// lockdownd over a plain BSD socket, upgraded to TLS in place after StartSession.
///
/// Why not Network.framework: lockdownd starts in plaintext and switches the SAME connection to TLS
/// mid-dialogue, which NWConnection cannot do. SecureTransport can (it runs over our own read/write
/// callbacks) and, fed an identity from `TLSIdentity`, keeps the key in memory. SecureTransport is
/// deprecated by Apple but public and still shipped; it tops out at TLS 1.2, which lockdownd accepts.
///
/// Every operation is bounded by one absolute deadline for the whole conversation, so an unreachable
/// or sleeping device costs at most that long and never blocks another device's channel.
final class SocketLockdownChannel: LockdownChannel, @unchecked Sendable {
    static let lockdownPort: UInt16 = 62078
    private static let queue = DispatchQueue(label: "juicybar.lockdown-io", attributes: .concurrent)

    private var fd: Int32
    private let deadline: DispatchTime
    private var tls: SSLContext?
    private var wantsWrite = false   // which direction a would-block TLS callback is waiting on

    private init(fd: Int32, deadline: DispatchTime) {
        self.fd = fd
        self.deadline = deadline
    }

    deinit { close() }

    /// Opens a TCP connection to lockdownd at `host` (numeric, IPv6 link-local may carry `%iface`).
    /// `connectTimeout` bounds the connect; `total` bounds the whole conversation from now.
    static func connect(host: String, port: UInt16 = lockdownPort, connectTimeout: TimeInterval,
                        total: TimeInterval) async throws -> SocketLockdownChannel {
        let deadline = DispatchTime.now() + total
        return try await run {
            let fd = try openSocket(host: host, port: port,
                                    until: min(deadline, DispatchTime.now() + connectTimeout))
            return SocketLockdownChannel(fd: fd, deadline: deadline)
        }
    }

    /// Wraps a socket that is already connected to a device's lockdownd (a usbmuxd tunnel). Takes ownership
    /// of `fd`; `total` bounds the whole conversation from now.
    static func adopt(fd: Int32, total: TimeInterval) -> SocketLockdownChannel {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        return SocketLockdownChannel(fd: fd, deadline: DispatchTime.now() + total)
    }

    func exchange(_ request: [String: Any]) async throws -> [String: Any] {
        try await Self.run { [self] in
            try write(try LockdownFraming.encode(request))
            let length = try LockdownFraming.frameLength(header: try read(4))
            return try LockdownFraming.decode(body: try read(length))
        }
    }

    func startTLS(using record: PairRecord) async throws {
        let identity = try TLSIdentity.make(from: record)
        let expected = try TLSIdentity.deviceCertificateDER(of: record)
        try await Self.run { [self] in try handshake(identity: identity, expectedPeer: expected) }
    }

    func close() {
        tls = nil
        if fd >= 0 { Darwin.close(fd); fd = -1 }
    }

    // MARK: - Blocking internals (run on the I/O queue)

    private static func run<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { cont in
            queue.async { cont.resume(with: Result { try work() }) }
        }
    }

    private static func openSocket(host: String, port: UInt16, until: DispatchTime) throws -> Int32 {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        hints.ai_flags = AI_NUMERICHOST | AI_NUMERICSERV
        var found: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &found) == 0, let info = found else {
            throw LockdownError.unreachable
        }
        defer { freeaddrinfo(found) }

        let fd = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
        guard fd >= 0 else { throw LockdownError.unreachable }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        if Darwin.connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen) != 0 {
            guard errno == EINPROGRESS, (try? wait(fd, POLLOUT, until: until)) != nil else {
                Darwin.close(fd); throw LockdownError.unreachable
            }
            var err: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
            guard err == 0 else { Darwin.close(fd); throw LockdownError.unreachable }
        }
        return fd
    }

    /// Waits until `fd` is ready for `events`, or throws `.timeout` at `until`.
    private static func wait(_ fd: Int32, _ events: Int32, until: DispatchTime) throws {
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard until.uptimeNanoseconds > now else { throw LockdownError.timeout }
            let ms = Int32(min((until.uptimeNanoseconds - now) / 1_000_000 + 1, 1000))
            var p = pollfd(fd: fd, events: Int16(events), revents: 0)
            let n = poll(&p, 1, ms)
            if n > 0 {
                if p.revents & Int16(events) != 0 { return }
                throw LockdownError.connectionLost   // POLLHUP / POLLERR
            }
            if n < 0 && errno != EINTR { throw LockdownError.connectionLost }
        }
    }

    private func write(_ data: Data) throws {
        var sent = 0
        while sent < data.count {
            let n: Int = try data.withUnsafeBytes { raw in
                let ptr = raw.baseAddress! + sent
                let count = data.count - sent
                if let ctx = tls { return try tlsWrite(ctx, ptr, count) }
                return Darwin.send(fd, ptr, count, 0)
            }
            if n > 0 { sent += n; continue }
            if errno == EAGAIN || errno == EINTR { try Self.wait(fd, POLLOUT, until: deadline); continue }
            throw LockdownError.connectionLost
        }
    }

    private func read(_ count: Int) throws -> Data {
        var out = Data(count: count)
        var got = 0
        while got < count {
            let n: Int = try out.withUnsafeMutableBytes { raw in
                let ptr = raw.baseAddress! + got
                if let ctx = tls { return try tlsRead(ctx, ptr, count - got) }
                return Darwin.recv(fd, ptr, count - got, 0)
            }
            if n > 0 { got += n; continue }
            if n < 0 && (errno == EAGAIN || errno == EINTR) { try Self.wait(fd, POLLIN, until: deadline); continue }
            throw LockdownError.connectionLost
        }
        return out
    }

    // MARK: - TLS (SecureTransport over our callbacks)

    private func handshake(identity: SecIdentity, expectedPeer: Data) throws {
        guard let ctx = SSLCreateContext(nil, .clientSide, .streamType) else { throw LockdownError.tlsFailed }
        let status = [
            SSLSetIOFuncs(ctx, sslRead, sslWrite),
            SSLSetConnection(ctx, Unmanaged.passUnretained(self).toOpaque()),
            SSLSetCertificate(ctx, [identity] as CFArray),
            // The device's certificate is self-signed by the pairing, so there is no chain to validate:
            // we stop at it and pin it instead (below). What authenticates us to the device is the host key.
            SSLSetSessionOption(ctx, .breakOnServerAuth, true),
        ]
        guard status.allSatisfy({ $0 == errSecSuccess }) else { throw LockdownError.tlsFailed }

        while true {
            let s = SSLHandshake(ctx)
            switch s {
            case errSecSuccess:
                tls = ctx
                return
            case errSSLPeerAuthCompleted:
                // Fail closed: whoever answers must present exactly the certificate in the pair record.
                guard Self.peerCertificate(of: ctx) == expectedPeer else { throw LockdownError.tlsFailed }
                continue
            case errSSLWouldBlock:
                try Self.wait(fd, wantsWrite ? POLLOUT : POLLIN, until: deadline)
            default:
                throw LockdownError.tlsFailed
            }
        }
    }

    /// DER of the leaf certificate the peer presented, or nil if there is none.
    private static func peerCertificate(of ctx: SSLContext) -> Data? {
        var trust: SecTrust?
        guard SSLCopyPeerTrust(ctx, &trust) == errSecSuccess, let trust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        else { return nil }
        return SecCertificateCopyData(leaf) as Data
    }

    private func tlsRead(_ ctx: SSLContext, _ buf: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        var processed = 0
        let s = SSLRead(ctx, buf, count, &processed)
        if processed > 0 { return processed }
        switch s {
        case errSSLWouldBlock: errno = EAGAIN; return -1
        default: errno = ECONNRESET; return 0
        }
    }

    private func tlsWrite(_ ctx: SSLContext, _ buf: UnsafeRawPointer, _ count: Int) throws -> Int {
        var processed = 0
        let s = SSLWrite(ctx, buf, count, &processed)
        if processed > 0 { return processed }
        switch s {
        case errSSLWouldBlock: errno = EAGAIN; return -1
        default: errno = ECONNRESET; return 0
        }
    }

    fileprivate func rawRead(_ data: UnsafeMutableRawPointer, _ len: UnsafeMutablePointer<Int>) -> OSStatus {
        wantsWrite = false
        let want = len.pointee
        let n = Darwin.recv(fd, data, want, 0)
        if n > 0 { len.pointee = n; return n < want ? errSSLWouldBlock : errSecSuccess }
        len.pointee = 0
        if n == 0 { return errSSLClosedGraceful }
        return errno == EAGAIN || errno == EINTR ? errSSLWouldBlock : errSSLClosedAbort
    }

    fileprivate func rawWrite(_ data: UnsafeRawPointer, _ len: UnsafeMutablePointer<Int>) -> OSStatus {
        wantsWrite = true
        let want = len.pointee
        let n = Darwin.send(fd, data, want, 0)
        if n >= 0 { len.pointee = n; return n < want ? errSSLWouldBlock : errSecSuccess }
        len.pointee = 0
        return errno == EAGAIN || errno == EINTR ? errSSLWouldBlock : errSSLClosedAbort
    }
}

private let sslRead: SSLReadFunc = { conn, data, len in
    Unmanaged<SocketLockdownChannel>.fromOpaque(conn).takeUnretainedValue().rawRead(data, len)
}
private let sslWrite: SSLWriteFunc = { conn, data, len in
    Unmanaged<SocketLockdownChannel>.fromOpaque(conn).takeUnretainedValue().rawWrite(data, len)
}
