import E7Core
import SwiftUI

struct GearRollerView: View {
    @ObservedObject var gearEngine: GearRollerEngine
    let notifyOnFinish: Bool

    private let targetLevels = [3, 6, 9, 12, 15]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupBox("Roll Policy") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Mode", selection: $gearEngine.policy.mode) {
                        ForEach(RollMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("Target Level")
                            .font(.subheadline)
                        Spacer()
                        Picker("Target", selection: $gearEngine.policy.targetEnhanceLevel) {
                            ForEach(targetLevels, id: \.self) { lvl in
                                Text("+\(lvl)").tag(lvl)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 80)
                    }

                    if gearEngine.policy.mode == .speedCheck {
                        HStack(spacing: 8) {
                            thresholdField("Spd @+3", value: $gearEngine.policy.minSpeedAt3)
                            thresholdField("Spd @+6", value: $gearEngine.policy.minSpeedAt6)
                            thresholdField("Spd @+9", value: $gearEngine.policy.minSpeedAt9)
                        }
                    } else {
                        HStack(spacing: 8) {
                            intThresholdField("ES @+3", value: $gearEngine.policy.minScoreAt3)
                            intThresholdField("ES @+6", value: $gearEngine.policy.minScoreAt6)
                            intThresholdField("ES @+9", value: $gearEngine.policy.minScoreAt9)
                        }
                    }

                    HStack {
                        Text("Max Steps")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Steps", value: $gearEngine.policy.maxSteps, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 50)
                        Spacer()
                        Text("Min Gold")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Gold", value: $gearEngine.policy.minGold, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                    }
                }
                .disabled(gearEngine.isRunning)
                .padding(.vertical, 2)
            }

            HStack(spacing: 8) {
                if gearEngine.isRunning {
                    Button {
                        gearEngine.stop(reason: "Stopped by user")
                    } label: {
                        Label("Stop (Esc)", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                } else {
                    Button {
                        gearEngine.startRoll(notifyOnFinish: notifyOnFinish)
                    } label: {
                        Label("Start Roll", systemImage: "hammer.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("Scan Gear") {
                        gearEngine.scanEnhanceScreen()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }

            if let card = gearEngine.currentEquipment {
                GroupBox("Detected Equipment") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(card.name ?? "\(card.rarity ?? "") \(card.slot ?? "Gear")")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text("ES \(card.equipmentScore.map(String.init) ?? "?") · GS \(String(format: "%.1f", card.estimatedGearScore))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        ForEach(card.substats.indices, id: \.self) { idx in
                            let sub = card.substats[idx]
                            HStack {
                                Text(sub.name + (sub.rollCount.map { " (\($0))" } ?? ""))
                                Spacer()
                                Text(sub.value + (sub.delta.map { " (\($0))" } ?? ""))
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Gear Log")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Clear") { gearEngine.clearLogs() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            if gearEngine.logs.isEmpty {
                                Text("Open Enhance Equipment in Epic Seven and click Scan Gear.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(gearEngine.logs) { entry in
                                    Text(entry.message)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(color(for: entry.level))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func thresholdField(_ label: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            TextField(label, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func intThresholdField(_ label: String, value: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            TextField(label, value: value, format: .number)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info: return .primary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }
}
