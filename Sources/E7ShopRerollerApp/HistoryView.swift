import AppKit
import E7Core
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @ObservedObject var engine: RerollEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupBox("Lifetime Shop Drop Rates") {
                let lt = engine.lifetimeStats
                VStack(spacing: 8) {
                    HStack {
                        metricCell("Sessions", "\(lt.totalSessions)")
                        metricCell("Refreshes", "\(lt.totalRefreshes)")
                        metricCell("SS Spent", RerollEngine.formatNumber(lt.totalSkystonesSpent))
                    }
                    Divider()
                    HStack {
                        metricCell("Covenant BM", "\(lt.totalCovenantBookmarks)", tint: .cyan)
                        metricCell("Mystic", "\(lt.totalMysticMedals)", tint: .orange)
                        metricCell(
                            "BM / 1k SS",
                            lt.covenantPer1000SS.map { String(format: "%.1f", $0) } ?? "—"
                        )
                        metricCell(
                            "Mystic / 1k SS",
                            lt.mysticPer1000SS.map { String(format: "%.1f", $0) } ?? "—"
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Recent Sessions")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Export CSV") {
                            exportCSV()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .disabled(engine.history.isEmpty)

                        Button("Clear") {
                            engine.clearHistory()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .disabled(engine.history.isEmpty)
                    }

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            if engine.history.isEmpty {
                                Text("Completed Secret Shop sessions will appear here automatically.")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                                    .padding(.vertical, 8)
                            } else {
                                ForEach(engine.history) { item in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(Self.dateFormatter.string(from: item.startedAt))
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text("\(item.refreshes) rolls · \(item.skystonesSpent) SS")
                                                .font(.caption2.monospacedDigit())
                                        }
                                        HStack {
                                            Text("+\(item.covenantBookmarks) BM · +\(item.mysticMedals) Mystic")
                                                .font(.caption.weight(.medium))
                                            Spacer()
                                            Text(item.stopReason)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    .padding(6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.08)))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear {
            engine.reloadHistory()
        }
    }

    private func metricCell(_ title: String, _ value: String, tint: Color = .primary) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "e7-shop-history.csv"
        if panel.runModal() == .OK, let url = panel.url {
            let csv = engine.exportHistoryCSV()
            try? Data(csv.utf8).write(to: url, options: .atomic)
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()
}
