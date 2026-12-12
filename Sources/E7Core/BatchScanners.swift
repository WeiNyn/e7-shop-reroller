import CoreGraphics
import Foundation

public struct HeroRosterReport: Equatable, Codable, Sendable {
    public var scannedAt: Date
    public var rosterUsage: String?
    public var totalScanned: Int
    public var heroes: [HeroStats]

    public init(
        scannedAt: Date = Date(),
        rosterUsage: String? = nil,
        totalScanned: Int,
        heroes: [HeroStats]
    ) {
        self.scannedAt = scannedAt
        self.rosterUsage = rosterUsage
        self.totalScanned = totalScanned
        self.heroes = heroes
    }
}

public enum ScannerError: Error, LocalizedError {
    case wrongScreen(expected: String, actual: GameScreenKind)
    case abortedFailsafe

    public var errorDescription: String? {
        switch self {
        case .wrongScreen(let expected, let actual):
            return "Expected \(expected) screen, but detected \(actual.rawValue)."
        case .abortedFailsafe:
            return "Aborted: top-left corner mouse failsafe triggered."
        }
    }
}

/// Sweeps Inventory or Manage Equipment grids via clicks and drags to produce a structured gear audit.
public enum InventoryScanner {
    public static func scan(
        windowTitle: String = "Epic Seven",
        expectedScreen: GameScreenKind? = nil,
        maxCount: Int = 20,
        rules: GearAuditRules = GearAuditRules(),
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> InventoryScanReport {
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

        let (firstImg, firstInfo) = try await WindowCapture.captureWindow(
            windowID: initialWin.windowID,
            titleFallback: windowTitle
        )
        let firstTokens = try VisionOCR.recognizeText(in: firstImg, accurate: true)
        let firstInspection = GameScreenParsers.inspect(tokens: firstTokens, image: firstImg)

        let activeScreen = expectedScreen ?? firstInspection.screen
        guard activeScreen == .inventory || activeScreen == .manageEquipment else {
            throw ScannerError.wrongScreen(expected: "inventory or manageEquipment", actual: firstInspection.screen)
        }
        if firstInspection.screen != activeScreen {
            throw ScannerError.wrongScreen(expected: activeScreen.rawValue, actual: firstInspection.screen)
        }

        let cols = activeScreen == .inventory ? 5 : 8
        let rows = activeScreen == .inventory ? 4 : 3

        var items: [ScannedGearItem] = []
        var seenSignatures: Set<String> = []
        var page = 0
        var emptyScrollStreak = 0

        while items.count < maxCount && emptyScrollStreak < 2 {
            try Task.checkCancellation()
            if InputController.isCursorInFailsafeCorner() {
                throw ScannerError.abortedFailsafe
            }

            var addedThisPage = 0
            for r in 0..<rows {
                for c in 0..<cols {
                    if items.count >= maxCount { break }
                    try Task.checkCancellation()
                    if InputController.isCursorInFailsafeCorner() {
                        throw ScannerError.abortedFailsafe
                    }

                    let pt: NormalizedPoint = activeScreen == .inventory
                        ? NormalizedPoint(x: 0.155 + Double(c) * 0.1075, y: 0.335 + Double(r) * 0.165)
                        : NormalizedPoint(x: 0.495 + Double(c) * 0.064, y: 0.475 + Double(r) * 0.175)

                    try await InputController.click(normalized: pt, in: firstInfo.frame)
                    try await Task.sleep(for: .milliseconds(220))

                    let (img, _) = try await WindowCapture.captureWindow(
                        windowID: firstInfo.windowID,
                        titleFallback: windowTitle
                    )
                    let tokens = try VisionOCR.recognizeText(in: img, accurate: true)
                    let inspection = GameScreenParsers.inspect(tokens: tokens, image: img)
                    guard let card = inspection.equipmentCard else { continue }

                    let sig = signature(for: card)
                    if seenSignatures.contains(sig) {
                        continue
                    }
                    seenSignatures.insert(sig)

                    let eval = GearEvaluator.evaluate(card, rules: rules)
                    items.append(ScannedGearItem(page: page, row: r, col: c, equipment: card, evaluation: eval))
                    addedThisPage += 1
                    onProgress?("Scanned \(items.count)/\(maxCount): \(card.name ?? "Unknown") [\(eval.tag.rawValue)]")
                }
                if items.count >= maxCount { break }
            }

            if items.count >= maxCount { break }
            emptyScrollStreak = addedThisPage == 0 ? emptyScrollStreak + 1 : 0

            // Scroll grid down one page
            if activeScreen == .inventory {
                try await InputController.drag(
                    from: NormalizedPoint(x: 0.37, y: 0.85),
                    to: NormalizedPoint(x: 0.37, y: 0.26),
                    in: firstInfo.frame
                )
            } else {
                try await InputController.drag(
                    from: NormalizedPoint(x: 0.72, y: 0.84),
                    to: NormalizedPoint(x: 0.72, y: 0.43),
                    in: firstInfo.frame
                )
            }
            try await Task.sleep(for: .milliseconds(350))
            page += 1
        }

        return InventoryScanReport(
            screen: activeScreen,
            totalScanned: items.count,
            keepCount: items.filter { $0.evaluation.tag == .keep }.count,
            speedCheckCount: items.filter { $0.evaluation.tag == .speedCheck }.count,
            rollCandidateCount: items.filter { $0.evaluation.tag == .rollCandidate }.count,
            extractOrSellCount: items.filter { $0.evaluation.tag == .extractOrSell }.count,
            items: items
        )
    }

    private static func signature(for card: EquipmentCard) -> String {
        let subSig = card.substats.map { "\($0.name)=\($0.value)" }.joined(separator: "|")
        return "\(card.name ?? "")#\(card.slot ?? "")#\(card.mainStat?.value ?? "")#\(subSig)#\(card.equipmentScore ?? -1)#\(card.isEquipped ?? false)"
    }
}

/// Walks the right-hand hero roster on Hero Details and exports unique `HeroStats` entries.
public enum HeroRosterScanner {
    public static func scan(
        windowTitle: String = "Epic Seven",
        maxCount: Int = 20,
        onProgress: (@Sendable (String) -> Void)? = nil
    ) async throws -> HeroRosterReport {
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

        let (firstImg, firstInfo) = try await WindowCapture.captureWindow(
            windowID: initialWin.windowID,
            titleFallback: windowTitle
        )
        let firstTokens = try VisionOCR.recognizeText(in: firstImg, accurate: true)
        let firstInspection = GameScreenParsers.inspect(tokens: firstTokens, image: firstImg)

        guard firstInspection.screen == .heroDetails else {
            throw ScannerError.wrongScreen(expected: "heroDetails", actual: firstInspection.screen)
        }

        var heroes: [HeroStats] = []
        var seenNames: Set<String> = []
        let rosterUsage = firstInspection.heroRosterUsage

        if let initialHero = firstInspection.heroStats {
            let key = normalizeHeroKey(initialHero)
            if !key.isEmpty {
                seenNames.insert(key)
                heroes.append(initialHero)
                onProgress?("Hero 1/\(maxCount): \(initialHero.name ?? "Unknown") (CP \(initialHero.cp ?? 0))")
            }
        }

        let rowYs = [0.43, 0.51, 0.59, 0.67, 0.75, 0.83]
        var emptyScrollStreak = 0

        while heroes.count < maxCount && emptyScrollStreak < 2 {
            try Task.checkCancellation()
            if InputController.isCursorInFailsafeCorner() {
                throw ScannerError.abortedFailsafe
            }

            var addedThisPage = 0
            for y in rowYs {
                if heroes.count >= maxCount { break }
                try Task.checkCancellation()
                if InputController.isCursorInFailsafeCorner() {
                    throw ScannerError.abortedFailsafe
                }

                try await InputController.click(normalized: NormalizedPoint(x: 0.88, y: y), in: firstInfo.frame)
                try await Task.sleep(for: .milliseconds(280))

                let (img, _) = try await WindowCapture.captureWindow(
                    windowID: firstInfo.windowID,
                    titleFallback: windowTitle
                )
                let tokens = try VisionOCR.recognizeText(in: img, accurate: true)
                let inspection = GameScreenParsers.inspect(tokens: tokens, image: img)
                guard let hero = inspection.heroStats else { continue }

                let key = normalizeHeroKey(hero)
                guard !key.isEmpty, !seenNames.contains(key) else { continue }
                seenNames.insert(key)
                heroes.append(hero)
                addedThisPage += 1
                onProgress?("Hero \(heroes.count)/\(maxCount): \(hero.name ?? "Unknown") (CP \(hero.cp ?? 0))")
            }

            if heroes.count >= maxCount { break }
            emptyScrollStreak = addedThisPage == 0 ? emptyScrollStreak + 1 : 0

            try await InputController.drag(
                from: NormalizedPoint(x: 0.88, y: 0.82),
                to: NormalizedPoint(x: 0.88, y: 0.38),
                in: firstInfo.frame
            )
            try await Task.sleep(for: .milliseconds(350))
        }

        return HeroRosterReport(
            rosterUsage: rosterUsage,
            totalScanned: heroes.count,
            heroes: heroes
        )
    }

    private static func normalizeHeroKey(_ hero: HeroStats) -> String {
        let base = (hero.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !base.isEmpty { return base }
        return "\(hero.cp ?? 0)-\(hero.attack?.total ?? 0)-\(hero.speed?.total ?? 0)"
    }
}
