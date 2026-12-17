import KernCore
import Foundation
import Testing
@testable import KernViewLogic

@Suite("HistoryBucketer")
struct HistoryBucketerTests {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeFrame(offset: TimeInterval, cpu: Double, mem: Double = 40) -> HistoryFrame {
        HistoryFrame(
            timestamp: baseDate.addingTimeInterval(offset),
            cpu: cpu,
            cpuMax: cpu + 10,
            kernelCpu: cpu * 0.2,
            memUsedPct: mem,
            memUsedBytes: 8_000_000_000
        )
    }

    @Test func detectGapsFindsSleepAndBoundaryGapsBeyondDoubleInterval() {
        let frames = [
            makeFrame(offset: 0, cpu: 10),
            makeFrame(offset: 5, cpu: 12),
            makeFrame(offset: 15, cpu: 14), // exactly 2x interval (10s): NOT a gap
            makeFrame(offset: 75, cpu: 20)  // 60s gap (> 10s): IS a gap
        ]

        let gaps = HistoryBucketer.detectGaps(
            frames: frames,
            expectedIntervalSeconds: 5,
            rangeStart: baseDate.addingTimeInterval(-30),
            rangeEnd: baseDate.addingTimeInterval(105)
        )

        #expect(gaps.count == 3)
        #expect(gaps[0].durationSeconds == 30)
        #expect(gaps[1].startTime == baseDate.addingTimeInterval(15))
        #expect(gaps[1].endTime == baseDate.addingTimeInterval(75))
        #expect(gaps[1].durationSeconds == 60)
        #expect(gaps[2].durationSeconds == 30)
    }

    @Test func downsamplePreservesMinAvgMaxPerBucketAndSkipsEmptyBuckets() {
        let frames = [
            makeFrame(offset: 0, cpu: 10),
            makeFrame(offset: 2, cpu: 30),
            makeFrame(offset: 4, cpu: 20),
            // bucket 1 (5..10s) intentionally empty
            makeFrame(offset: 11, cpu: 50),
            makeFrame(offset: 14, cpu: 90)
        ]

        let series = HistoryBucketer.downsample(
            frames: frames,
            metric: .cpu,
            bucketCount: 3,
            rangeStart: baseDate,
            rangeEnd: baseDate.addingTimeInterval(15)
        )

        #expect(series.count == 2)
        #expect(series[0].minValue == 10)
        #expect(series[0].avgValue == 20)
        #expect(series[0].maxValue == 30)
        #expect(series[0].sampleCount == 3)

        #expect(series[1].minValue == 50)
        #expect(series[1].avgValue == 70)
        #expect(series[1].maxValue == 90)
        #expect(series[1].sampleCount == 2)
    }

    @Test func heatmap30dProduces720CellsWithMergedAggregates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let refDay = calendar.date(from: DateComponents(year: 2026, month: 5, day: 30, hour: 15))!
        let todayStart = calendar.startOfDay(for: refDay)
        let fiveDaysAgo = calendar.date(byAdding: .day, value: -5, to: todayStart)!
        let fortyDaysAgo = calendar.date(byAdding: .day, value: -40, to: todayStart)!

        let aggregates = [
            HourlyHeatmapCell(
                dayStart: fiveDaysAgo, hour: 10,
                avgCpu: 20, maxCpu: 40, avgMemoryPct: 50, sampleCount: 10
            ),
            HourlyHeatmapCell(
                dayStart: fiveDaysAgo, hour: 10,
                avgCpu: 50, maxCpu: 85, avgMemoryPct: 70, sampleCount: 10
            ),
            HourlyHeatmapCell(
                dayStart: fortyDaysAgo, hour: 3,
                avgCpu: 99, maxCpu: 99, avgMemoryPct: 99, sampleCount: 5
            )
        ]

        let matrix = HistoryBucketer.buildHeatmapMatrix30d(
            aggregates: aggregates,
            referenceDate: refDay,
            calendar: calendar
        )
        #expect(matrix.count == 30)
        #expect(matrix.allSatisfy { $0.count == 24 })

        let flat = HistoryBucketer.buildHeatmap30d(
            aggregates: aggregates,
            referenceDate: refDay,
            calendar: calendar
        )
        #expect(flat.count == 720)

        // Day index 24 is 5 days before index 29 (today)
        let mergedCell = matrix[24][10]
        #expect(mergedCell.sampleCount == 20)
        #expect(abs(mergedCell.avgCpu - 35.0) < 0.001)
        #expect(mergedCell.maxCpu == 85.0)
        #expect(abs(mergedCell.avgMemoryPct - 60.0) < 0.001)

        // Empty hour slot stays zeroed
        #expect(matrix[29][0].sampleCount == 0)
        #expect(matrix[29][0].avgCpu == 0)
    }

    @Test func unsortedFramesOptionalMetricsAndFrameHeatmap() {
        // Out-of-order frames and optional cpuTemp nil handling
        let unsorted = [
            HistoryFrame(
                timestamp: baseDate.addingTimeInterval(20),
                cpu: 40, cpuMax: 50, kernelCpu: 5, cpuTemp: 60,
                memUsedPct: 50, memUsedBytes: 8_000_000_000
            ),
            HistoryFrame(
                timestamp: baseDate,
                cpu: 10, cpuMax: 15, kernelCpu: 2, cpuTemp: nil,
                memUsedPct: 45, memUsedBytes: 7_000_000_000
            )
        ]
        let gaps = HistoryBucketer.detectGaps(frames: unsorted, expectedIntervalSeconds: 5)
        #expect(gaps.count == 1)
        #expect(gaps[0].durationSeconds == 20)

        let multi = HistoryBucketer.downsampleMultiple(
            frames: unsorted,
            metrics: [.cpu, .cpuTemp],
            bucketCount: 2,
            rangeStart: baseDate,
            rangeEnd: baseDate.addingTimeInterval(30)
        )
        #expect(multi[.cpu]?.count == 2)
        #expect(multi[.cpuTemp]?.count == 1)
        #expect(multi[.cpuTemp]?.first?.avgValue == 60)

        // Empty frames over wide window produces one gap
        let emptyGaps = HistoryBucketer.detectGaps(
            frames: [],
            expectedIntervalSeconds: 5,
            rangeStart: baseDate,
            rangeEnd: baseDate.addingTimeInterval(120)
        )
        #expect(emptyGaps.count == 1)
        #expect(emptyGaps[0].durationSeconds == 120)

        // Direct frame -> 30d heatmap convenience overload
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let ref = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12))!
        let f1 = HistoryFrame(
            timestamp: ref.addingTimeInterval(-600),
            cpu: 25, cpuMax: 40, kernelCpu: 5, memUsedPct: 55, memUsedBytes: 1_000
        )
        let f2 = HistoryFrame(
            timestamp: ref.addingTimeInterval(-300),
            cpu: 45, cpuMax: 70, kernelCpu: 8, memUsedPct: 65, memUsedBytes: 1_000
        )
        let heatmap = HistoryBucketer.buildHeatmap30d(from: [f1, f2], referenceDate: ref, calendar: calendar)
        #expect(heatmap.count == 720)
        let matching = heatmap.first { $0.sampleCount == 2 }
        #expect(matching?.avgCpu == 35)
        #expect(matching?.maxCpu == 45)
        #expect(HistoryBucketer.durationSeconds(for: .last24Hours) == 86_400)
        #expect(HistoryBucketer.suggestedBucketCount(for: .lastHour) > 0)
    }
}
