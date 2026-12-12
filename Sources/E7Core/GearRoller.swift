import CoreGraphics
import Foundation

public enum RollMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case speedCheck
    case scoreCheck

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .speedCheck: return "Speed Check"
        case .scoreCheck: return "Score Check"
        }
    }
}

public enum RollVerdict: String, Codable, Sendable {
    case keepRolling
    case targetReached
    case missedThreshold
    case stoppedSafety
}

public struct GearRollPolicy: Equatable, Codable, Sendable {
    public var mode: RollMode = .speedCheck
    public var targetEnhanceLevel: Int = 9
    public var minSpeedAt3: Double = 6
    public var minSpeedAt6: Double = 10
    public var minSpeedAt9: Double = 13
    public var minScoreAt3: Int = 42
    public var minScoreAt6: Int = 56
    public var minScoreAt9: Int = 70
    public var maxSteps: Int = 4
    public var minGold: Int = 500_000
    public var enhanceWaitSeconds: Double = 1.40

    public init(
        mode: RollMode = .speedCheck,
        targetEnhanceLevel: Int = 9,
        minSpeedAt3: Double = 6,
        minSpeedAt6: Double = 10,
        minSpeedAt9: Double = 13,
        minScoreAt3: Int = 42,
        minScoreAt6: Int = 56,
        minScoreAt9: Int = 70,
        maxSteps: Int = 4,
        minGold: Int = 500_000,
        enhanceWaitSeconds: Double = 1.40
    ) {
        self.mode = mode
        self.targetEnhanceLevel = targetEnhanceLevel
        self.minSpeedAt3 = minSpeedAt3
        self.minSpeedAt6 = minSpeedAt6
        self.minSpeedAt9 = minSpeedAt9
        self.minScoreAt3 = minScoreAt3
        self.minScoreAt6 = minScoreAt6
        self.minScoreAt9 = minScoreAt9
        self.maxSteps = maxSteps
        self.minGold = minGold
        self.enhanceWaitSeconds = enhanceWaitSeconds
    }
}

public struct GearRollStep: Equatable, Codable, Sendable {
    public var step: Int
    public var before: EnhanceScreenState
    public var after: EnhanceScreenState?

    public init(step: Int, before: EnhanceScreenState, after: EnhanceScreenState?) {
        self.step = step
        self.before = before
        self.after = after
    }
}

public struct GearRollReport: Equatable, Codable, Sendable {
    public var verdict: RollVerdict
    public var reason: String
    public var stepsTaken: Int
    public var finalEquipment: EquipmentCard?
    public var steps: [GearRollStep]

    public init(
        verdict: RollVerdict,
        reason: String,
        stepsTaken: Int,
        finalEquipment: EquipmentCard?,
        steps: [GearRollStep]
    ) {
        self.verdict = verdict
        self.reason = reason
        self.stepsTaken = stepsTaken
        self.finalEquipment = finalEquipment
        self.steps = steps
    }
}

/// Evaluates and executes step-by-step gear enhancement with speed-check / score-check breakpoints.
public enum GearRoller {
    /// Pure threshold evaluator used both before each live step and in unit tests.
    public static func evaluateStep(
        state: EnhanceScreenState,
        gold: Int?,
        policy: GearRollPolicy,
        stepsTaken: Int
    ) -> (shouldContinue: Bool, verdict: RollVerdict, reason: String) {
        if let gold, gold < policy.minGold {
            return (false, .stoppedSafety, "Gold (\(gold)) is below minimum reserve (\(policy.minGold)).")
        }
        if stepsTaken >= policy.maxSteps {
            return (false, .stoppedSafety, "Reached max step budget (\(policy.maxSteps)).")
        }

        let card = state.equipment
        let level = inferredEnhanceLevel(for: state)
        if level >= policy.targetEnhanceLevel {
            return (false, .targetReached, "Reached target +\(level) (>= +\(policy.targetEnhanceLevel)).")
        }

        let speed = card.substats.first(where: { $0.name == "Speed" })?.numericValue ?? 0
        let es = card.equipmentScore

        switch policy.mode {
        case .speedCheck:
            if level == 0 && speed <= 0 {
                return (false, .missedThreshold, "Item has no Speed substat to speed-check.")
            }
            if level >= 3 && level < 6 && speed < policy.minSpeedAt3 {
                return (false, .missedThreshold, "At +\(level), Speed \(Int(speed)) < minSpeedAt3 (\(Int(policy.minSpeedAt3))).")
            }
            if level >= 6 && level < 9 && speed < policy.minSpeedAt6 {
                return (false, .missedThreshold, "At +\(level), Speed \(Int(speed)) < minSpeedAt6 (\(Int(policy.minSpeedAt6))).")
            }
            if level >= 9 && speed < policy.minSpeedAt9 {
                return (false, .missedThreshold, "At +\(level), Speed \(Int(speed)) < minSpeedAt9 (\(Int(policy.minSpeedAt9))).")
            }
            return (true, .keepRolling, "Speed \(Int(speed)) at +\(level) passes threshold.")

        case .scoreCheck:
            if let es {
                if level >= 3 && level < 6 && es < policy.minScoreAt3 {
                    return (false, .missedThreshold, "At +\(level), Equipment Score \(es) < minScoreAt3 (\(policy.minScoreAt3)).")
                }
                if level >= 6 && level < 9 && es < policy.minScoreAt6 {
                    return (false, .missedThreshold, "At +\(level), Equipment Score \(es) < minScoreAt6 (\(policy.minScoreAt6)).")
                }
                if level >= 9 && es < policy.minScoreAt9 {
                    return (false, .missedThreshold, "At +\(level), Equipment Score \(es) < minScoreAt9 (\(policy.minScoreAt9)).")
                }
            }
            return (true, .keepRolling, "Score check at +\(level) passes threshold.")
        }
    }

    public static func inferredEnhanceLevel(for state: EnhanceScreenState) -> Int {
        if let explicit = state.equipment.enhanceLevel {
            return explicit
        }
        if state.expNeeded == 525 { return 0 }
        let totalRolls = state.equipment.substats.compactMap(\.rollCount).reduce(0, +)
        return totalRolls * 3
    }

    public static func runLive(
        windowTitle: String = "Epic Seven",
        policy: GearRollPolicy,
        onLog: (@Sendable (String) -> Void)? = nil
    ) async throws -> GearRollReport {
        guard WindowCapture.hasScreenRecordingPermission() else {
            throw WindowCaptureError.permissionDenied
        }
        guard InputController.hasAccessibilityPermission() else {
            throw InputError.accessibilityDenied
        }
        guard let initialWin = try await WindowCapture.findTargetWindow(titleContains: windowTitle) else {
            throw WindowCaptureError.windowNotFound(windowTitle)
        }

        await MainActor.run { InputController.focusApp(pid: initialWin.pid) }
        try await Task.sleep(for: .milliseconds(150))

        var steps: [GearRollStep] = []
        var latestCard: EquipmentCard?

        while true {
            try Task.checkCancellation()
            if InputController.isCursorInFailsafeCorner() {
                return GearRollReport(
                    verdict: .stoppedSafety,
                    reason: "Top-left corner mouse failsafe triggered.",
                    stepsTaken: steps.count,
                    finalEquipment: latestCard,
                    steps: steps
                )
            }

            let (img, info) = try await WindowCapture.captureWindow(
                windowID: initialWin.windowID,
                titleFallback: windowTitle
            )
            let tokens = try VisionOCR.recognizeText(in: img, accurate: true)
            let inspection = GameScreenParsers.inspect(tokens: tokens, image: img)

            guard inspection.screen == .enhanceEquipment, let state = inspection.enhanceState else {
                throw ScannerError.wrongScreen(expected: "enhanceEquipment", actual: inspection.screen)
            }

            latestCard = state.equipment
            let check = evaluateStep(state: state, gold: inspection.gold, policy: policy, stepsTaken: steps.count)
            onLog?(check.reason)

            if !check.shouldContinue {
                return GearRollReport(
                    verdict: check.verdict,
                    reason: check.reason,
                    stepsTaken: steps.count,
                    finalEquipment: latestCard,
                    steps: steps
                )
            }

            let autoSelectPt = state.autoSelectButton?.center ?? NormalizedPoint(x: 0.77, y: 0.92)
            let enhancePt = state.enhanceButton?.center ?? NormalizedPoint(x: 0.54, y: 0.92)

            try await InputController.click(normalized: autoSelectPt, in: info.frame)
            try await Task.sleep(for: .milliseconds(350))
            try await InputController.click(normalized: enhancePt, in: info.frame)
            let waitMs = max(500, Int((policy.enhanceWaitSeconds * 1000.0).rounded()))
            try await Task.sleep(for: .milliseconds(waitMs))

            let (afterImg, _) = try await WindowCapture.captureWindow(
                windowID: info.windowID,
                titleFallback: windowTitle
            )
            let afterTokens = try VisionOCR.recognizeText(in: afterImg, accurate: true)
            let afterInspection = GameScreenParsers.inspect(tokens: afterTokens, image: afterImg)
            if let afterCard = afterInspection.equipmentCard {
                latestCard = afterCard
            }

            steps.append(GearRollStep(step: steps.count + 1, before: state, after: afterInspection.enhanceState))
        }
    }
}
