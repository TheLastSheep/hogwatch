import Foundation
import CKernDarwin

public final class MemoryCollector: Sendable {
    public init() {}

    public func sample() -> MemorySnapshot {
        var vm = KdVmStats()
        guard kd_vm_stats(&vm) else {
            let fallbackTotal = SysctlReader.uint64("hw.memsize") ?? 0
            return MemorySnapshot(totalBytes: fallbackTotal, freeBytes: fallbackTotal)
        }

        let totalBytes = vm.total_ram_bytes > 0
            ? vm.total_ram_bytes
            : (SysctlReader.uint64("hw.memsize") ?? 0)
        let activeBytes = vm.active_bytes
        let wiredBytes = vm.wired_bytes
        let compressedBytes = vm.compressed_bytes
        let compressedSavingsBytes = vm.compressed_uncompressed_bytes > vm.compressed_bytes
            ? vm.compressed_uncompressed_bytes - vm.compressed_bytes
            : 0
        let modifiedBytes = vm.inactive_bytes
        let cachedBytes = vm.external_bytes + vm.purgeable_bytes
        let freeBytes = vm.free_bytes

        // Match macOS Activity Monitor "Memory Used": App Memory + Wired + Compressed.
        let appMemoryBytes = vm.internal_bytes > vm.purgeable_bytes
            ? vm.internal_bytes - vm.purgeable_bytes
            : vm.internal_bytes
        let computedUsed = appMemoryBytes > 0
            ? appMemoryBytes + wiredBytes + compressedBytes
            : activeBytes + wiredBytes + compressedBytes
        let usedBytes = totalBytes > 0 ? min(totalBytes, computedUsed) : computedUsed

        let pressure = resolvePressureLevel(vmLevel: vm.memory_pressure_level)

        return MemorySnapshot(
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            activeBytes: activeBytes,
            wiredBytes: wiredBytes,
            compressedBytes: compressedBytes,
            compressedSavingsBytes: compressedSavingsBytes,
            modifiedBytes: modifiedBytes,
            cachedBytes: cachedBytes,
            freeBytes: freeBytes,
            swapUsedBytes: vm.swap_used_bytes,
            swapTotalBytes: vm.swap_total_bytes,
            pressureLevel: pressure
        )
    }

    private func resolvePressureLevel(vmLevel: UInt32) -> MemoryPressureLevel {
        switch vmLevel {
        case 4:
            return .critical
        case 2:
            return .warning
        case 1:
            return .normal
        default:
            if let statusLevel = SysctlReader.int("kern.memorystatus_level") {
                if statusLevel <= 10 { return .critical }
                if statusLevel <= 25 { return .warning }
            }
            return .normal
        }
    }
}
