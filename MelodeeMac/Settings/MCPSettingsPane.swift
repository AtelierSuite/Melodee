import AppKit
import SwiftUI

struct MCPSettingsPane: View {
    @Bindable var server: MCPServerManager
    @State private var copies = 0
    @State private var showsCopied = false

    var body: some View {
        SettingsForm {
            SettingsRow(MacText.string("Settings.MCP")) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(MacText.string("Settings.MCP.Enable"), isOn: $server.isEnabled)
                    Toggle(MacText.string("Settings.MCP.ReadOnly"), isOn: $server.isReadOnly)
                        .disabled(!server.isEnabled)
                    SettingsNote(text: MacText.string("Settings.MCP.Description"))
                }
            }
            if server.isRunning {
                SettingsRow(MacText.string("Settings.MCP.Endpoint")) {
                    Text(verbatim: MCPServerManager.endpoint)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                }
                SettingsRow(MacText.string("Settings.MCP.Configuration")) {
                    HStack(spacing: 8) {
                        Button(MacText.string(showsCopied ? "Settings.MCP.Copied" : "Settings.MCP.CopyConfig")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(server.clientConfiguration, forType: .string)
                            copies += 1
                        }
                        Button(MacText.string("Settings.MCP.RegenerateToken")) {
                            server.regenerateToken()
                        }
                    }
                }
            }
            if let error = server.lastError {
                SettingsRow("") {
                    SettingsNote(text: error, color: .red)
                }
            }
        }
        .task(id: copies) {
            guard copies > 0 else { return }
            showsCopied = true
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            showsCopied = false
        }
    }
}
