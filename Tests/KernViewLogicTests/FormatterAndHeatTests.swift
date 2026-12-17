import KernCore
import Foundation
import Testing
@testable import KernViewLogic

@Suite("Formatters & HeatScale")
struct FormatterAndHeatTests {
    @Test func byteFormattingModes() {
        #expect(Formatters.formatBytes(0, unit: .binary) == "0 B")
        #expect(Formatters.formatBytes(0, unit: .iec) == "0 B")
        #expect(Formatters.formatBytes(0, unit: .decimal) == "0 B")

        #expect(Formatters.formatBytes(512, unit: .iec) == "512 B")
        #expect(Formatters.formatBytes(52 * 1024, unit: .binary) == "52 KB")
        #expect(Formatters.formatBytes(52 * 1024, unit: .iec) == "52 KiB")
        #expect(Formatters.formatBytes(52 * 1000, unit: .decimal) == "52 KB")

        let twoGigBinary: UInt64 = 2 * 1024 * 1024 * 1024
        #expect(Formatters.formatBytes(twoGigBinary, unit: .binary) == "2.00 GB")
        #expect(Formatters.formatBytes(twoGigBinary, unit: .iec) == "2.00 GiB")
        #expect(Formatters.formatBytes(2_000_000_000, unit: .decimal) == "2.00 GB")

        let thirtyTwoGig: UInt64 = 32 * 1024 * 1024 * 1024
        #expect(Formatters.formatBytes(thirtyTwoGig, unit: .binary) == "32.0 GB")
        #expect(Formatters.formatBytes(thirtyTwoGig, unit: .iec) == "32.0 GiB")
    }

    @Test func rateFormattingByteAndBitModes() {
        #expect(Formatters.formatByteRate(0, unit: .binary) == "0 B/s")
        #expect(Formatters.formatByteRate(15.3 * 1024 * 1024, unit: .binary) == "15.3 MB/s")
        #expect(Formatters.formatByteRate(15.3 * 1024 * 1024, unit: .iec) == "15.3 MiB/s")
        #expect(Formatters.formatByteRate(15.3 * 1000 * 1000, unit: .decimal) == "15.3 MB/s")

        // Bit rate is always 1000-based
        #expect(Formatters.formatBitRate(0) == "0 bps")
        #expect(Formatters.formatBitRate(100) == "800 bps")
        #expect(Formatters.formatBitRate(125_000) == "1.0 Mbps")
        #expect(Formatters.formatBitRate(12_500_000) == "100.0 Mbps")
        #expect(Formatters.formatBitRate(125_000_000) == "1.00 Gbps")

        #expect(
            Formatters.formatNetworkRate(125_000, byteUnit: .iec, netUnit: .bitsPerSec) == "1.0 Mbps"
        )
        #expect(
            Formatters.formatNetworkRate(1024 * 1024, byteUnit: .iec, netUnit: .bytesPerSec) == "1.0 MiB/s"
        )
    }

    @Test func percentSensorsUptimeAndCeilings() {
        #expect(Formatters.formatPercent(0) == "0%")
        #expect(Formatters.formatPercent(0.02) == "0%")
        #expect(Formatters.formatPercent(1.4) == "1.4%")
        #expect(Formatters.formatPercent(9.96) == "10%")
        #expect(Formatters.formatPercent(41.2) == "41%")

        #expect(Formatters.formatCpuSpeed(3.94) == "3.94 GHz")
        #expect(Formatters.formatCpuSpeed(0) == "-- GHz")

        #expect(Formatters.formatWatts(nil) == "--")
        #expect(Formatters.formatWatts(4.5) == "4.5 W")
        #expect(Formatters.formatWatts(88.0) == "88 W")

        #expect(Formatters.formatTemp(nil) == "--")
        #expect(Formatters.formatTemp(52) == "52 °C")
        #expect(Formatters.formatTemp(52, fahrenheit: true) == "126 °F")

        #expect(Formatters.formatUptime(5 * 86_400 + 14 * 3_600, lang: .zhHans) == "5 天 14 小时")
        #expect(Formatters.formatUptime(5 * 86_400 + 14 * 3_600, lang: .en) == "5d 14h")
        #expect(Formatters.formatUptime(45 * 60, lang: .zhHans) == "45 分钟")
        #expect(Formatters.formatUptime(45 * 60, lang: .en) == "45m")

        let mib = 1024.0 * 1024.0
        #expect(Formatters.rateCeiling(for: 0) == 1 * mib)
        #expect(Formatters.rateCeiling(for: 22.7 * mib) == 50 * mib)
        #expect(Formatters.rateCeiling(for: 80 * mib) == 100 * mib)
        #expect(Formatters.rateCeiling(for: 250 * mib) == 500 * mib)
        #expect(Formatters.rateCeiling(for: 700 * mib) == 1024 * mib)
    }

    @Test func heatScaleThresholdsAndTieBreakers() {
        #expect(HeatScale.cpuHeat(0.5) == 0)
        #expect(HeatScale.cpuHeat(2.4) > 0)
        #expect(HeatScale.cpuHeat(11.0) > HeatScale.cpuHeat(2.4))
        #expect(HeatScale.cpuHeat(150.0) == 1.0)

        let ram32GB: UInt64 = 32 * 1024 * 1024 * 1024
        #expect(HeatScale.memoryHeat(120 * 1024 * 1024, totalSystemBytes: ram32GB) == 0)
        let medHeat = HeatScale.memoryHeat(2 * 1024 * 1024 * 1024, totalSystemBytes: ram32GB)
        let highHeat = HeatScale.memoryHeat(8 * 1024 * 1024 * 1024, totalSystemBytes: ram32GB)
        #expect(medHeat > 0.2 && medHeat < 0.8)
        #expect(highHeat == 1.0)

        #expect(HeatScale.diskRateHeat(500_000) == 0)
        #expect(HeatScale.diskRateHeat(20 * 1024 * 1024) > 0.3)
        #expect(HeatScale.networkRateHeat(100_000) == 0)
        #expect(HeatScale.networkRateHeat(15 * 1024 * 1024) > 0.3)
        #expect(HeatScale.gpuHeat(1.1) == 0)
        #expect(HeatScale.gpuHeat(42.0) > 0.5)

        let p1 = ProcessInfoItem(pid: 101, name: "Alpha", cpuPercent: 0, memoryBytes: 500)
        let p2 = ProcessInfoItem(pid: 102, name: "Beta", cpuPercent: 0, memoryBytes: 2_000)
        let descCpu = ProcessSortDescriptor(column: .cpu, ascending: false)
        // Both have 0% CPU -> tie-breaker picks higher memory first (p2 before p1)
        #expect(descCpu.areInIncreasingOrder(p2, p1))
        #expect(!descCpu.areInIncreasingOrder(p1, p2))

        let totals = ProcessColumnTotals.compute(from: [p1, p2])
        #expect(totals.processCount == 2)
        #expect(totals.memoryBytes == 2_500)
    }

    @Test func compactTableFormattingAndDecimalRateCeilings() {
        #expect(Formatters.formatTableBytes(0, unit: .iec) == "0")
        #expect(Formatters.formatTableBytes(1024 * 1024, unit: .binary) == "1.0 MB")
        #expect(Formatters.formatTableRate(0, byteUnit: .iec, netUnit: .bytesPerSec) == "0")
        #expect(Formatters.formatTableRate(125_000, byteUnit: .iec, netUnit: .bitsPerSec) == "1.0 Mbps")

        let decMB = 1_000_000.0
        #expect(Formatters.rateCeiling(for: 4 * decMB, unit: .decimal) == 5 * decMB)
        #expect(Formatters.rateCeiling(for: 200_000 * decMB, unit: .decimal) >= 200_000 * decMB)
    }
}
