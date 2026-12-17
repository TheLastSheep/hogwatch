import KernCore
import Testing
@testable import KernViewLogic

@Suite("PageCatalog & Localization")
struct PageAndLocalizationTests {
    @Test func ninePagesShortcutsAndStartPage() {
        let all = AppPage.allCases
        #expect(all.count == 9)
        #expect(all == [
            .processes, .performance, .history, .network, .services,
            .startup, .components, .settings, .about
        ])

        for (offset, page) in all.enumerated() {
            let expectedShortcut = offset + 1
            #expect(page.shortcutIndex == expectedShortcut)
            #expect(page.shortcutKeyEquivalent == "\(expectedShortcut)")
            #expect(page.shortcutDisplay == "⌘\(expectedShortcut)")
            #expect(AppPage(shortcutIndex: expectedShortcut) == page)
            #expect(PageCatalog.page(forShortcut: expectedShortcut) == page)
        }

        #expect(AppPage(shortcutIndex: 0) == nil)
        #expect(AppPage(shortcutIndex: 10) == nil)
        #expect(AppPage.processes.opensAtStart)
        #expect(all.filter(\.opensAtStart) == [.processes])
        #expect(PageCatalog.startPage == .processes)
    }

    @Test func pageCyclingWrapsBothDirections() {
        var current = AppPage.processes
        for expected in AppPage.allCases.dropFirst() {
            current = current.cycle(back: false)
            #expect(current == expected)
        }
        #expect(current == .about)
        #expect(current.cycle(back: false) == .processes)

        #expect(AppPage.processes.cycle(back: true) == .about)
        #expect(AppPage.about.cycle(back: true) == .settings)
    }

    @Test func searchTargetsAndOverviewStripDefaults() {
        #expect(AppPage.processes.searchTarget == .processes)
        #expect(AppPage.services.searchTarget == .services)
        #expect(AppPage.startup.searchTarget == .startupItems)
        #expect(AppPage.network.searchTarget == .connections)
        #expect(AppPage.history.searchTarget == .history)

        #expect(AppPage.performance.searchTarget == .none)
        #expect(!AppPage.performance.supportsSearch)
        #expect(!AppPage.components.supportsSearch)
        #expect(!AppPage.settings.supportsSearch)
        #expect(!AppPage.about.supportsSearch)

        #expect(AppPage.processes.showsOverviewStripInAutoMode)
        #expect(AppPage.network.showsOverviewStripInAutoMode)
        #expect(!AppPage.history.showsOverviewStripInAutoMode)
        #expect(!AppPage.settings.showsOverviewStripInAutoMode)
    }

    @Test func allLocalizationKeysPresentAndNonEmptyInBothLanguages() {
        for key in L10nKey.allCases {
            let zh = L10n.text(key, lang: .zhHans).trimmingCharacters(in: .whitespacesAndNewlines)
            let en = L10n.text(key, lang: .en).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(!zh.isEmpty, "Missing zh-Hans text for key \(key.rawValue)")
            #expect(!en.isEmpty, "Missing en text for key \(key.rawValue)")
        }
    }

    @Test func enumLocalizationHelpersCoverAllCases() {
        for page in AppPage.allCases {
            #expect(!PageCatalog.title(for: page, lang: .zhHans).isEmpty)
            #expect(!PageCatalog.title(for: page, lang: .en).isEmpty)
        }
        for category in ProcessCategory.allCases {
            #expect(!L10n.category(category, lang: .zhHans).isEmpty)
            #expect(!L10n.category(category, lang: .en).isEmpty)
        }
        for metric in HistoryMetricKind.allCases {
            #expect(!L10n.historyMetric(metric, lang: .zhHans).isEmpty)
            #expect(!L10n.historyMetric(metric, lang: .en).isEmpty)
        }
        for domain in ServiceDomain.allCases {
            #expect(!L10n.serviceDomain(domain, lang: .zhHans).isEmpty)
            #expect(!L10n.serviceDomain(domain, lang: .en).isEmpty)
        }
        for status in ServiceStatus.allCases {
            #expect(!L10n.serviceStatus(status, lang: .zhHans).isEmpty)
            #expect(!L10n.serviceStatus(status, lang: .en).isEmpty)
        }
        for loc in StartupLocation.allCases {
            #expect(!L10n.startupLocation(loc, lang: .zhHans).isEmpty)
            #expect(!L10n.startupLocation(loc, lang: .en).isEmpty)
        }
        for tray in TrayStyle.allCases {
            #expect(!L10n.trayStyle(tray, lang: .zhHans).isEmpty)
            #expect(!L10n.trayStyle(tray, lang: .en).isEmpty)
        }
        for style in AppThemeStyle.allCases {
            #expect(!L10n.themeStyle(style, lang: .zhHans).isEmpty)
            #expect(!L10n.themeStyle(style, lang: .en).isEmpty)
            #expect(!L10n.themeStyleDescription(style, lang: .zhHans).isEmpty)
            #expect(!L10n.themeStyleDescription(style, lang: .en).isEmpty)
            #expect(!L10n.themeStyleBadge(style).isEmpty)
        }
        #expect(AppThemeStyle.allCases.count == 7)
        #expect(L10n.processCount(111, lang: .zhHans) == "111 个进程")
        #expect(L10n.processCount(111, lang: .en) == "111 processes")
    }
}
