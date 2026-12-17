import KernCore
import KernViewLogic
import SwiftUI

public struct TitleBarView: View {
    @ObservedObject public var store: AppStore
    public let trafficLightLeadingPadding: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.kernPaletteOverride) private var paletteOverride
    @FocusState private var searchFieldFocused: Bool
    @State private var themePopoverPresented = false

    public init(store: AppStore, trafficLightLeadingPadding: CGFloat = 84) {
        self.store = store
        self.trafficLightLeadingPadding = trafficLightLeadingPadding
    }

    public var body: some View {
        let palette = paletteOverride ?? KernPalette.resolve(colorScheme)
        let lang = store.lang
        let searchRadius = palette.resolveCardRadius(7)

        HStack(spacing: 12) {
            // Left: Logo + Title (clear of macOS window traffic lights)
            HStack(spacing: 8) {
                KernLogoView(size: 20, paddedForDock: false)
                Text(L10n.text(.appTitle, lang: lang))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.leading, trafficLightLeadingPadding)

            Spacer(minLength: 16)

            // Center: Search Box
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textMuted)

                TextField(
                    L10n.text(store.selectedPage.searchPlaceholderKey, lang: lang),
                    text: $store.searchText
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(palette.textPrimary)
                .focused($searchFieldFocused)
                .onSubmit {
                    if !store.selectedPage.supportsSearch && !store.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        store.navigate(to: .processes)
                    }
                }

                if !store.searchText.isEmpty {
                    Button {
                        store.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textMuted)
                    }
                    .buttonStyle(.plain)
                }

                KernBadgePill("⌘F", style: .keycap, fontSize: 10)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minWidth: 220, idealWidth: 340, maxWidth: 380)
            .background(
                RoundedRectangle(cornerRadius: searchRadius, style: .continuous)
                    .fill(palette.elevated)
            )
            .overlay(
                RoundedRectangle(cornerRadius: searchRadius, style: .continuous)
                    .strokeBorder(searchFieldFocused ? palette.cpuCyan.opacity(0.65) : palette.border, lineWidth: palette.cardBorderWidth)
            )

            Spacer(minLength: 16)

            // Right: Theme Style Switcher + Shortcuts Help + Always-on-Top Pin
            HStack(spacing: 6) {
                Button {
                    themePopoverPresented.toggle()
                } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(themePopoverPresented ? palette.cpuCyan : palette.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: palette.resolveCardRadius(6), style: .continuous)
                                .fill(themePopoverPresented ? palette.cpuCyan.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.text(.quickThemeSwitcher, lang: lang))
                .popover(isPresented: $themePopoverPresented, arrowEdge: .bottom) {
                    ThemeQuickPickerPopover(store: store)
                }

                Button {
                    store.shortcutsDialogPresented = true
                } label: {
                    Image(systemName: "keyboard")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(lang == .zhHans ? "快捷键" : "Keyboard Shortcuts")

                Button {
                    store.toggleAlwaysOnTop()
                } label: {
                    Image(systemName: store.isAlwaysOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(store.isAlwaysOnTop ? palette.cpuCyan : palette.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(store.isAlwaysOnTop ? palette.cpuCyan.opacity(0.14) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.text(store.isAlwaysOnTop ? .unpinWindow : .pinWindow, lang: lang))
            }
            .padding(.trailing, 12)
        }
        .frame(height: 40)
        .background(
            ZStack {
                palette.chromeBackground
                WindowDragArea()
            }
        )
        .onChange(of: store.isSearchFocused) { _, focused in
            if focused {
                searchFieldFocused = true
            } else if searchFieldFocused {
                searchFieldFocused = false
            }
        }
        .onChange(of: searchFieldFocused) { _, focused in
            if store.isSearchFocused != focused {
                store.isSearchFocused = focused
            }
        }
    }
}
