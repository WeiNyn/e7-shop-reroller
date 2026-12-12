import Combine
import CoreGraphics
import Foundation

@MainActor
public final class RerollEngine: ObservableObject {
    @Published public var config: RerollConfig {
        didSet { saveConfig() }
    }
    @Published public private(set) var isRunning = false
    @Published public private(set) var statusText = "Idle"
    @Published public private(set) var stats = RunStats()
    @Published public private(set) var logs: [LogEntry] = []
    @Published public private(set) var hasScreenRecording = false
    @Published public private(set) var hasAccessibility = false
    @Published public private(set) var detectedWindow: WindowInfo?
    @Published public private(set) var history: [ShopSessionRecord] = []
    @Published public private(set) var lifetimeStats = LifetimeShopStats(sessions: [])

    private var runTask: Task<Void, Never>?
    private var sessionStartedAt: Date?
    private var lastStopReason: String?
    private let configDefaultsKey = "E7ShopReroller.Config.v1"

    public init() {
        if let data = UserDefaults.standard.data(forKey: configDefaultsKey),
           let decoded = try? JSONDecoder().decode(RerollConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = RerollConfig()
        }
        reloadHistory()
        refreshEnvironment()
    }

    public func reloadHistory() {
        let loaded = SessionHistoryStore.load()
        history = loaded
        lifetimeStats = LifetimeShopStats(sessions: loaded)
    }

    public func clearHistory() {
        try? SessionHistoryStore.clear()
        reloadHistory()
    }

    public func exportHistoryCSV() -> String {
        SessionHistoryStore.exportCSV(records: history)
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configDefaultsKey)
        }
    }

    // MARK: - Environment & Diagnostics

    public func refreshEnvironment() {
        hasScreenRecording = WindowCapture.hasScreenRecordingPermission()
        hasAccessibility = InputController.hasAccessibilityPermission()

        let titleQuery = config.windowTitleContains
        Task {
            let found = try? await WindowCapture.findTargetWindow(titleContains: titleQuery)
            self.detectedWindow = found
        }
    }

    public func requestScreenRecording() {
        _ = WindowCapture.requestScreenRecordingPermission()
        refreshEnvironment()
    }

    public func requestAccessibility() {
        InputController.requestAccessibilityPermission()
        refreshEnvironment()
    }

    public func clearLogs() {
        logs.removeAll()
    }

    public func testScan() {
        guard !isRunning else { return }
        refreshEnvironment()

        guard WindowCapture.hasScreenRecordingPermission() else {
            appendLog(.error, "Screen Recording permission missing — grant it in System Settings first.")
            WindowCapture.requestScreenRecordingPermission()
            return
        }

        statusText = "Scanning..."
        let snapshotConfig = config

        Task {
            do {
                let (state, info) = try await captureAndParse(config: snapshotConfig)
                self.detectedWindow = info
                self.stats.currentGold = state.gold
                self.stats.currentSkystones = state.skystones

                let goldStr = state.gold.map(Self.formatNumber) ?? "?"
                let ssStr = state.skystones.map(Self.formatNumber) ?? "?"
                self.appendLog(
                    state.isSecretShop ? .success : .warning,
                    "Scan [\(info.displayName) \(Int(info.frame.width))x\(Int(info.frame.height))]: SecretShop=\(state.isSecretShop), Gold=\(goldStr), Skystones=\(ssStr), RefreshBtn=\(state.refreshButtonRect != nil ? "OK" : "missing")"
                )

                if !state.allItemLikeTitles.isEmpty {
                    self.appendLog(.info, "Visible items: \(state.allItemLikeTitles.joined(separator: " | "))")
                }

                if state.detectedRows.isEmpty {
                    self.appendLog(.info, "No Bookmarks or Mystic Medals matched in this view.")
                } else {
                    for row in state.detectedRows {
                        let greenText = row.isButtonGreen.map { $0 ? "green" : "not-green" } ?? "unchecked"
                        let stock = row.stockText ?? "?"
                        self.appendLog(
                            row.canBuy ? .success : .warning,
                            "Target match: \(row.target.displayName) [stock=\(stock), btn=\(greenText), canBuy=\(row.canBuy)]"
                        )
                    }
                }
                self.statusText = "Idle"
            } catch {
                self.appendLog(.error, "Test Scan failed: \(error.localizedDescription)")
                self.statusText = "Idle"
            }
        }
    }

    public func testScroll() {
        guard !isRunning else { return }
        guard InputController.hasAccessibilityPermission() else {
            appendLog(.error, "Accessibility permission missing — grant it in System Settings first.")
            InputController.requestAccessibilityPermission()
            return
        }

        let titleQuery = config.windowTitleContains
        let method = config.scrollMethod
        statusText = "Testing scroll..."

        Task {
            do {
                guard let info = try await WindowCapture.findTargetWindow(titleContains: titleQuery) else {
                    throw WindowCaptureError.windowNotFound(titleQuery)
                }
                self.detectedWindow = info
                InputController.focusApp(pid: info.pid)
                try await Task.sleep(for: .milliseconds(150))

                switch method {
                case .drag:
                    try await InputController.dragScrollDown(in: info.frame)
                case .wheel:
                    try await InputController.wheelScrollDown(in: info.frame)
                }
                self.appendLog(.info, "Sent test \(method == .drag ? "drag" : "wheel") scroll to \(info.displayName).")
            } catch {
                self.appendLog(.error, "Test Scroll failed: \(error.localizedDescription)")
            }
            self.statusText = "Idle"
        }
    }

    // MARK: - Start / Stop

    public func start() {
        guard !isRunning else { return }

        hasScreenRecording = WindowCapture.hasScreenRecordingPermission()
        hasAccessibility = InputController.hasAccessibilityPermission()

        guard hasScreenRecording else {
            appendLog(.error, "Cannot start: Screen Recording permission is not granted.")
            WindowCapture.requestScreenRecordingPermission()
            return
        }
        guard hasAccessibility else {
            appendLog(.error, "Cannot start: Accessibility permission is not granted.")
            InputController.requestAccessibilityPermission()
            return
        }
        guard !config.enabledTargets.isEmpty else {
            appendLog(.warning, "Select at least one target item before starting.")
            return
        }

        stats = RunStats()
        sessionStartedAt = Date()
        lastStopReason = nil
        isRunning = true
        statusText = "Starting..."
        appendLog(.info, "Started reroll loop (maxSkystones=\(config.maxSkystones == 0 ? "unlimited" : "\(config.maxSkystones)"), minGold=\(Self.formatNumber(config.minGold))).")

        runTask = Task { [weak self] in
            await self?.runLoop()
        }
    }

    /// Runs a single Secret Shop reroll session headlessly for CLI/automation callers and returns the recorded session.
    public static func runHeadless(
        config overrideConfig: RerollConfig,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> ShopSessionRecord {
        guard WindowCapture.hasScreenRecordingPermission() else {
            throw WindowCaptureError.permissionDenied
        }
        guard InputController.hasAccessibilityPermission() else {
            throw InputError.accessibilityDenied
        }

        let engine = RerollEngine()
        engine.config = overrideConfig
        var seenCount = 0
        engine.start()

        while engine.isRunning {
            if engine.logs.count > seenCount {
                for entry in engine.logs[seenCount...] {
                    onLog?("[\(entry.level.rawValue)] \(entry.message)")
                }
                seenCount = engine.logs.count
            }
            try await Task.sleep(for: .milliseconds(250))
        }

        if engine.logs.count > seenCount {
            for entry in engine.logs[seenCount...] {
                onLog?("[\(entry.level.rawValue)] \(entry.message)")
            }
        }

        return ShopSessionRecord(
            startedAt: engine.sessionStartedAt ?? Date(),
            endedAt: Date(),
            stopReason: engine.statusText,
            refreshes: engine.stats.refreshes,
            skystonesSpent: engine.stats.skystonesSpent,
            covenantBookmarks: engine.stats.covenantBookmarks,
            mysticMedals: engine.stats.mysticMedals,
            friendshipBookmarks: engine.stats.friendshipBookmarks,
            estimatedGoldSpent: engine.stats.estimatedGoldSpent
        )
    }

    public func stop(reason: String = "Stopped by user") {
        lastStopReason = reason
        runTask?.cancel()
        runTask = nil
        if isRunning {
            isRunning = false
            statusText = reason
            appendLog(
                .info,
                "\(reason). Summary: \(stats.refreshes) refreshes (\(stats.skystonesSpent) SS), +\(stats.covenantBookmarks) Covenant BM, +\(stats.mysticMedals) Mystic Medals."
            )
            finalizeSession(reason: reason)
        }
    }

    private func finalizeSession(reason: String) {
        guard let startedAt = sessionStartedAt else { return }
        sessionStartedAt = nil

        let totalPurchases = stats.covenantPurchases + stats.mysticPurchases + stats.friendshipPurchases
        if stats.refreshes > 0 || totalPurchases > 0 {
            let record = ShopSessionRecord(
                startedAt: startedAt,
                endedAt: Date(),
                stopReason: reason,
                refreshes: stats.refreshes,
                skystonesSpent: stats.skystonesSpent,
                covenantBookmarks: stats.covenantBookmarks,
                mysticMedals: stats.mysticMedals,
                friendshipBookmarks: stats.friendshipBookmarks,
                estimatedGoldSpent: stats.estimatedGoldSpent
            )
            try? SessionHistoryStore.append(record)
            reloadHistory()
        }

        if config.notifyOnFinish {
            AlertNotifier.notify(
                title: "E7 Shop Reroller — \(reason)",
                body: "\(stats.refreshes) refreshes (\(stats.skystonesSpent) SS) · +\(stats.covenantBookmarks) Covenant BM · +\(stats.mysticMedals) Mystic Medals"
            )
        }
    }

    // MARK: - Main Automation Loop

    private func runLoop() async {
        var consecutiveUnknownScreens = 0
        var lastKnownWindow: WindowInfo?

        defer {
            if isRunning {
                isRunning = false
                finalizeSession(reason: lastStopReason ?? statusText)
            }
            runTask = nil
        }

        do {
            while !Task.isCancelled {
                try checkFailsafe()
                let snapshotConfig = config

                if lastKnownWindow == nil {
                    guard let win = try await WindowCapture.findTargetWindow(titleContains: snapshotConfig.windowTitleContains) else {
                        appendLog(.error, "Window matching \"\(snapshotConfig.windowTitleContains)\" not found.")
                        statusText = "Window not found"
                        isRunning = false
                        return
                    }
                    lastKnownWindow = win
                    detectedWindow = win
                    InputController.focusApp(pid: win.pid)
                    try await Task.sleep(for: .milliseconds(250))
                }

                // 1. Scan & buy top visible slots
                statusText = "Scanning top slots..."
                let topResult = try await scanAndBuyVisible(
                    windowHint: lastKnownWindow,
                    config: snapshotConfig,
                    consecutiveUnknown: &consecutiveUnknownScreens
                )
                lastKnownWindow = topResult.window
                if topResult.shouldStop {
                    isRunning = false
                    return
                }
                if topResult.retryCycle {
                    continue
                }

                // 2. Scroll down to reveal bottom slots
                try checkFailsafe()
                statusText = "Scrolling down..."
                switch snapshotConfig.scrollMethod {
                case .drag:
                    try await InputController.dragScrollDown(in: lastKnownWindow!.frame)
                case .wheel:
                    try await InputController.wheelScrollDown(in: lastKnownWindow!.frame)
                }
                try await sleepSeconds(snapshotConfig.actionDelaySeconds + 0.15)

                // 3. Scan & buy bottom visible slots
                statusText = "Scanning bottom slots..."
                let bottomResult = try await scanAndBuyVisible(
                    windowHint: lastKnownWindow,
                    config: snapshotConfig,
                    consecutiveUnknown: &consecutiveUnknownScreens
                )
                lastKnownWindow = bottomResult.window
                if bottomResult.shouldStop {
                    isRunning = false
                    return
                }
                if bottomResult.retryCycle {
                    continue
                }

                // 4. Verify Skystone & Gold limits BEFORE refreshing
                if snapshotConfig.maxSkystones > 0 && stats.skystonesSpent + 3 > snapshotConfig.maxSkystones {
                    statusText = "Reached Skystone limit"
                    appendLog(.success, "Reached Skystone spend limit (\(stats.skystonesSpent)/\(snapshotConfig.maxSkystones)). Done!")
                    isRunning = false
                    return
                }
                if let ss = stats.currentSkystones, snapshotConfig.minSkystones > 0, ss - 3 < snapshotConfig.minSkystones {
                    statusText = "Skystone reserve reached"
                    appendLog(.warning, "Stopped to preserve minimum Skystones (\(Self.formatNumber(ss)) left).")
                    isRunning = false
                    return
                }
                if let gold = stats.currentGold, gold < snapshotConfig.minGold {
                    statusText = "Gold threshold reached"
                    appendLog(.warning, "Stopped: Gold (\(Self.formatNumber(gold))) is below minimum (\(Self.formatNumber(snapshotConfig.minGold))).")
                    isRunning = false
                    return
                }

                // 5. Refresh the shop
                try checkFailsafe()
                statusText = "Refreshing shop..."
                var refreshRect = bottomResult.latestState.refreshButtonRect
                if refreshRect == nil {
                    let (recheckState, recheckInfo) = try await captureAndParse(
                        windowID: lastKnownWindow?.windowID,
                        config: snapshotConfig
                    )
                    lastKnownWindow = recheckInfo
                    detectedWindow = recheckInfo
                    refreshRect = recheckState.refreshButtonRect
                }

                guard let refreshButton = refreshRect else {
                    appendLog(.error, "Could not locate Refresh button. Stopping safely.")
                    statusText = "Refresh button missing"
                    isRunning = false
                    return
                }

                try await InputController.click(normalized: refreshButton.center, in: lastKnownWindow!.frame)
                try await sleepSeconds(snapshotConfig.actionDelaySeconds)

                // Wait for Refresh confirmation dialog
                var confirmRect: NormalizedRect?
                for attempt in 0..<2 {
                    try checkFailsafe()
                    let (modalState, modalInfo) = try await captureAndParse(
                        windowID: lastKnownWindow?.windowID,
                        config: snapshotConfig
                    )
                    lastKnownWindow = modalInfo
                    detectedWindow = modalInfo
                    if let rect = modalState.modalConfirmButtonRect {
                        confirmRect = rect
                        break
                    }
                    if attempt == 0 {
                        try await sleepSeconds(0.35)
                    }
                }

                guard let confirmButton = confirmRect else {
                    appendLog(.error, "Refresh confirmation popup did not appear (out of Skystones or unexpected screen). Stopping.")
                    statusText = "Confirm popup missing"
                    isRunning = false
                    return
                }

                try await InputController.click(normalized: confirmButton.center, in: lastKnownWindow!.frame)
                stats.refreshes += 1
                stats.skystonesSpent += 3
                appendLog(.info, "Refreshed shop (#\(stats.refreshes), \(stats.skystonesSpent) SS spent).")
                try await sleepSeconds(snapshotConfig.refreshDelaySeconds)
            }
        } catch is CancellationError {
            // Normal cancellation via stop()
        } catch {
            appendLog(.error, "Stopped with error: \(error.localizedDescription)")
            statusText = "Error"
            isRunning = false
        }
    }

    private struct ScanBuyResult {
        var window: WindowInfo
        var latestState: ShopScreenState
        var shouldStop: Bool
        var retryCycle: Bool
    }

    private func scanAndBuyVisible(
        windowHint: WindowInfo?,
        config snapshotConfig: RerollConfig,
        consecutiveUnknown: inout Int
    ) async throws -> ScanBuyResult {
        var currentWindow = windowHint
        var skippedRowCentersY: [Double] = []
        var latestState = ShopScreenState(
            isSecretShop: false,
            gold: nil,
            skystones: nil,
            refreshButtonRect: nil,
            modalBuyButtonRect: nil,
            modalConfirmButtonRect: nil,
            modalCancelButtonRect: nil,
            detectedRows: [],
            allItemLikeTitles: []
        )

        for _ in 0..<4 {
            try checkFailsafe()
            let (state, info) = try await captureAndParse(
                windowID: currentWindow?.windowID,
                config: snapshotConfig
            )
            currentWindow = info
            detectedWindow = info
            latestState = state

            if let g = state.gold { stats.currentGold = g }
            if let s = state.skystones { stats.currentSkystones = s }

            if !state.isSecretShop {
                consecutiveUnknown += 1
                appendLog(.warning, "Secret Shop UI not detected (attempt \(consecutiveUnknown)/4).")
                if consecutiveUnknown >= 4 {
                    statusText = "Secret Shop not visible"
                    appendLog(.error, "Aborted: Secret Shop screen was not visible for 4 consecutive checks.")
                    return ScanBuyResult(window: info, latestState: state, shouldStop: true, retryCycle: false)
                }
                try await sleepSeconds(0.55)
                return ScanBuyResult(window: info, latestState: state, shouldStop: false, retryCycle: true)
            }

            consecutiveUnknown = 0

            if let gold = state.gold, gold < snapshotConfig.minGold {
                statusText = "Gold threshold reached"
                appendLog(.warning, "Stopped: Gold (\(Self.formatNumber(gold))) is below minimum (\(Self.formatNumber(snapshotConfig.minGold))).")
                return ScanBuyResult(window: info, latestState: state, shouldStop: true, retryCycle: false)
            }

            let targets = snapshotConfig.enabledTargets
            guard let rowToBuy = state.detectedRows.first(where: { row in
                targets.contains(row.target)
                    && row.canBuy
                    && !skippedRowCentersY.contains(where: { abs($0 - row.titleRect.midY) < 0.05 })
            }), let buyRect = rowToBuy.buyButtonRect else {
                break
            }

            statusText = "Buying \(rowToBuy.target.shortName)..."
            try await InputController.click(normalized: buyRect.center, in: info.frame)
            try await sleepSeconds(snapshotConfig.actionDelaySeconds)

            // Verify purchase confirmation modal appeared
            var modalBuyRect: NormalizedRect?
            for attempt in 0..<2 {
                try checkFailsafe()
                let (modalState, modalInfo) = try await captureAndParse(
                    windowID: info.windowID,
                    config: snapshotConfig
                )
                currentWindow = modalInfo
                detectedWindow = modalInfo
                if let rect = modalState.modalBuyButtonRect {
                    modalBuyRect = rect
                    break
                }
                if attempt == 0 {
                    try await sleepSeconds(0.35)
                }
            }

            if let modalBuy = modalBuyRect {
                try await InputController.click(normalized: modalBuy.center, in: currentWindow!.frame)
                stats.recordPurchase(rowToBuy.target)
                appendLog(.success, "Bought \(rowToBuy.target.displayName) (+\(rowToBuy.target.quantityPerPurchase)).")
                try await sleepSeconds(snapshotConfig.actionDelaySeconds + 0.15)
            } else {
                skippedRowCentersY.append(rowToBuy.titleRect.midY)
                appendLog(.warning, "Buy modal did not open for \(rowToBuy.target.displayName); skipping row.")
            }
        }

        return ScanBuyResult(
            window: currentWindow!,
            latestState: latestState,
            shouldStop: false,
            retryCycle: false
        )
    }

    // MARK: - Helpers

    private func captureAndParse(
        windowID: CGWindowID? = nil,
        config snapshotConfig: RerollConfig
    ) async throws -> (ShopScreenState, WindowInfo) {
        let resolvedID: CGWindowID
        if let windowID {
            resolvedID = windowID
        } else if let found = try await WindowCapture.findTargetWindow(titleContains: snapshotConfig.windowTitleContains) {
            resolvedID = found.windowID
        } else {
            throw WindowCaptureError.windowNotFound(snapshotConfig.windowTitleContains)
        }

        let (image, info) = try await WindowCapture.captureWindow(
            windowID: resolvedID,
            titleFallback: snapshotConfig.windowTitleContains
        )

        let requireGreen = snapshotConfig.requireGreenBuyButton
        let state = try await Task.detached(priority: .userInitiated) {
            let tokens = try VisionOCR.recognizeText(in: image, accurate: true)
            let checker: ((NormalizedRect) -> Bool)? = requireGreen
                ? { rect in VisionOCR.isGreenButton(in: image, rect: rect) }
                : nil
            return ShopParser.parse(tokens: tokens, buttonGreenChecker: checker)
        }.value

        return (state, info)
    }

    private func checkFailsafe() throws {
        try Task.checkCancellation()
        if config.cornerFailsafeEnabled && InputController.isCursorInFailsafeCorner() {
            appendLog(.warning, "Top-left corner mouse failsafe triggered.")
            statusText = "Failsafe triggered"
            throw CancellationError()
        }
    }

    private func sleepSeconds(_ seconds: Double) async throws {
        let clampedMs = max(50, Int((seconds * 1000.0).rounded()))
        try await Task.sleep(for: .milliseconds(clampedMs))
    }

    private func appendLog(_ level: LogEntry.Level, _ message: String) {
        logs.append(LogEntry(level: level, message: message))
        if logs.count > 200 {
            logs.removeFirst(logs.count - 200)
        }
    }

    public static func formatNumber(_ value: Int) -> String {
        NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
    }
}
