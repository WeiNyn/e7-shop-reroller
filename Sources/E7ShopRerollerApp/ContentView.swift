import E7Core
import SwiftUI

private enum HUDTab: String, CaseIterable, Identifiable {
    case shop = "Shop"
    case gear = "Gear"
    case history = "History"

    var id: String { rawValue }
}

private final class UIState: ObservableObject {
    @Published var showingSettings = false
    @Published var selectedTab: HUDTab = .shop
}

struct ContentView: View {
    @ObservedObject var engine: RerollEngine
    @ObservedObject var gearEngine: GearRollerEngine
    @StateObject private var uiState = UIState()

    private let skystonePresets = [150, 300, 600, 1000, 0]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar
            environmentStrip

            Picker("Section", selection: $uiState.selectedTab) {
                ForEach(HUDTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch uiState.selectedTab {
            case .shop:
                targetsCard
                limitsCard
                controlsBar
                statsGrid
                logPanel
            case .gear:
                GearRollerView(
                    gearEngine: gearEngine,
                    notifyOnFinish: engine.config.notifyOnFinish
                )
            case .history:
                HistoryView(engine: engine)
            }
        }
        .padding(14)
        .frame(width: 400, height: 670)
        .sheet(isPresented: $uiState.showingSettings) {
            SettingsSheet(config: $engine.config)
        }
        .onAppear {
            gearEngine.windowTitleContains = engine.config.windowTitleContains
            engine.refreshEnvironment()
        }
        .onChange(of: engine.config.windowTitleContains) { _, newTitle in
            gearEngine.windowTitleContains = newTitle
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("E7 Secret Shop Reroller")
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(engine.isRunning ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                    Text(engine.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            Button {
                engine.refreshEnvironment()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh window & permission status")
            .disabled(engine.isRunning)

            Button {
                uiState.showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
            .disabled(engine.isRunning)
        }
    }

    // MARK: - Permissions & Window Status

    private var environmentStrip: some View {
        HStack(spacing: 6) {
            statusPill(
                title: "Screen",
                ok: engine.hasScreenRecording,
                helpText: "Screen Recording permission"
            ) {
                engine.requestScreenRecording()
            }

            statusPill(
                title: "Control",
                ok: engine.hasAccessibility,
                helpText: "Accessibility permission for clicks & scrolls"
            ) {
                engine.requestAccessibility()
            }

            statusPill(
                title: engine.detectedWindow.map {
                    "E7 \(Int($0.frame.width))×\(Int($0.frame.height))"
                } ?? "E7 Not Found",
                ok: engine.detectedWindow != nil,
                helpText: "Epic Seven window detection"
            ) {
                engine.refreshEnvironment()
            }
        }
    }

    private func statusPill(
        title: String,
        ok: Bool,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(ok ? .green : .orange)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill((ok ? Color.green : Color.orange).opacity(0.12))
            )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    // MARK: - Targets

    private var targetsCard: some View {
        GroupBox("Buy Targets") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $engine.config.buyCovenant) {
                    HStack {
                        Text("Covenant Bookmarks")
                        Spacer()
                        Text("184,000 Gold")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $engine.config.buyMystic) {
                    HStack {
                        Text("Mystic Medals")
                        Spacer()
                        Text("280,000 Gold")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $engine.config.buyFriendship) {
                    HStack {
                        Text("Friendship Bookmarks")
                        Spacer()
                        Text("18,000 Gold")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .toggleStyle(.checkbox)
            .disabled(engine.isRunning)
            .padding(.vertical, 2)
        }
    }

    // MARK: - Limits

    private var limitsCard: some View {
        GroupBox("Budget & Safety") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Max Skystones")
                        .font(.subheadline)
                    Spacer()
                    TextField(
                        "Max SS",
                        value: $engine.config.maxSkystones,
                        format: .number
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 82)
                    .multilineTextAlignment(.trailing)
                    Text(engine.config.maxSkystones == 0 ? "(∞)" : "(\(engine.config.maxSkystones / 3) rolls)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 6) {
                    ForEach(skystonePresets, id: \.self) { preset in
                        Button(preset == 0 ? "∞" : "\(preset)") {
                            engine.config.maxSkystones = preset
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(engine.config.maxSkystones == preset ? .accentColor : .secondary)
                    }
                    Spacer()
                }

                HStack {
                    Text("Stop Below Gold")
                        .font(.subheadline)
                    Spacer()
                    TextField(
                        "Min Gold",
                        value: $engine.config.minGold,
                        format: .number
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                    .multilineTextAlignment(.trailing)
                }
            }
            .disabled(engine.isRunning)
            .padding(.vertical, 2)
        }
    }

    // MARK: - Controls

    private var controlsBar: some View {
        HStack(spacing: 8) {
            if engine.isRunning {
                Button {
                    engine.stop(reason: "Stopped by user")
                } label: {
                    Label("Stop (Esc)", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
            } else {
                Button {
                    engine.start()
                } label: {
                    Label("Start Reroll", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("Test Scan") {
                    engine.testScan()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button("Test Scroll") {
                    engine.testScroll()
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Stats

    private var statsGrid: some View {
        GroupBox("Session Stats") {
            VStack(spacing: 6) {
                HStack {
                    statCell(label: "Refreshes", value: "\(engine.stats.refreshes)")
                    statCell(label: "SS Spent", value: "\(engine.stats.skystonesSpent)")
                    statCell(label: "Covenant BM", value: "+\(engine.stats.covenantBookmarks)", highlight: .cyan)
                    statCell(label: "Mystic", value: "+\(engine.stats.mysticMedals)", highlight: .orange)
                }

                Divider()

                HStack {
                    Text("Gold: \(engine.stats.currentGold.map(RerollEngine.formatNumber) ?? "—")")
                    Spacer()
                    Text("Skystones: \(engine.stats.currentSkystones.map(RerollEngine.formatNumber) ?? "—")")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    private func statCell(label: String, value: String, highlight: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(highlight)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Activity Log

    private var logPanel: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Activity Log")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") {
                        engine.clearLogs()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            if engine.logs.isEmpty {
                                Text("Click Test Scan on the Secret Shop screen to verify OCR before starting.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(engine.logs) { entry in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(Self.timeFormatter.string(from: entry.timestamp))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.tertiary)
                                        Text(entry.message)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(color(for: entry.level))
                                            .textSelection(.enabled)
                                    }
                                    .id(entry.id)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: engine.logs.last?.id) { _, newID in
                        if let newID {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(newID, anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func color(for level: LogEntry.Level) -> Color {
        switch level {
        case .info: return .primary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}
