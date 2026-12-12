import Foundation
import Testing
@testable import E7Core

struct FeatureSuiteTests {
    private func token(_ text: String, x: Double, y: Double, w: Double = 0.05, h: Double = 0.025) -> OCRToken {
        OCRToken(
            text: text,
            rect: NormalizedRect(x: x - w * 0.5, y: y - h * 0.5, width: w, height: h)
        )
    }

    @Test func parsesSwapPreviewWithSignedDeltas() {
        let tokens: [OCRToken] = [
            token("- Manage Equipment", x: 0.103, y: 0.132),
            token("Tamarinne tata", x: 0.133, y: 0.215),
            token("Еpic", x: 0.127, y: 0.283),
            token("Weapon", x: 0.137, y: 0.310),
            token("Ancient Drake Bonesword", x: 0.150, y: 0.340),
            token("Attack", x: 0.084, y: 0.451),
            token("525", x: 0.206, y: 0.451),
            token("Equipment Score", x: 0.100, y: 0.657),
            token("95", x: 0.212, y: 0.657),
            // Middle swap comparison column (including merged CP+delta and leading icon-noise digit)
            token("107,745 36", x: 0.315, y: 0.528, w: 0.08),
            token("1728", x: 0.286, y: 0.577),
            token("25", x: 0.347, y: 0.575),
            token("1294", x: 0.289, y: 0.607),
            token("16160", x: 0.283, y: 0.639),
            token("787", x: 0.350, y: 0.635),
            token("209", x: 0.285, y: 0.667),
            token("1", x: 0.344, y: 0.665),
            token("4 29.0%", x: 0.283, y: 0.695),
            token("150.0%", x: 0.294, y: 0.727),
            token("72.0%", x: 0.282, y: 0.755),
            token("9.0%", x: 0.359, y: 0.758),
            token("116.0%", x: 0.285, y: 0.785),
            token("19.0%", x: 0.356, y: 0.785),
            token("3.0%", x: 0.289, y: 0.815),
        ]

        let inspection = GameScreenParsers.inspect(tokens: tokens) { rect in
            // Blue negative deltas for CP (-36), HP (-787), EFF (-9.0%)
            if abs(rect.midY - 0.528) < 0.015 || abs(rect.midY - 0.635) < 0.015 || abs(rect.midY - 0.758) < 0.015 {
                return -1
            }
            return 1
        }

        let preview = inspection.swapPreview
        #expect(preview != nil)
        #expect(preview?.heroName == "Tamarinne")
        #expect(preview?.newCP == 107_745)
        #expect(preview?.cpDelta == -36)
        #expect(preview?.attack == SwapPreviewStat(newValue: 1728, delta: 25, isPercent: false))
        #expect(preview?.defense == SwapPreviewStat(newValue: 1294, delta: nil, isPercent: false))
        #expect(preview?.health == SwapPreviewStat(newValue: 16160, delta: -787, isPercent: false))
        #expect(preview?.speed == SwapPreviewStat(newValue: 209, delta: 1, isPercent: false))
        #expect(preview?.critChance == SwapPreviewStat(newValue: 29.0, delta: nil, isPercent: true))
        #expect(preview?.effectiveness == SwapPreviewStat(newValue: 72.0, delta: -9.0, isPercent: true))
        #expect(preview?.effectResistance == SwapPreviewStat(newValue: 116.0, delta: 19.0, isPercent: true))
    }

    @Test func evaluatesGearTriageTags() {
        let locked = EquipmentCard(sourceScreen: .inventory, rarity: "Heroic", isLocked: true)
        #expect(GearEvaluator.evaluate(locked).tag == .keep)

        let speedBase = EquipmentCard(
            sourceScreen: .inventory,
            rarity: "Heroic",
            enhanceLevel: 0,
            isLocked: false,
            substats: [EquipmentStat(name: "Speed", value: "4", numericValue: 4, isPercent: false)],
            equipmentScore: 24,
            estimatedGearScore: 8.0
        )
        #expect(GearEvaluator.evaluate(speedBase).tag == .speedCheck)

        let highBaseEpic = EquipmentCard(
            sourceScreen: .enhanceEquipment,
            rarity: "Epic",
            enhanceLevel: 0,
            isLocked: false,
            substats: [
                EquipmentStat(name: "Attack", value: "8%", numericValue: 8, isPercent: true),
                EquipmentStat(name: "Critical Hit Damage", value: "7%", numericValue: 7, isPercent: true),
                EquipmentStat(name: "Health", value: "7%", numericValue: 7, isPercent: true),
                EquipmentStat(name: "Effectiveness", value: "8%", numericValue: 8, isPercent: true),
            ],
            equipmentScore: 35,
            estimatedGearScore: 31.0
        )
        #expect(GearEvaluator.evaluate(highBaseEpic).tag == .rollCandidate)

        let bricked = EquipmentCard(
            sourceScreen: .inventory,
            rarity: "Heroic",
            enhanceLevel: 0,
            isLocked: false,
            substats: [EquipmentStat(name: "Health", value: "4%", numericValue: 4, isPercent: true)],
            equipmentScore: 14,
            estimatedGearScore: 4.0
        )
        #expect(GearEvaluator.evaluate(bricked).tag == .extractOrSell)
    }

    @Test func gearRollerStopsAndContinuesCorrectly() {
        let policy = GearRollPolicy(mode: .speedCheck, targetEnhanceLevel: 9, minSpeedAt3: 6, minSpeedAt6: 10, maxSteps: 3, minGold: 500_000)

        let state0 = EnhanceScreenState(
            equipment: EquipmentCard(
                sourceScreen: .enhanceEquipment,
                enhanceLevel: 0,
                substats: [EquipmentStat(name: "Speed", value: "4", numericValue: 4, isPercent: false)]
            ),
            expNeeded: 525
        )
        #expect(GearRoller.evaluateStep(state: state0, gold: 1_000_000, policy: policy, stepsTaken: 0).shouldContinue)

        let missedAt3 = EnhanceScreenState(
            equipment: EquipmentCard(
                sourceScreen: .enhanceEquipment,
                enhanceLevel: 3,
                substats: [EquipmentStat(name: "Speed", value: "4", numericValue: 4, isPercent: false)]
            )
        )
        let resMiss = GearRoller.evaluateStep(state: missedAt3, gold: 1_000_000, policy: policy, stepsTaken: 1)
        #expect(!resMiss.shouldContinue)
        #expect(resMiss.verdict == .missedThreshold)

        let hitAt9 = EnhanceScreenState(
            equipment: EquipmentCard(
                sourceScreen: .enhanceEquipment,
                enhanceLevel: 9,
                substats: [EquipmentStat(name: "Speed", value: "14", numericValue: 14, isPercent: false)]
            )
        )
        let resDone = GearRoller.evaluateStep(state: hitAt9, gold: 1_000_000, policy: policy, stepsTaken: 2)
        #expect(!resDone.shouldContinue)
        #expect(resDone.verdict == .targetReached)

        let lowGold = GearRoller.evaluateStep(state: state0, gold: 200_000, policy: policy, stepsTaken: 0)
        #expect(!lowGold.shouldContinue)
        #expect(lowGold.verdict == .stoppedSafety)
    }

    @Test func sessionHistoryStoreRoundTripsAndComputesRates() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("e7-hist-\(UUID().uuidString)", isDirectory: true)
        let fileURL = tmpDir.appendingPathComponent("history.json")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let rec = ShopSessionRecord(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_000_120),
            stopReason: "Reached Skystone limit",
            refreshes: 100,
            skystonesSpent: 300,
            covenantBookmarks: 20,
            mysticMedals: 50,
            friendshipBookmarks: 5,
            estimatedGoldSpent: 1_034_000
        )

        try SessionHistoryStore.append(rec, to: fileURL)
        let summary = SessionHistoryStore.summary(from: fileURL)
        #expect(summary.sessions.count == 1)
        #expect(summary.lifetime.totalRefreshes == 100)
        #expect(summary.lifetime.skystonesPerCovenantPack == 75.0)
        #expect(summary.lifetime.skystonesPerMysticPack == 300.0)

        let csv = SessionHistoryStore.exportCSV(records: summary.sessions)
        #expect(csv.contains("started_at,ended_at,refreshes"))
        #expect(csv.contains("100,300,20,50,5,1034000,\"Reached Skystone limit\""))
    }
}
