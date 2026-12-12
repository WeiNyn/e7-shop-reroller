import E7Core
import SwiftUI

struct SettingsSheet: View {
    @Binding var config: RerollConfig
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Reroll Settings")
                .font(.headline)

            Form {
                Section("Window & Scrolling") {
                    TextField("Window Title Contains", text: $config.windowTitleContains)

                    Picker("Scroll Method", selection: $config.scrollMethod) {
                        ForEach(ScrollMethod.allCases) { method in
                            Text(method.displayName).tag(method)
                        }
                    }
                }

                Section("Timing") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Action Delay")
                            Spacer()
                            Text(String(format: "%.2fs", config.actionDelaySeconds))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.actionDelaySeconds, in: 0.25...1.5, step: 0.05)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Refresh Settle Delay")
                            Spacer()
                            Text(String(format: "%.2fs", config.refreshDelaySeconds))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $config.refreshDelaySeconds, in: 0.4...2.5, step: 0.05)
                    }
                }

                Section("Safety & Verification") {
                    TextField(
                        "Minimum Skystones Reserve",
                        value: $config.minSkystones,
                        format: .number
                    )
                    Toggle("Verify Buy button is green (skip sold rows)", isOn: $config.requireGreenBuyButton)
                    Toggle("Top-left corner mouse failsafe", isOn: $config.cornerFailsafeEnabled)
                    Toggle("Notify with banner & sound when finished", isOn: $config.notifyOnFinish)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button("Reset Defaults") {
                    config = RerollConfig()
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 400, height: 430)
    }
}
