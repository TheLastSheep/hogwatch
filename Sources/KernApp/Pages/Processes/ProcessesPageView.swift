import KernCore
import KernViewLogic
import SwiftUI

public struct ProcessesPageView: View {
    @ObservedObject public var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride

    @State private var inspectorWidth: CGFloat = 340
    @State private var keyMonitor: Any?

    public init(store: AppStore) {
        self.store = store
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)

        GeometryReader { geo in
            let showPanel = store.showInspectorPanel && geo.size.width >= 680

            HStack(spacing: 0) {
                ProcessTableView(store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showPanel {
                    inspectorResizeHandle(palette: palette)

                    Group {
                        if let selectedPid = store.primarySelectedPid {
                            ProcessInspectorView(store: store, pid: selectedPid)
                        } else {
                            HostSpecsPanelView(
                                snapshot: store.snapshot,
                                hostSpecs: store.snapshot?.hostSpecs ?? store.hostSpecsCollector.collect(),
                                memoryType: store.hostMemoryType,
                                lang: store.lang,
                                byteUnit: store.settings.byteUnitMode,
                                onHidePanel: {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        store.showInspectorPanel = false
                                    }
                                },
                                onCopySpecs: { _ in
                                    store.showToast(L10n.text(.dialogCopied, lang: store.lang))
                                }
                            )
                        }
                    }
                    .frame(width: min(max(inspectorWidth, 285), max(285, geo.size.width * 0.42)))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, store.showOverviewStrip ? 0 : 8)
            .padding(.bottom, 8)
            .background(palette.chromeBackground)
        }
        .onAppear {
            installSelectAllMonitor()
        }
        .onDisappear {
            removeSelectAllMonitor()
        }
    }

    private func installSelectAllMonitor() {
        removeSelectAllMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [store] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            guard flags == [.command], chars == "a" else { return event }
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }
            Task { @MainActor in
                store.selectAllVisibleProcesses()
            }
            return nil
        }
    }

    private func removeSelectAllMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func inspectorResizeHandle(palette: KernPalette) -> some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 8)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        let proposed = inspectorWidth - value.translation.width
                        inspectorWidth = min(max(proposed, 285), 460)
                    }
            )
    }
}
