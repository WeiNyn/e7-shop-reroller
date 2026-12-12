import CoreGraphics
import Foundation

public struct EpisodeRunConfig: Codable, Equatable, Sendable {
    public var maxStages: Int
    public var minEnergy: Int
    public var skipStory: Bool
    public var stageTimeoutSeconds: Double

    public init(
        maxStages: Int = 5,
        minEnergy: Int = 8,
        skipStory: Bool = true,
        stageTimeoutSeconds: Double = 240.0
    ) {
        self.maxStages = maxStages
        self.minEnergy = minEnergy
        self.skipStory = skipStory
        self.stageTimeoutSeconds = stageTimeoutSeconds
    }
}

public struct EpisodeRunReport: Codable, Equatable, Sendable {
    public var stagesCleared: Int
    public var clearedStages: [String]
    public var stopReason: String
    public var startingEnergy: Int?
    public var endingEnergy: Int?

    public init(
        stagesCleared: Int,
        clearedStages: [String],
        stopReason: String,
        startingEnergy: Int?,
        endingEnergy: Int?
    ) {
        self.stagesCleared = stagesCleared
        self.clearedStages = clearedStages
        self.stopReason = stopReason
        self.startingEnergy = startingEnergy
        self.endingEnergy = endingEnergy
    }
}

public enum EpisodeRunner {
    private static let autoBattleIconPoint = NormalizedPoint(x: 0.903, y: 0.112)
    private static let readyFallbackPoint = NormalizedPoint(x: 0.89, y: 0.93)
    private static let selectTeamFallbackPoint = NormalizedPoint(x: 0.88, y: 0.93)
    private static let startQuestFallbackPoint = NormalizedPoint(x: 0.90, y: 0.93)
    private static let skipFallbackPoint = NormalizedPoint(x: 0.96, y: 0.12)
    private static let skipConfirmFallbackPoint = NormalizedPoint(x: 0.57, y: 0.66)
    private static let tapToCloseFallbackPoint = NormalizedPoint(x: 0.50, y: 0.69)
    private static let stageClearTapPoint = NormalizedPoint(x: 0.50, y: 0.50)
    private static let battleResultsConfirmFallbackPoint = NormalizedPoint(x: 0.92, y: 0.92)

    public static func runLive(
        windowTitle: String = "Epic Seven",
        config: EpisodeRunConfig = EpisodeRunConfig(),
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> EpisodeRunReport {
        guard WindowCapture.hasScreenRecordingPermission() else {
            throw WindowCaptureError.permissionDenied
        }
        guard InputController.hasAccessibilityPermission() else {
            throw InputError.accessibilityDenied
        }

        var stagesCleared = 0
        var clearedStages: [String] = []
        var startingEnergy: Int?
        var endingEnergy: Int?

        var activeStageLabel: String?
        var stageStartedAt = Date()
        var lastAutoBattleTapAt: Date?
        var stageClearRecorded = false
        var consecutiveUnknownTicks = 0

        onLog?("Starting Episode runner (maxStages=\(config.maxStages), minEnergy=\(config.minEnergy), skipStory=\(config.skipStory))")

        while true {
            if InputController.isCursorInFailsafeCorner() {
                onLog?("Top-left failsafe triggered; stopping.")
                return EpisodeRunReport(
                    stagesCleared: stagesCleared,
                    clearedStages: clearedStages,
                    stopReason: "failsafe_triggered",
                    startingEnergy: startingEnergy,
                    endingEnergy: endingEnergy
                )
            }

            if Date().timeIntervalSince(stageStartedAt) > config.stageTimeoutSeconds {
                onLog?("Stage timeout exceeded (\(Int(config.stageTimeoutSeconds))s); stopping.")
                return EpisodeRunReport(
                    stagesCleared: stagesCleared,
                    clearedStages: clearedStages,
                    stopReason: "stage_timeout",
                    startingEnergy: startingEnergy,
                    endingEnergy: endingEnergy
                )
            }

            guard let windowInfo = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
                throw WindowCaptureError.windowNotFound(windowTitle)
            }
            let (image, latestInfo) = try await captureWithTimeout(
                windowID: windowInfo.windowID,
                titleFallback: windowTitle,
                timeoutSeconds: 10
            )
            let tokens = try VisionOCR.recognizeText(in: image)
            let inspection = GameScreenParsers.inspect(tokens: tokens, image: image)
            let ep = inspection.episodeState

            if let energy = ep?.currentEnergy {
                if startingEnergy == nil { startingEnergy = energy }
                endingEnergy = energy
            }

            if ep?.isInsufficientEnergyPopupVisible == true {
                onLog?("Insufficient Energy popup detected; stopping without refilling.")
                return EpisodeRunReport(
                    stagesCleared: stagesCleared,
                    clearedStages: clearedStages,
                    stopReason: "out_of_energy",
                    startingEnergy: startingEnergy,
                    endingEnergy: endingEnergy
                )
            }

            if inspection.screen != .unknown {
                consecutiveUnknownTicks = 0
            }

            switch inspection.screen {
            case .episodeSelect:
                stageClearRecorded = false
                lastAutoBattleTapAt = nil
                stageStartedAt = Date()

                if ep?.isStoryClearPopupVisible == true {
                    let pt = buttonCenter(in: inspection.buttons, label: "Tap to close") ?? tapToCloseFallbackPoint
                    onLog?("Closing Story Clear popup.")
                    try await InputController.click(normalized: pt, in: latestInfo.frame)
                    try await sleepMs(900)
                    continue
                }

                if stagesCleared >= config.maxStages {
                    onLog?("Reached maxStages (\(config.maxStages)).")
                    return EpisodeRunReport(
                        stagesCleared: stagesCleared,
                        clearedStages: clearedStages,
                        stopReason: "max_stages_reached",
                        startingEnergy: startingEnergy,
                        endingEnergy: endingEnergy
                    )
                }

                if let energy = ep?.currentEnergy, energy < config.minEnergy {
                    onLog?("Energy (\(energy)) is below minEnergy (\(config.minEnergy)); stopping.")
                    return EpisodeRunReport(
                        stagesCleared: stagesCleared,
                        clearedStages: clearedStages,
                        stopReason: "out_of_energy",
                        startingEnergy: startingEnergy,
                        endingEnergy: endingEnergy
                    )
                }

                activeStageLabel = ep?.stageLabel ?? "Stage \(stagesCleared + 1)"
                let pt = buttonCenter(in: inspection.buttons, label: "Ready") ?? readyFallbackPoint
                onLog?("Entering stage: \(activeStageLabel ?? "unknown")")
                try await InputController.click(normalized: pt, in: latestInfo.frame)
                try await sleepMs(1000)

            case .selectSupporter:
                let pt = buttonCenter(in: inspection.buttons, label: "Select Team") ?? selectTeamFallbackPoint
                onLog?("Confirming supporter -> Select Team.")
                try await InputController.click(normalized: pt, in: latestInfo.frame)
                try await sleepMs(1000)

            case .teamPrep:
                let requiredEnergy = max(ep?.energyCost ?? config.minEnergy, config.minEnergy)
                if let energy = ep?.currentEnergy, energy < requiredEnergy {
                    onLog?("Energy (\(energy)) is below required (\(requiredEnergy)); stopping.")
                    return EpisodeRunReport(
                        stagesCleared: stagesCleared,
                        clearedStages: clearedStages,
                        stopReason: "out_of_energy",
                        startingEnergy: startingEnergy,
                        endingEnergy: endingEnergy
                    )
                }
                let pt = buttonCenter(in: inspection.buttons, label: "Start Quest") ?? startQuestFallbackPoint
                stageStartedAt = Date()
                lastAutoBattleTapAt = nil
                stageClearRecorded = false
                onLog?("Starting quest (cost=\(ep?.energyCost.map(String.init) ?? "?"), energy=\(ep?.currentEnergy.map(String.init) ?? "?")).")
                try await InputController.click(normalized: pt, in: latestInfo.frame)
                try await sleepMs(2500)

            case .storyDialogue:
                lastAutoBattleTapAt = nil
                guard config.skipStory else {
                    onLog?("Story dialogue detected and skipStory=false; stopping.")
                    return EpisodeRunReport(
                        stagesCleared: stagesCleared,
                        clearedStages: clearedStages,
                        stopReason: "story_dialogue_paused",
                        startingEnergy: startingEnergy,
                        endingEnergy: endingEnergy
                    )
                }
                if ep?.isStorySkipConfirmVisible == true {
                    let pt = buttonCenter(in: inspection.buttons, label: "Confirm") ?? skipConfirmFallbackPoint
                    onLog?("Confirming story skip.")
                    try await InputController.click(normalized: pt, in: latestInfo.frame)
                    try await sleepMs(2000)
                } else {
                    let pt = buttonCenter(in: inspection.buttons, label: "Skip") ?? skipFallbackPoint
                    onLog?("Skipping story dialogue.")
                    try await InputController.click(normalized: pt, in: latestInfo.frame)
                    try await sleepMs(1000)
                }

            case .battle:
                let canTapAuto = lastAutoBattleTapAt.map { Date().timeIntervalSince($0) >= 8.0 } ?? true
                if ep?.isAutoBattlePromptingInput == true && canTapAuto {
                    onLog?("Battle waiting for input; enabling Auto-Battle.")
                    try await InputController.click(normalized: autoBattleIconPoint, in: latestInfo.frame)
                    lastAutoBattleTapAt = Date()
                    try await sleepMs(1500)
                } else {
                    try await sleepMs(3000)
                }

            case .stageClear:
                onLog?("Stage CLEAR banner detected; advancing to results.")
                try await InputController.click(normalized: stageClearTapPoint, in: latestInfo.frame)
                try await sleepMs(1500)

            case .battleResults:
                if !stageClearRecorded {
                    stagesCleared += 1
                    clearedStages.append(activeStageLabel ?? "Stage \(stagesCleared)")
                    stageClearRecorded = true
                    onLog?("Cleared \(activeStageLabel ?? "stage") (\(stagesCleared)/\(config.maxStages)).")
                }
                let pt = buttonCenter(in: inspection.buttons, label: "Confirm") ?? battleResultsConfirmFallbackPoint
                try await InputController.click(normalized: pt, in: latestInfo.frame)
                try await sleepMs(1500)

            case .unknown:
                if let tapClose = buttonCenter(in: inspection.buttons, label: "Tap to close") {
                    onLog?("Closing popup.")
                    try await InputController.click(normalized: tapClose, in: latestInfo.frame)
                    try await sleepMs(900)
                    continue
                }
                consecutiveUnknownTicks += 1
                if consecutiveUnknownTicks >= 20 {
                    onLog?("Screen remained unknown for 20 checks; stopping.")
                    return EpisodeRunReport(
                        stagesCleared: stagesCleared,
                        clearedStages: clearedStages,
                        stopReason: "unknown_screen_timeout",
                        startingEnergy: startingEnergy,
                        endingEnergy: endingEnergy
                    )
                }
                try await sleepMs(1500)

            case .secretShop, .inventory, .enhanceEquipment, .manageEquipment, .heroDetails:
                onLog?("Unexpected non-episode screen '\(inspection.screen.rawValue)'; stopping.")
                return EpisodeRunReport(
                    stagesCleared: stagesCleared,
                    clearedStages: clearedStages,
                    stopReason: "unexpected_screen_\(inspection.screen.rawValue)",
                    startingEnergy: startingEnergy,
                    endingEnergy: endingEnergy
                )
            }
        }
    }

    private static func buttonCenter(in buttons: [UIButtonTarget], label: String) -> NormalizedPoint? {
        guard let rect = buttons.first(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame })?.rect else {
            return nil
        }
        return NormalizedPoint(x: rect.midX, y: rect.midY)
    }

    private static func sleepMs(_ ms: Int) async throws {
        try await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }

    private static func captureWithTimeout(
        windowID: CGWindowID,
        titleFallback: String,
        timeoutSeconds: Double
    ) async throws -> (image: CGImage, info: WindowInfo) {
        try await withThrowingTaskGroup(of: (image: CGImage, info: WindowInfo).self) { group in
            group.addTask {
                try await WindowCapture.captureWindow(windowID: windowID, titleFallback: titleFallback)
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                throw WindowCaptureError.captureFailed("Window capture timed out after \(Int(timeoutSeconds))s")
            }
            guard let first = try await group.next() else {
                throw WindowCaptureError.captureFailed("Window capture returned no result")
            }
            group.cancelAll()
            return first
        }
    }
}
