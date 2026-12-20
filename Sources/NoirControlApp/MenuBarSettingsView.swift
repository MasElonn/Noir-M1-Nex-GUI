import SwiftUI
import NoirCore

enum MenuBarLayoutMode: String, CaseIterable, Identifiable {
    case compact = "Compact"
    case spacious = "Spacious"

    var id: String { rawValue }

    var summary: String {
        switch self {
        case .compact:
            return "Tighter 312 px layout with condensed spacing"
        case .spacious:
            return "Wider 396 px layout with grouped cards and extra breathing room"
        }
    }
}

enum MenuBarTab: String, CaseIterable, Identifiable, Hashable {
    case general = "General"
    case sensor = "Sensor & Wireless"

    var id: String { rawValue }
}

struct MenuBarSettingsView: View {
    @AppStorage("noir.menuBarLayout") private var layoutMode: MenuBarLayoutMode = .spacious
    @AppStorage("noir.menuBarShowStatus") private var showMenuBarStatus: Bool = false
    @AppStorage("noir.menuBarDefaultTab") private var defaultTab: MenuBarTab = .general

    var body: some View {
        NoirPageShell(
            title: "Menu Bar",
            subtitle: "Customize the macOS top bar control menu"
        ) {
            NoirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader("Top Bar Icon")

                    NoirSettingRow(
                        title: "Show DPI & Battery Next to Icon",
                        subtitle: "Displays the active DPI and battery percentage beside the Noir Gear icon"
                    ) {
                        Toggle("", isOn: $showMenuBarStatus)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }

            NoirGroup {
                VStack(alignment: .leading, spacing: 12) {
                    NoirSectionHeader(
                        "Popover Layout",
                        subtitle: layoutMode.summary
                    )

                    NoirSegmentedBar(
                        options: MenuBarLayoutMode.allCases.map { mode in
                            NoirPillOption(value: mode, label: mode.rawValue)
                        },
                        selection: $layoutMode
                    )

                    NoirHairlineDivider()

                    NoirSettingRow(
                        title: "Default Tab",
                        subtitle: "Section shown when opening the menu bar popover"
                    ) {
                        NoirSegmentedBar(
                            options: MenuBarTab.allCases.map { tab in
                                NoirPillOption(value: tab, label: tab.rawValue)
                            },
                            selection: $defaultTab
                        )
                        .frame(width: 240)
                    }
                }
            }
        }
    }
}
