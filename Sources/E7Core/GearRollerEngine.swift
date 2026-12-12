import Combine
import Foundation

/// Observable ViewModel driving the Gear Roller tab in `E7ShopRerollerApp`.
@MainActor
public final class GearRollerEngine: ObservableObject {
    @Published public var policy: GearRollPolicy {
        didSet { savePolicy() }
    }
    @Published public var windowTitleContains: String = "Epic Seven"
    @Published public private(set) var isRunning = false
    @Published public private(set) var statusText = "Idle"
    @Published public private(set) var currentEquipment: EquipmentCard?
    @Published public private(set) var logs: [LogEntry] = []

    private var rollTask: Task<Void, Never>?
    private let policyDefaultsKey = "E7ShopReroller.GearPolicy.v1"

    public init() {
        if let data = UserDefaults.standard.data(forKey: policyDefaultsKey),
           let decoded = try? JSONDecoder().decode(GearRollPolicy.self, from: data)
        {
            self.policy = decoded
        } else {
            self.policy = GearRollPolicy()
        }
    }

    private func savePolicy() {
        if let data = try? JSONEncoder().encode(policy) {
            UserDefaults.standard.set(data, forKey: policyDefaultsKey)
        }
    }

    public func clearLogs() {
        logs.removeAll()
    }

    public func scanEnhanceScreen() {
        guard !isRunning else { return }
        guard WindowCapture.hasScreenRecordingPermission() else {
            appendLog(.error, "Screen Recording permission missing.")
            return
        }

        statusText = "Scanning..."
        let titleQuery = windowTitleContains

        Task {
            do {
                guard let info = try await WindowCapture.findTargetWindow(titleContains: titleQuery) else {
                    throw WindowCaptureError.windowNotFound(titleQuery)
                }
                let (image, _) = try await WindowCapture.captureWindow(
                    windowID: info.windowID,
                    titleFallback: titleQuery
                )
                let inspection = try await Task.detached(priority: .userInitiated) {
                    let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
                    return GameScreenParsers.inspect(tokens: tokens, image: image)
                }.value

                self.currentEquipment = inspection.equipmentCard
                if let card = inspection.equipmentCard {
                    let eval = GearEvaluator.evaluate(card)
                    let lvl = inspection.enhanceState.map { GearRoller.inferredEnhanceLevel(for: $0) } ?? card.enhanceLevel ?? 0
                    self.appendLog(
                        .success,
                        "\(card.name ?? "Gear") +\(lvl) | ES \(card.equipmentScore.map(String.init) ?? "?") | GS \(String(format: "%.1f", card.estimatedGearScore)) | Tag: \(eval.tag.rawValue)"
                    )
                } else {
                    self.appendLog(.warning, "Screen is \(inspection.screen.rawValue); open Enhance Equipment or select a piece.")
                }
            } catch {
                self.appendLog(.error, "Scan failed: \(error.localizedDescription)")
            }
            self.statusText = "Idle"
        }
    }

    public func startRoll(notifyOnFinish: Bool = true) {
        guard !isRunning else { return }
        guard WindowCapture.hasScreenRecordingPermission() else {
            appendLog(.error, "Screen Recording permission missing.")
            return
        }
        guard InputController.hasAccessibilityPermission() else {
            appendLog(.error, "Accessibility permission missing.")
            return
        }

        isRunning = true
        statusText = "Rolling..."
        let snapshotPolicy = policy
        let titleQuery = windowTitleContains
        appendLog(.info, "Started \(snapshotPolicy.mode.displayName) to +\(snapshotPolicy.targetEnhanceLevel) (max \(snapshotPolicy.maxSteps) steps).")

        rollTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isRunning = false
                self.rollTask = nil
            }
            do {
                let report = try await GearRoller.runLive(
                    windowTitle: titleQuery,
                    policy: snapshotPolicy,
                    onLog: { [weak self] msg in
                        Task { @MainActor [weak self] in
                            self?.appendLog(.info, msg)
                        }
                    }
                )
                self.currentEquipment = report.finalEquipment
                self.statusText = report.verdict.rawValue
                let level: LogEntry.Level = (report.verdict == .targetReached) ? .success : .warning
                self.appendLog(level, "Finished (\(report.stepsTaken) steps): \(report.reason)")
                if notifyOnFinish {
                    AlertNotifier.notify(
                        title: "E7 Gear Roller — \(report.verdict.rawValue)",
                        body: report.reason
                    )
                }
            } catch is CancellationError {
                self.statusText = "Stopped"
            } catch {
                self.statusText = "Error"
                self.appendLog(.error, "Roll error: \(error.localizedDescription)")
            }
        }
    }

    public func stop(reason: String = "Stopped by user") {
        rollTask?.cancel()
        rollTask = nil
        if isRunning {
            isRunning = false
            statusText = reason
            appendLog(.warning, reason)
        }
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 150 {
            logs.removeFirst(logs.count - 150)
        }
    }
}
