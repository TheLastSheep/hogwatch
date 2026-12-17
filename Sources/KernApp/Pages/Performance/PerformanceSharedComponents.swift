import KernCore
import KernViewLogic
import SwiftUI

extension PerformanceDeviceSelection {
    var storageKey: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memory"
        case .disk(let bsd): return "disk:\(bsd)"
        case .network(let bsd): return "net:\(bsd)"
        case .gpu: return "gpu"
        case .battery: return "battery"
        }
    }
}

struct PerformanceDeviceEntry: Identifiable, Sendable {
    let selection: PerformanceDeviceSelection
    var id: String { selection.storageKey }
    var storageKey: String { selection.storageKey }
    let title: String
    let subtitle: String
    let readout: String
    let accentColor: Color
    let history: [Double]
    let secondaryHistory: [Double]?
    let maxScale: Double?
    let isHidden: Bool
}

// MARK: - Reusable Performance Detail Header & Stat Cards

struct PerfDetailHeaderView: View {
    let title: String
    let subtitle: String
    let accent: Color
    let heroValue: String
    let heroDetail: String?
    let palette: KernPalette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    KernStatusDot(color: accent, size: 7, glowing: true)
                    Text(title)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                }
                Text(subtitle)
                    .font(KernFont.metricLabel(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 2) {
                Text(heroValue)
                    .font(KernFont.heroValue(size: 24, weight: .medium))
                    .foregroundStyle(accent)
                if let heroDetail {
                    Text(heroDetail)
                        .font(KernFont.metricLabel(size: 11))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }
}

struct PerfStatTile: View {
    let label: String
    let value: String
    let accent: Color?
    let palette: KernPalette

    init(label: String, value: String, accent: Color? = nil, palette: KernPalette) {
        self.label = label
        self.value = value
        self.accent = accent
        self.palette = palette
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(KernFont.metricLabel(size: 11))
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
            Text(value)
                .font(KernFont.monoDigit(size: 15, weight: .semibold))
                .foregroundStyle(accent ?? palette.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .kernCard(cornerRadius: 8)
    }
}

struct PerfSpecRow: View {
    let label: String
    let value: String
    let palette: KernPalette
    let valueColor: Color?

    init(label: String, value: String, palette: KernPalette, valueColor: Color? = nil) {
        self.label = label
        self.value = value
        self.palette = palette
        self.valueColor = valueColor
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(KernFont.metricLabel(size: 11.5))
                .foregroundStyle(palette.textMuted)
            Spacer(minLength: 8)
            Text(value)
                .font(KernFont.monoDigit(size: 11.5, weight: .medium))
                .foregroundStyle(valueColor ?? palette.textPrimary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }
}

struct PerfSegmentedTabPicker<Tab: Hashable & Identifiable>: View {
    let tabs: [(tab: Tab, label: String)]
    @Binding var selection: Tab
    let accent: Color
    let palette: KernPalette

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.tab.id) { item in
                let isSelected = selection == item.tab
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selection = item.tab
                    }
                } label: {
                    Text(item.label)
                        .font(KernFont.cardTitle(size: 11.5))
                        .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? palette.surfaceCard : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isSelected ? accent.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.elevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }
}
