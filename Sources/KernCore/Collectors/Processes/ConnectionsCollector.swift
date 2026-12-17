import CKernDarwin
import Foundation

public struct ConnectionsCollector: Sendable {
    private struct DedupKey: Hashable {
        let pid: Int32
        let fd: Int32
        let proto: SocketProtocol
    }

    private struct EndpointKey: Hashable {
        let pid: Int32
        let proto: SocketProtocol
        let localAddress: String
        let localPort: UInt16
        let remoteAddress: String
        let remotePort: UInt16
    }

    public init() {}

    public func collect(includeLsofFallback: Bool = true) -> [ConnectionItem] {
        var results: [ConnectionItem] = []
        var seenFdKeys = Set<DedupKey>()
        var seenEndpoints = Set<EndpointKey>()

        for pid in DarwinProcessProbe.listAllPids() where pid > 0 {
            let fds = DarwinProcessProbe.openFds(pid: pid, maxCount: 2048)
            guard !fds.items.isEmpty else { continue }
            let procName: String
            if let bsd = DarwinProcessProbe.bsdInfo(pid: pid) {
                let execPath = DarwinProcessProbe.executablePath(pid: pid)
                procName = DarwinProcessProbe.processName(from: bsd, executablePath: execPath)
            } else {
                procName = "pid \(pid)"
            }

            for fd in fds.items where fd.kind == Int32(KD_FD_SOCKET.rawValue) {
                guard let proto = mapProtocol(fd.socket_family) else { continue }
                let localAddr = normalizedAddr(
                    DarwinProcessProbe.string(fromCCharTuple: fd.local_addr),
                    isV6: proto == .tcp6 || proto == .udp6
                )
                let remoteAddr = DarwinProcessProbe.string(fromCCharTuple: fd.remote_addr)
                if fd.local_port == 0 && fd.remote_port == 0 && (localAddr == "0.0.0.0" || localAddr == "::") {
                    continue
                }

                let state: SocketState
                if proto == .tcp || proto == .tcp6 {
                    state = LaunchdStateReader.mapTcpState(fd.tcp_state)
                } else {
                    state = .unknown
                }

                let item = ConnectionItem(
                    pid: pid,
                    processName: procName,
                    protocolKind: proto,
                    state: state,
                    localAddress: localAddr,
                    localPort: fd.local_port,
                    remoteAddress: remoteAddr,
                    remotePort: fd.remote_port,
                    fd: fd.fd
                )
                let fdKey = DedupKey(pid: pid, fd: fd.fd, proto: proto)
                if seenFdKeys.insert(fdKey).inserted {
                    seenEndpoints.insert(EndpointKey(
                        pid: pid,
                        proto: proto,
                        localAddress: localAddr,
                        localPort: fd.local_port,
                        remoteAddress: remoteAddr,
                        remotePort: fd.remote_port
                    ))
                    results.append(item)
                }
            }
        }

        if includeLsofFallback {
            let lsofItems = collectViaLsof()
            for item in lsofItems {
                let fdKey = DedupKey(pid: item.pid, fd: item.fd, proto: item.protocolKind)
                let epKey = EndpointKey(
                    pid: item.pid,
                    proto: item.protocolKind,
                    localAddress: item.localAddress,
                    localPort: item.localPort,
                    remoteAddress: item.remoteAddress,
                    remotePort: item.remotePort
                )
                if seenFdKeys.insert(fdKey).inserted && seenEndpoints.insert(epKey).inserted {
                    results.append(item)
                }
            }
        }

        return results.sorted {
            if $0.pid != $1.pid { return $0.pid < $1.pid }
            if $0.localPort != $1.localPort { return $0.localPort < $1.localPort }
            return $0.fd < $1.fd
        }
    }

    private func collectViaLsof() -> [ConnectionItem] {
        let res = ProcessSubprocessRunner.run(
            executablePath: "/usr/sbin/lsof",
            arguments: ["-nP", "-i", "-F", "pcnPtT"],
            timeout: 2.5
        )
        guard !res.timedOut, !res.stdout.isEmpty else { return [] }
        return Self.parseLsofOutput(res.stdout)
    }

    static func parseLsofOutput(_ output: String) -> [ConnectionItem] {
        var items: [ConnectionItem] = []

        var pid: Int32 = 0
        var procName = ""
        var fd: Int32 = -1
        var ipType = ""
        var protoRaw = ""
        var nameField = ""
        var tcpStateRaw = ""

        func flushSocket() {
            guard pid > 0, fd >= 0, !nameField.isEmpty else {
                fd = -1
                ipType = ""
                protoRaw = ""
                nameField = ""
                tcpStateRaw = ""
                return
            }

            let isV6 = ipType.uppercased() == "IPV6"
            let proto: SocketProtocol?
            switch protoRaw.uppercased() {
            case "TCP": proto = isV6 ? .tcp6 : .tcp
            case "UDP": proto = isV6 ? .udp6 : .udp
            default: proto = nil
            }

            if let proto, let parsed = parseEndpointPair(nameField, isV6: isV6) {
                let state: SocketState
                if proto == .tcp || proto == .tcp6 {
                    state = tcpStateRaw.isEmpty ? .unknown : LaunchdStateReader.mapLsofTcpState(tcpStateRaw)
                } else {
                    state = .unknown
                }

                items.append(ConnectionItem(
                    pid: pid,
                    processName: procName.isEmpty ? "pid \(pid)" : procName,
                    protocolKind: proto,
                    state: state,
                    localAddress: parsed.localAddress,
                    localPort: parsed.localPort,
                    remoteAddress: parsed.remoteAddress,
                    remotePort: parsed.remotePort,
                    fd: fd
                ))
            }

            fd = -1
            ipType = ""
            protoRaw = ""
            nameField = ""
            tcpStateRaw = ""
        }

        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let tag = rawLine.first else { continue }
            let val = String(rawLine.dropFirst())
            switch tag {
            case "p":
                flushSocket()
                pid = Int32(val) ?? 0
                procName = ""
            case "c":
                procName = val
            case "f":
                flushSocket()
                let digits = val.prefix { $0.isNumber }
                fd = Int32(digits) ?? -1
            case "t":
                ipType = val
            case "P":
                protoRaw = val
            case "n":
                nameField = val
            case "T":
                if val.hasPrefix("ST=") {
                    tcpStateRaw = String(val.dropFirst(3))
                }
            default:
                break
            }
        }
        flushSocket()
        return items
    }

    private func mapProtocol(_ family: Int32) -> SocketProtocol? {
        switch family {
        case Int32(KD_SOCK_TCP4.rawValue): return .tcp
        case Int32(KD_SOCK_TCP6.rawValue): return .tcp6
        case Int32(KD_SOCK_UDP4.rawValue): return .udp
        case Int32(KD_SOCK_UDP6.rawValue): return .udp6
        default: return nil
        }
    }

    private func normalizedAddr(_ addr: String, isV6: Bool) -> String {
        if addr.isEmpty {
            return isV6 ? "::" : "0.0.0.0"
        }
        return addr
    }

    private static func parseEndpointPair(
        _ raw: String,
        isV6: Bool
    ) -> (localAddress: String, localPort: UInt16, remoteAddress: String, remotePort: UInt16)? {
        let parts = raw.components(separatedBy: "->")
        guard let local = parseHostPort(parts[0], isV6: isV6) else { return nil }
        if parts.count >= 2, let remote = parseHostPort(parts[1], isV6: isV6) {
            return (local.host, local.port, remote.host, remote.port)
        }
        return (local.host, local.port, "", 0)
    }

    private static func parseHostPort(_ endpoint: String, isV6: Bool) -> (host: String, port: UInt16)? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "*:*" {
            return (isV6 ? "::" : "0.0.0.0", 0)
        }
        guard let colonIdx = trimmed.lastIndex(of: ":") else {
            return (trimmed, 0)
        }

        var host = String(trimmed[..<colonIdx])
        let portStr = String(trimmed[trimmed.index(after: colonIdx)...])
        if host.hasPrefix("[") && host.hasSuffix("]") {
            host = String(host.dropFirst().dropLast())
        }
        if host == "*" {
            host = isV6 ? "::" : "0.0.0.0"
        }
        let port = portStr == "*" ? 0 : (UInt16(portStr) ?? 0)
        return (host, port)
    }
}
