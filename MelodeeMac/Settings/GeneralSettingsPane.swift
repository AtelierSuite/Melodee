import SwiftUI

struct GeneralSettingsPane: View {
    @AppStorage(Preferences.browserViewModeKey) private var viewMode = BrowserViewMode.list
    @AppStorage(Preferences.gridIconSizeKey) private var iconSize = Double(BrowserGridItem.defaultIconSize)

    var body: some View {
        SettingsForm {
            SettingsRow(MacText.string("Settings.ViewMode")) {
                Picker(
                    MacText.string("Settings.ViewMode"),
                    selection: Binding { viewMode } set: { Preferences.browserViewMode = $0 }
                ) {
                    Text(MacText.string("ViewMode.Grid")).tag(BrowserViewMode.grid)
                    Text(MacText.string("ViewMode.List")).tag(BrowserViewMode.list)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
            }
            SettingsRow(MacText.string("Settings.IconSize")) {
                VStack(alignment: .leading, spacing: 6) {
                    Slider(
                        value: Binding { iconSize } set: { Preferences.gridIconSize = $0.rounded() },
                        in: Double(BrowserGridItem.iconSizeRange.lowerBound)...Double(BrowserGridItem.iconSizeRange.upperBound)
                    ) {
                        Text(MacText.string("Settings.IconSize"))
                    } minimumValueLabel: {
                        Image(systemName: "photo").imageScale(.small)
                    } maximumValueLabel: {
                        Image(systemName: "photo").imageScale(.large)
                    }
                    .labelsHidden()
                    .frame(width: 260)
                    .disabled(viewMode != .grid)
                    SettingsNote(text: MacText.string("Settings.IconSize.Note"))
                }
            }
        }
    }
}
