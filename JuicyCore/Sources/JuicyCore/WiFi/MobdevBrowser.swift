import Foundation
import dnssd

/// One device announcing itself as reachable for lockdown over the network.
/// `instance` is informational only: it embeds the Wi-Fi MAC, which private addresses randomise,
/// so it is never used to decide WHICH device this is (ADR 0001).
public struct MobdevAnnouncement: Sendable, Equatable {
    public var instance: String
    public var addresses: [String]      // numeric hosts, IPv6 link-local with %interface
    public var identifier: String?      // TXT "identifier": the advert's opaque id
    public var authTags: [Data]         // TXT "authTag", "authTag#1", ...: one per host it is paired with
    public init(instance: String, addresses: [String], identifier: String? = nil, authTags: [Data] = []) {
        self.instance = instance
        self.addresses = addresses
        self.identifier = identifier
        self.authTags = authTags
    }
}

public protocol MobdevBrowsing: Sendable {
    /// Browses Bonjour for `_apple-mobdev2._tcp` for `seconds` and returns what announced itself.
    func browse(for seconds: TimeInterval) async -> [MobdevAnnouncement]
}

/// Bonjour browse -> resolve -> address lookup through the system's dns-sd service.
public final class BonjourMobdevBrowser: MobdevBrowsing {
    public init() {}

    public func browse(for seconds: TimeInterval) async -> [MobdevAnnouncement] {
        await withCheckedContinuation { cont in
            BrowseRun().start(seconds: seconds) { cont.resume(returning: $0) }
        }
    }
}

final class BrowseRun {
    final class Item {
        let instance: String
        let interface: UInt32
        var resolveRef: DNSServiceRef?
        var addressRef: DNSServiceRef?
        var addresses: [String] = []
        var txt: [String: String] = [:]
        unowned let run: BrowseRun
        init(instance: String, interface: UInt32, run: BrowseRun) {
            self.instance = instance; self.interface = interface; self.run = run
        }
    }

    private let queue = DispatchQueue(label: "juicybar.bonjour")
    private var browseRef: DNSServiceRef?
    private var items: [Item] = []
    private var finished = false

    func start(seconds: TimeInterval, completion: @escaping @Sendable ([MobdevAnnouncement]) -> Void) {
        queue.async { [self] in
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            guard DNSServiceBrowse(&browseRef, 0, 0, "_apple-mobdev2._tcp", nil, browseCallback, ctx) == kDNSServiceErr_NoError,
                  let ref = browseRef,
                  DNSServiceSetDispatchQueue(ref, queue) == kDNSServiceErr_NoError
            else { finished = true; completion([]); return }
            queue.asyncAfter(deadline: .now() + seconds) { [self] in completion(finish()) }
        }
    }

    fileprivate func found(name: String, regtype: String, domain: String, interface: UInt32) {
        guard !finished, !items.contains(where: { $0.instance == name && $0.interface == interface }) else { return }
        let item = Item(instance: name, interface: interface, run: self)
        items.append(item)
        let ctx = Unmanaged.passUnretained(item).toOpaque()
        if DNSServiceResolve(&item.resolveRef, 0, interface, name, regtype, domain, resolveCallback, ctx) == kDNSServiceErr_NoError,
           let ref = item.resolveRef {
            DNSServiceSetDispatchQueue(ref, queue)
        }
    }

    fileprivate func resolved(_ item: Item, host: String, txt: [String: String]) {
        guard !finished, item.addressRef == nil else { return }
        item.txt = txt
        if let r = item.resolveRef { DNSServiceRefDeallocate(r); item.resolveRef = nil }
        let ctx = Unmanaged.passUnretained(item).toOpaque()
        let protocols = DNSServiceProtocol(kDNSServiceProtocol_IPv4 | kDNSServiceProtocol_IPv6)
        if DNSServiceGetAddrInfo(&item.addressRef, 0, item.interface, protocols, host, addressCallback, ctx) == kDNSServiceErr_NoError,
           let ref = item.addressRef {
            DNSServiceSetDispatchQueue(ref, queue)
        }
    }

    private func finish() -> [MobdevAnnouncement] {
        finished = true
        if let r = browseRef { DNSServiceRefDeallocate(r); browseRef = nil }
        for item in items {
            if let r = item.resolveRef { DNSServiceRefDeallocate(r); item.resolveRef = nil }
            if let r = item.addressRef { DNSServiceRefDeallocate(r); item.addressRef = nil }
        }
        var merged: [String: [Item]] = [:]
        var order: [String] = []
        for item in items where !item.addresses.isEmpty {
            if merged[item.instance] == nil { order.append(item.instance) }
            merged[item.instance, default: []].append(item)
        }
        return order.map { name in
            let group = merged[name]!
            let unique = Array(NSOrderedSet(array: group.flatMap(\.addresses))) as! [String]
            let txt = group[0].txt
            let tags = txt.filter { $0.key == "authTag" || $0.key.hasPrefix("authTag#") }
                .compactMap { Data(base64Encoded: $0.value) }
            // IPv4 first: the plainest path; link-local IPv6 stays as a fallback.
            return MobdevAnnouncement(instance: name,
                                      addresses: unique.sorted { !$0.contains(":") && $1.contains(":") },
                                      identifier: txt["identifier"], authTags: tags)
        }
    }

    /// TXT rdata: a run of length-prefixed "key=value" strings.
    static func parseTXT(_ bytes: [UInt8]) -> [String: String] {
        var out: [String: String] = [:]
        var i = 0
        while i < bytes.count {
            let n = Int(bytes[i]); i += 1
            guard i + n <= bytes.count else { break }
            if let entry = String(bytes: bytes[i..<i + n], encoding: .utf8), let eq = entry.firstIndex(of: "=") {
                out[String(entry[..<eq])] = String(entry[entry.index(after: eq)...])
            }
            i += n
        }
        return out
    }

    static func numericHost(_ sa: UnsafePointer<sockaddr>, interface: UInt32) -> String? {
        var storage = sockaddr_storage()
        memcpy(&storage, sa, min(Int(sa.pointee.sa_len), MemoryLayout<sockaddr_storage>.size))
        if storage.ss_family == sa_family_t(AF_INET6) {
            withUnsafeMutablePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { p in
                    let b = p.pointee.sin6_addr.__u6_addr.__u6_addr8
                    if b.0 == 0xfe, b.1 & 0xc0 == 0x80, p.pointee.sin6_scope_id == 0 { p.pointee.sin6_scope_id = interface }
                }
            }
        }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let length = socklen_t(storage.ss_len)
        let rc = withUnsafePointer(to: &storage) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            }
        }
        return rc == 0 ? String(cString: host) : nil
    }
}

private let browseCallback: DNSServiceBrowseReply = { _, flags, interface, error, name, regtype, domain, ctx in
    guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
          let name, let regtype, let domain, let ctx else { return }
    Unmanaged<BrowseRun>.fromOpaque(ctx).takeUnretainedValue()
        .found(name: String(cString: name), regtype: String(cString: regtype),
               domain: String(cString: domain), interface: interface)
}

private let resolveCallback: DNSServiceResolveReply = { _, _, _, error, _, host, _, txtLen, txt, ctx in
    guard error == kDNSServiceErr_NoError, let host, let ctx else { return }
    let item = Unmanaged<BrowseRun.Item>.fromOpaque(ctx).takeUnretainedValue()
    let bytes = txt.map { Array(UnsafeBufferPointer(start: $0, count: Int(txtLen))) } ?? []
    item.run.resolved(item, host: String(cString: host), txt: BrowseRun.parseTXT(bytes))
}

private let addressCallback: DNSServiceGetAddrInfoReply = { _, flags, interface, error, _, address, _, ctx in
    guard error == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0, let address, let ctx,
          let text = BrowseRun.numericHost(address, interface: interface) else { return }
    Unmanaged<BrowseRun.Item>.fromOpaque(ctx).takeUnretainedValue().addresses.append(text)
}
