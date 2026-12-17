import Foundation
import Darwin
import SystemConfiguration

public final class NetworkCollector: @unchecked Sendable {
    private struct MutableInterface {
        let bsdName: String
        var ifIndex: UInt32 = 0
        var isUp = false
        var totalRxBytes: UInt64 = 0
        var totalTxBytes: UInt64 = 0
        var linkSpeedMbps: Int?
        var ipv4Addresses: [String] = []
        var ipv6Addresses: [String] = []
        var macAddress: String?
    }

    private struct InterfaceMeta {
        let displayName: String
        let interfaceType: String
        let hardwareMac: String?
    }

    private let lock = NSLock()
    private var previousCounters: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var previousSampleTime: Date?

    public init() {}

    public func sample(now: Date = Date()) -> [NetworkInterfaceSnapshot] {
        let rawMap = readInterfacesViaGetIfAddrs()
        let stats64 = read64BitCounters()
        let scMeta = readSystemConfigurationMetadata()
        let primaryBsd = readPrimaryInterfaceName()
        let mediaActiveMap = readMediaActiveStates(for: Array(rawMap.keys))

        lock.lock()
        let prevCounters = previousCounters
        let prevTime = previousSampleTime
        let dt = prevTime.map { now.timeIntervalSince($0) } ?? 0

        var nextCounters: [String: (rx: UInt64, tx: UInt64)] = [:]
        var snapshots: [NetworkInterfaceSnapshot] = []

        for (bsdName, iface) in rawMap {
            let rx64 = stats64[iface.ifIndex]?.rx ?? iface.totalRxBytes
            let tx64 = stats64[iface.ifIndex]?.tx ?? iface.totalTxBytes
            let rawSpeed = stats64[iface.ifIndex]?.speedMbps ?? iface.linkSpeedMbps
            let speedMbps = rawSpeed.flatMap { $0 > 0 ? $0 : nil }
            nextCounters[bsdName] = (rx64, tx64)

            let meta = scMeta[bsdName]
            let classifiedType = classifyInterfaceType(bsdName: bsdName, scType: meta?.interfaceType)
            let isMediaActive = mediaActiveMap[bsdName]
            let effectiveIsUp = iface.isUp && (isMediaActive ?? true)

            let hasNonLinkLocalIp = !iface.ipv4Addresses.isEmpty
                || iface.ipv6Addresses.contains { !$0.hasPrefix("fe80:") }
            let isTunnelOrAppleVirtual = bsdName.hasPrefix("utun")
                || bsdName.hasPrefix("awdl")
                || bsdName.hasPrefix("llw")
                || bsdName.hasPrefix("nan")
                || bsdName.hasPrefix("ap")
            let shouldInclude: Bool
            if meta != nil || bsdName == "lo0" || bsdName == primaryBsd {
                shouldInclude = true
            } else if isTunnelOrAppleVirtual {
                shouldInclude = hasNonLinkLocalIp || rx64 > 0 || tx64 > 0
            } else {
                shouldInclude = hasNonLinkLocalIp
            }
            guard shouldInclude else { continue }

            var rxBps: UInt64 = 0
            var txBps: UInt64 = 0
            if let prev = prevCounters[bsdName], dt >= 0.05 {
                let dRx = rx64 >= prev.rx ? rx64 - prev.rx : 0
                let dTx = tx64 >= prev.tx ? tx64 - prev.tx : 0
                rxBps = UInt64(Double(dRx) / dt)
                txBps = UInt64(Double(dTx) / dt)
            }

            let displayName = meta?.displayName ?? fallbackDisplayName(bsdName: bsdName, type: classifiedType)
            let isPrimary = (bsdName == primaryBsd)
                || (primaryBsd == nil && effectiveIsUp && !iface.ipv4Addresses.isEmpty && bsdName != "lo0")
            let resolvedMac = meta?.hardwareMac ?? iface.macAddress

            snapshots.append(
                NetworkInterfaceSnapshot(
                    id: bsdName,
                    bsdName: bsdName,
                    displayName: displayName,
                    interfaceType: classifiedType,
                    isUp: effectiveIsUp,
                    isPrimary: isPrimary,
                    rxBytesPerSec: rxBps,
                    txBytesPerSec: txBps,
                    totalRxBytes: rx64,
                    totalTxBytes: tx64,
                    linkSpeedMbps: speedMbps,
                    ipv4Addresses: iface.ipv4Addresses,
                    ipv6Addresses: iface.ipv6Addresses,
                    macAddress: resolvedMac,
                    ssid: nil,
                    rssiDbm: nil
                )
            )
        }

        previousCounters = nextCounters
        previousSampleTime = now
        lock.unlock()

        return snapshots.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary { return lhs.isPrimary }
            if lhs.isUp != rhs.isUp { return lhs.isUp }
            let lhsVirtual = lhs.bsdName == "lo0" || lhs.bsdName.hasPrefix("utun")
            let rhsVirtual = rhs.bsdName == "lo0" || rhs.bsdName.hasPrefix("utun")
            if lhsVirtual != rhsVirtual { return !lhsVirtual }
            return lhs.bsdName < rhs.bsdName
        }
    }

    private func readInterfacesViaGetIfAddrs() -> [String: MutableInterface] {
        var ifaddrsPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrsPtr) == 0, let first = ifaddrsPtr else {
            return [:]
        }
        defer { freeifaddrs(ifaddrsPtr) }

        var map: [String: MutableInterface] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first

        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let ifa = ptr.pointee
            let name = String(cString: ifa.ifa_name)
            var entry = map[name] ?? MutableInterface(bsdName: name)

            let flags = Int32(ifa.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_RUNNING) != 0
            entry.isUp = entry.isUp || isUp

            guard let addr = ifa.ifa_addr else {
                map[name] = entry
                continue
            }

            let family = Int32(addr.pointee.sa_family)
            if family == AF_LINK {
                var sdl = sockaddr_dl()
                memcpy(&sdl, addr, min(Int(addr.pointee.sa_len), MemoryLayout<sockaddr_dl>.size))
                entry.ifIndex = UInt32(sdl.sdl_index)
                let nlen = Int(sdl.sdl_nlen)
                let alen = Int(sdl.sdl_alen)
                if alen == 6,
                   let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data),
                   Int(addr.pointee.sa_len) >= dataOffset + nlen + 6 {
                    let base = UnsafeRawPointer(addr).advanced(by: dataOffset + nlen)
                    var macBytes = [UInt8](repeating: 0, count: 6)
                    memcpy(&macBytes, base, 6)
                    let mac = macBytes.map { String(format: "%02x", $0) }.joined(separator: ":")
                    if mac != "00:00:00:00:00:00" && mac != "02:00:00:00:00:00" {
                        entry.macAddress = mac
                    }
                }
                if let dataPtr = ifa.ifa_data {
                    var ifData = if_data()
                    memcpy(&ifData, dataPtr, MemoryLayout<if_data>.size)
                    entry.totalRxBytes = UInt64(ifData.ifi_ibytes)
                    entry.totalTxBytes = UInt64(ifData.ifi_obytes)
                    if ifData.ifi_baudrate > 0 {
                        entry.linkSpeedMbps = Int(ifData.ifi_baudrate / 1_000_000)
                    }
                }
            } else if family == AF_INET {
                if let ip = formatIPv4(addr) {
                    entry.ipv4Addresses.append(ip)
                }
            } else if family == AF_INET6 {
                if let ip = formatIPv6(addr) {
                    entry.ipv6Addresses.append(ip)
                }
            }

            map[name] = entry
        }

        return map
    }

    private func read64BitCounters() -> [UInt32: (rx: UInt64, tx: UInt64, speedMbps: Int?)] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len: Int = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else {
            return [:]
        }

        var buffer = [UInt8](repeating: 0, count: len)
        guard buffer.withUnsafeMutableBytes({ raw in
            sysctl(&mib, UInt32(mib.count), raw.baseAddress, &len, nil, 0) == 0
        }) else {
            return [:]
        }

        var result: [UInt32: (rx: UInt64, tx: UInt64, speedMbps: Int?)] = [:]
        buffer.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                var hdr = if_msghdr()
                memcpy(&hdr, base.advanced(by: offset), MemoryLayout<if_msghdr>.size)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= len else { break }

                if Int32(hdr.ifm_type) == RTM_IFINFO2,
                   offset + MemoryLayout<if_msghdr2>.size <= len {
                    var msg2 = if_msghdr2()
                    memcpy(&msg2, base.advanced(by: offset), MemoryLayout<if_msghdr2>.size)
                    let speed = msg2.ifm_data.ifi_baudrate > 0
                        ? Int(msg2.ifm_data.ifi_baudrate / 1_000_000)
                        : nil
                    result[UInt32(msg2.ifm_index)] = (
                        rx: msg2.ifm_data.ifi_ibytes,
                        tx: msg2.ifm_data.ifi_obytes,
                        speedMbps: speed
                    )
                }
                offset += msgLen
            }
        }
        return result
    }

    private func readSystemConfigurationMetadata() -> [String: InterfaceMeta] {
        guard let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else {
            return [:]
        }
        var result: [String: InterfaceMeta] = [:]
        for iface in all {
            guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
            let display = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?) ?? bsd
            let scType = (SCNetworkInterfaceGetInterfaceType(iface) as String?) ?? "Other"
            let rawMac = (SCNetworkInterfaceGetHardwareAddressString(iface) as String?)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let mac = (rawMac != nil && rawMac != "00:00:00:00:00:00" && rawMac != "02:00:00:00:00:00" && !rawMac!.isEmpty)
                ? rawMac
                : nil
            result[bsd] = InterfaceMeta(displayName: display, interfaceType: scType, hardwareMac: mac)
        }
        return result
    }

    private func readMediaActiveStates(for bsdNames: [String]) -> [String: Bool] {
        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return [:] }
        defer { close(sock) }

        // _IOWR('i', 56, struct ifmediareq)
        let siocgifmedia: UInt = 0xC0000000
            | (UInt(MemoryLayout<ifmediareq>.size & 0x1FFF) << 16)
            | (UInt(0x69) << 8)
            | 56

        var activeMap: [String: Bool] = [:]
        for name in bsdNames {
            var ifr = ifmediareq()
            _ = name.withCString { cstr in
                strlcpy(&ifr.ifm_name.0, cstr, Int(IFNAMSIZ))
            }
            if ioctl(sock, siocgifmedia, &ifr) == 0,
               (ifr.ifm_status & 0x1) != 0 { // IFM_AVALID
                activeMap[name] = (ifr.ifm_status & 0x2) != 0 // IFM_ACTIVE
            }
        }
        return activeMap
    }

    private func readPrimaryInterfaceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "com.hogwatch.NetworkCollector" as CFString, nil, nil),
              let dict = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any] else {
            return nil
        }
        return dict["PrimaryInterface"] as? String
    }

    private func classifyInterfaceType(bsdName: String, scType: String?) -> String {
        if bsdName == "lo0" { return "Loopback" }
        if bsdName.hasPrefix("utun") || bsdName.hasPrefix("ipsec") || bsdName.hasPrefix("ppp") {
            return "VPN / Tunnel"
        }
        if bsdName.hasPrefix("awdl") || bsdName.hasPrefix("llw") {
            return "Apple Wireless Direct"
        }
        if bsdName.hasPrefix("bridge") { return "Bridge" }
        if bsdName.hasPrefix("ap") { return "Access Point" }
        if let scType {
            if scType == (kSCNetworkInterfaceTypeIEEE80211 as String) { return "Wi-Fi" }
            if scType == (kSCNetworkInterfaceTypeEthernet as String) { return "Ethernet" }
            if scType.localizedCaseInsensitiveContains("thunderbolt") { return "Thunderbolt" }
            return scType
        }
        if bsdName.hasPrefix("en") { return "Ethernet" }
        return "Virtual"
    }

    private func fallbackDisplayName(bsdName: String, type: String) -> String {
        if bsdName == "lo0" { return "Loopback (lo0)" }
        if bsdName.hasPrefix("utun") { return "Tunnel (\(bsdName))" }
        return "\(type) (\(bsdName))"
    }

    private func formatIPv4(_ addr: UnsafePointer<sockaddr>) -> String? {
        var sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else {
            return nil
        }
        return String(cString: buf)
    }

    private func formatIPv6(_ addr: UnsafePointer<sockaddr>) -> String? {
        var sin6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
        var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &sin6.sin6_addr, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil else {
            return nil
        }
        return String(cString: buf)
    }
}
