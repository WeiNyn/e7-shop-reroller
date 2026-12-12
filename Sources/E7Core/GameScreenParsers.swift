import CoreGraphics
import Foundation

/// Calibrated screen detector and structured parsers for Epic Seven screens.
public enum GameScreenParsers {
    private static let canonicalStatsLongestFirst: [String] = [
        "Critical Hit Damage",
        "Critical Hit Chance",
        "Effect Resistance",
        "Dual Attack Chance",
        "Effectiveness",
        "Attack",
        "Defense",
        "Health",
        "Speed",
    ]

    private static let percentOnlyStats: Set<String> = [
        "Critical Hit Chance",
        "Critical Hit Damage",
        "Effectiveness",
        "Effect Resistance",
        "Dual Attack Chance",
    ]

    private static let rarities = ["Epic", "Heroic", "Rare", "Good", "Normal"]
    private static let slots = ["Weapon", "Helmet", "Armor", "Necklace", "Ring", "Boots"]

    private static let buttonLabels: [String] = [
        "Recommended Equipment",
        "Manage Equipment",
        "View Statistics",
        "Unequip All",
        "Equip All",
        "Auto Select",
        "Select Team",
        "Start Quest",
        "Tap to close",
        "Try Again",
        "Manage",
        "Modify",
        "Change",
        "Unequip",
        "Enhance",
        "Empty",
        "Refresh",
        "Confirm",
        "Cancel",
        "Search",
        "Ready",
        "Skip",
        "Buy",
    ]

    /// Normalizes common Cyrillic-to-Latin OCR homoglyphs (e.g. `Еpic` -> `Epic`, `CР` -> `CP`).
    public static func normalizeOCRText(_ text: String) -> String {
        let map: [Character: Character] = [
            "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M",
            "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X",
            "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x",
        ]
        return String(text.map { map[$0] ?? $0 })
    }

    // MARK: - Unified Screen Inspection

    public static func inspect(
        tokens rawTokens: [OCRToken],
        image: CGImage? = nil,
        deltaSignDetector: ((NormalizedRect) -> Int?)? = nil
    ) -> ScreenInspection {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }

        let screen = detectScreen(in: tokens)
        let (gold, skystones) = parseCurrencies(in: tokens)
        let energy = findRatio(in: tokens, minX: 0.52, maxX: 0.65, minY: 0.08, maxY: 0.16)
        let inventoryUsage = findRatio(in: tokens, minX: 0.82, maxX: 0.92, minY: 0.18, maxY: 0.24)
        let heroRosterUsage = findRatio(in: tokens, minX: 0.88, maxX: 0.99, minY: 0.16, maxY: 0.23)

        let resolvedSignDetector: ((NormalizedRect) -> Int?)? = deltaSignDetector ?? image.map { cgImg in
            { rect in VisionOCR.detectDeltaSign(in: cgImg, rect: rect) }
        }

        var heroStats: HeroStats?
        var equipmentCard: EquipmentCard?
        var swapPreview: SwapPreview?
        var enhanceState: EnhanceScreenState?
        var episodeState: EpisodeState?

        switch screen {
        case .inventory:
            if let parsed = parseEquipmentCard(tokens: tokens, screen: .inventory) {
                equipmentCard = enrichCard(parsed, tokens: tokens, image: image, expNeeded: nil)
            }
        case .enhanceEquipment:
            var state = parseEnhanceScreen(tokens: tokens)
            state.equipment = enrichCard(state.equipment, tokens: tokens, image: image, expNeeded: state.expNeeded)
            enhanceState = state
            equipmentCard = state.equipment
        case .manageEquipment:
            if let parsed = parseEquipmentCard(tokens: tokens, screen: .manageEquipment) {
                equipmentCard = enrichCard(parsed, tokens: tokens, image: image, expNeeded: nil)
                swapPreview = parseSwapPreview(tokens: tokens, deltaSignDetector: resolvedSignDetector)
            }
            heroStats = parseHeroStats(tokens: tokens, screen: .manageEquipment)
        case .heroDetails:
            heroStats = parseHeroStats(tokens: tokens, screen: .heroDetails)
        case .episodeSelect, .selectSupporter, .teamPrep, .storyDialogue, .battle, .stageClear, .battleResults:
            episodeState = parseEpisodeState(tokens: tokens, screen: screen, energyString: energy)
        case .secretShop, .unknown:
            break
        }

        let buttons = collectButtons(in: tokens)

        return ScreenInspection(
            screen: screen,
            gold: gold,
            skystones: skystones,
            energy: energy,
            inventoryUsage: inventoryUsage,
            heroRosterUsage: heroRosterUsage,
            heroStats: heroStats,
            equipmentCard: equipmentCard,
            swapPreview: swapPreview,
            enhanceState: enhanceState,
            episodeState: episodeState,
            buttons: buttons
        )
    }

    // MARK: - Screen Detection

    public static func detectScreen(in rawTokens: [OCRToken]) -> GameScreenKind {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }

        let headerText = tokens
            .filter { $0.rect.midX < 0.35 && $0.rect.midY >= 0.07 && $0.rect.midY <= 0.17 }
            .map { $0.text.lowercased() }
            .joined(separator: " ")

        if headerText.contains("secret shop") {
            return .secretShop
        }
        if headerText.contains("enhance equipment") {
            return .enhanceEquipment
        }
        if headerText.contains("manage equipment") {
            return .manageEquipment
        }
        if headerText.contains("inventory") {
            return .inventory
        }

        let leftColumnText = tokens
            .filter { $0.rect.midX < 0.26 && $0.rect.midY >= 0.55 && $0.rect.midY <= 0.85 }
            .map { $0.text.lowercased() }
            .joined(separator: " ")
        let bottomText = tokens
            .filter { $0.rect.midY >= 0.88 }
            .map { $0.text.lowercased() }
            .joined(separator: " ")

        if leftColumnText.contains("attack")
            && leftColumnText.contains("defense")
            && leftColumnText.contains("health")
            && (bottomText.contains("equip all") || bottomText.contains("unequip all") || bottomText.contains("hero transmission"))
        {
            return .heroDetails
        }

        if ShopParser.parse(tokens: tokens).isSecretShop {
            return .secretShop
        }

        let allLower = tokens.map { $0.text.lowercased() }.joined(separator: " ")
        let hasTopRightSkip = tokens.contains {
            $0.rect.midX >= 0.88 && $0.rect.midY >= 0.07 && $0.rect.midY <= 0.17
                && $0.text.lowercased().contains("skip")
        }
        if hasTopRightSkip || allLower.contains("are you sure you want to skip the story") {
            return .storyDialogue
        }

        let hasCenterClear = tokens.contains {
            $0.rect.midX >= 0.35 && $0.rect.midX <= 0.65 && $0.rect.midY >= 0.55 && $0.rect.midY <= 0.72
                && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "clear"
        }
        if hasCenterClear && allLower.contains("stage mission") {
            return .stageClear
        }

        let hasAcquiredItems = tokens.contains {
            $0.rect.midX >= 0.75 && $0.rect.midY >= 0.08 && $0.rect.midY <= 0.22
                && $0.text.lowercased().contains("acquired items")
        }
        if hasAcquiredItems || (bottomText.contains("battle results") && bottomText.contains("confirm")) {
            return .battleResults
        }

        if bottomText.contains("start quest") || leftColumnText.contains("team cp") || bottomText.contains("team cp") {
            return .teamPrep
        }

        if allLower.contains("select supporter") || bottomText.contains("select team") {
            return .selectSupporter
        }

        if headerText.contains("episode ") || (headerText.contains("episode") && bottomText.contains("ready")) {
            return .episodeSelect
        }

        let hasWaveIndicator = tokens.contains { token in
            token.rect.midX < 0.20 && token.rect.midY >= 0.06 && token.rect.midY <= 0.29
                && token.text.range(of: #"\b[1-9]/[1-9]\b"#, options: .regularExpression) != nil
        }
        if hasWaveIndicator {
            return .battle
        }

        return .unknown
    }

    // MARK: - Currencies & Ratios

    private static func parseCurrencies(in tokens: [OCRToken]) -> (gold: Int?, skystones: Int?) {
        var entries: [(x: Double, value: Int)] = []
        let pattern = #"\d{1,3}(?:,\d{3})+|\d+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (nil, nil)
        }

        let topTokens = tokens
            .filter { $0.rect.midY >= 0.07 && $0.rect.midY <= 0.17 && $0.rect.midX >= 0.64 && $0.rect.midX <= 0.85 }
            .sorted { $0.rect.midX < $1.rect.midX }

        for token in topTokens {
            let nsText = token.text as NSString
            let matches = regex.matches(in: token.text, range: NSRange(location: 0, length: nsText.length))
            for (idx, match) in matches.enumerated() {
                let raw = nsText.substring(with: match.range).replacingOccurrences(of: ",", with: "")
                if let val = Int(raw) {
                    // Offset sub-matches slightly so merged `"64,915,254 5,295"` keeps left-to-right order.
                    entries.append((token.rect.midX + Double(idx) * 0.01, val))
                }
            }
        }

        let sorted = entries.sorted { $0.x < $1.x }
        if sorted.count >= 2 {
            return (sorted[0].value, sorted[1].value)
        } else if let only = sorted.first {
            return only.x < 0.73 ? (only.value, nil) : (nil, only.value)
        }
        return (nil, nil)
    }

    private static func findRatio(
        in tokens: [OCRToken],
        minX: Double,
        maxX: Double,
        minY: Double,
        maxY: Double
    ) -> String? {
        let pattern = #"\d+/\d+"#
        for token in tokens {
            let r = token.rect
            guard r.midX >= minX, r.midX <= maxX, r.midY >= minY, r.midY <= maxY else { continue }
            let compact = token.text.replacingOccurrences(of: " ", with: "")
            if let range = compact.range(of: pattern, options: .regularExpression) {
                return String(compact[range])
            }
        }
        return nil
    }

    // MARK: - Equipment Card

    public static func parseEquipmentCard(tokens rawTokens: [OCRToken], screen: GameScreenKind) -> EquipmentCard? {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }

        let bounds: (minX: Double, maxX: Double, minY: Double, maxY: Double)
        switch screen {
        case .inventory:
            bounds = (0.72, 0.99, 0.24, 0.98)
        case .enhanceEquipment:
            bounds = (0.08, 0.36, 0.18, 0.72)
        case .manageEquipment:
            bounds = (0.02, 0.245, 0.23, 0.96)
        default:
            return nil
        }

        let cardTokens = tokens.filter {
            $0.rect.midX >= bounds.minX && $0.rect.midX <= bounds.maxX
                && $0.rect.midY >= bounds.minY && $0.rect.midY <= bounds.maxY
        }

        // On Manage Equipment, the left column only contains an EquipmentCard when a gear piece is selected.
        if screen == .manageEquipment {
            let hasGearSignal = cardTokens.contains {
                let low = $0.text.lowercased()
                return low.contains("equipment score")
                    || rarities.contains(where: { low.contains($0.lowercased()) })
                    || slots.contains(where: { low.contains($0.lowercased()) })
            }
            if !hasGearSignal { return nil }
        }

        let rows = groupIntoRows(cardTokens, yTolerance: 0.016)
        if rows.isEmpty { return nil }

        var rarity: String?
        var slot: String?
        var setName: String?
        var setProgress: String?
        var equipmentScore: Int?
        var equipmentScoreDelta: String?
        var isEquipped: Bool?

        var statRows: [(y: Double, stat: EquipmentStat)] = []
        var headerRows: [(y: Double, text: String)] = []
        var firstStatY: Double?
        var footerCutoffY: Double?

        for row in rows {
            let rowText = row.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let rowY = row.map(\.rect.midY).reduce(0, +) / Double(row.count)
            let lower = rowText.lowercased()

            if lower.contains("this item is not equipped") {
                isEquipped = false
                continue
            }
            if lower == "unequip" || lower.contains("unequip ") {
                isEquipped = true
                continue
            }

            if lower.contains("equipment score") {
                if footerCutoffY == nil { footerCutoffY = rowY }
                equipmentScoreDelta = extractParenthesizedDelta(in: rowText)
                let withoutDelta = rowText.replacingOccurrences(
                    of: #"\([+-]\d+(?:\.\d+)?%?\)"#,
                    with: "",
                    options: .regularExpression
                )
                equipmentScore = extractLastInteger(in: withoutDelta)
                continue
            }

            if let setMatch = extractSetInfo(from: rowText) {
                if footerCutoffY == nil { footerCutoffY = rowY }
                setName = setMatch.name
                setProgress = setMatch.progress
                continue
            }

            // Ignore set effect description lines below Equipment Score / Set label (e.g. "Speed increases by 25%.").
            if let cutoff = footerCutoffY, rowY > cutoff {
                continue
            }

            if let stat = parseEquipmentStatRow(rowText) {
                if firstStatY == nil { firstStatY = rowY }
                statRows.append((rowY, stat))
                continue
            }

            headerRows.append((rowY, rowText))
        }

        // Extract rarity, slot, and item name from rows above the first stat.
        let cutoffY = firstStatY ?? 1.0
        var nameParts: [String] = []
        for header in headerRows where header.y < cutoffY {
            var remaining = header.text
            for r in rarities where rarity == nil {
                if let range = remaining.range(of: #"\b\#(r)\b"#, options: [.regularExpression, .caseInsensitive]) {
                    rarity = r
                    remaining.removeSubrange(range)
                }
            }
            for s in slots where slot == nil {
                if let range = remaining.range(of: #"\b\#(s)\b"#, options: [.regularExpression, .caseInsensitive]) {
                    slot = s
                    remaining.removeSubrange(range)
                }
            }

            let rawTrimmed = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
            let looksLikeFlavor = rawTrimmed.count > 34
                || rawTrimmed.lowercased().hasPrefix("a ")
                || rawTrimmed.hasSuffix(".")
                || rawTrimmed.contains(". ")
            let cleaned = rawTrimmed.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
            let isOnlyNumber = Int(cleaned) != nil
            if !cleaned.isEmpty && !isOnlyNumber && !looksLikeFlavor {
                // Skip level/enhance badge noise like "415" or "+15"
                if !cleaned.hasPrefix("+") {
                    nameParts.append(cleaned)
                }
            }
        }

        // Split mainStat vs substats.
        var mainStat: EquipmentStat?
        var substats: [EquipmentStat] = []
        if !statRows.isEmpty {
            if statRows.count >= 2 {
                let gap = statRows[1].y - statRows[0].y
                if gap >= 0.035 || statRows.count == 5 {
                    mainStat = statRows[0].stat
                    substats = Array(statRows.dropFirst().map(\.stat))
                } else {
                    substats = statRows.map(\.stat)
                }
            } else {
                mainStat = statRows[0].stat
            }
        }

        let gs = computeEstimatedGearScore(substats: substats)

        return EquipmentCard(
            sourceScreen: screen,
            rarity: rarity,
            slot: slot,
            name: nameParts.isEmpty ? nil : nameParts.joined(separator: " "),
            mainStat: mainStat,
            substats: substats,
            equipmentScore: equipmentScore,
            equipmentScoreDelta: equipmentScoreDelta,
            estimatedGearScore: gs,
            setName: setName,
            setProgress: setProgress,
            isEquipped: isEquipped
        )
    }

    /// Computes a Fribbels-style Gear Score from substats (rounded to 1 decimal place).
    public static func computeEstimatedGearScore(substats: [EquipmentStat]) -> Double {
        var score = 0.0
        for sub in substats {
            let v = sub.numericValue
            switch sub.name {
            case "Speed":
                score += v * 2.0
            case "Critical Hit Chance":
                score += v * 1.6
            case "Critical Hit Damage":
                score += v * 1.14
            case "Attack":
                score += sub.isPercent ? v : v / 9.5
            case "Defense":
                score += sub.isPercent ? v : v / 6.0
            case "Health":
                score += sub.isPercent ? v : v / 50.0
            case "Effectiveness", "Effect Resistance":
                score += v
            default:
                break
            }
        }
        return (score * 10.0).rounded() / 10.0
    }

    // MARK: - Enhance Screen

    public static func parseEnhanceScreen(tokens rawTokens: [OCRToken]) -> EnhanceScreenState {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }
        let card = parseEquipmentCard(tokens: tokens, screen: .enhanceEquipment)
            ?? EquipmentCard(sourceScreen: .enhanceEquipment)

        var expCurrent: Int?
        var expNeeded: Int?
        let expPattern = #"exp\s*([\d,]+)\s*/\s*([\d,]+)"#
        for token in tokens {
            let r = token.rect
            guard r.midX >= 0.35, r.midX <= 0.62, r.midY >= 0.54, r.midY <= 0.65 else { continue }
            if let regex = try? NSRegularExpression(pattern: expPattern, options: .caseInsensitive) {
                let ns = token.text as NSString
                if let match = regex.firstMatch(in: token.text, range: NSRange(location: 0, length: ns.length)),
                   match.numberOfRanges == 3
                {
                    expCurrent = Int(ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ""))
                    expNeeded = Int(ns.substring(with: match.range(at: 2)).replacingOccurrences(of: ",", with: ""))
                    break
                }
            }
        }

        let ingredients = parseEnhanceIngredients(tokens: tokens)
        let autoSelect = findButtonRect(in: tokens, matching: "auto select", minY: 0.88)
        let enhanceBtn = findButtonRect(in: tokens, matching: "enhance", minY: 0.88, minX: 0.45)
        let emptyBtn = findButtonRect(in: tokens, matching: "empty", minY: 0.88)

        return EnhanceScreenState(
            equipment: card,
            expCurrent: expCurrent,
            expNeeded: expNeeded,
            ingredients: ingredients,
            autoSelectButton: autoSelect,
            enhanceButton: enhanceBtn,
            emptyButton: emptyBtn
        )
    }

    private static func parseEnhanceIngredients(tokens: [OCRToken]) -> EnhanceIngredients {
        let labelTokens = tokens.filter {
            $0.rect.midX >= 0.70 && $0.rect.midX <= 0.84 && $0.rect.midY >= 0.24 && $0.rect.midY <= 0.68
        }
        let ownedTokens = tokens.filter {
            $0.rect.midX >= 0.82 && $0.rect.midX <= 0.92 && $0.rect.midY >= 0.25 && $0.rect.midY <= 0.72
        }

        func ownedNear(keyword: String) -> Int? {
            guard let label = labelTokens.first(where: { $0.text.lowercased().contains(keyword) }) else {
                return nil
            }
            // Owned count number sits on the right (~0.852) slightly below the label (~+0.02..+0.05).
            let numericTokens = ownedTokens.compactMap { token -> (dy: Double, value: Int)? in
                let trimmed = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let val = Int(trimmed.replacingOccurrences(of: ",", with: "")) else { return nil }
                let dy = token.rect.midY - label.rect.midY
                guard dy >= -0.02 && dy <= 0.08 else { return nil }
                return (dy, val)
            }
            return numericTokens.min(by: { abs($0.dy - 0.03) < abs($1.dy - 0.03) })?.value
        }

        return EnhanceIngredients(
            powderOwned: ownedNear(keyword: "powde"),
            lesserCharmOwned: ownedNear(keyword: "lesser"),
            greaterCharmOwned: ownedNear(keyword: "greater"),
            epicCharmOwned: ownedNear(keyword: "epic")
        )
    }

    // MARK: - Hero Stats

    public static func parseHeroStats(tokens rawTokens: [OCRToken], screen: GameScreenKind) -> HeroStats? {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }

        // If Manage Equipment currently has a gear card covering the left stats, skip hero stats.
        if screen == .manageEquipment && parseEquipmentCard(tokens: tokens, screen: .manageEquipment) != nil {
            return nil
        }

        var name: String?
        var element: String?
        var heroClass: String?
        var zodiac: String?
        var levelText: String?
        var cp: Int?

        if screen == .heroDetails {
            if let header = tokens.first(where: { $0.rect.midX >= 0.04 && $0.rect.midX <= 0.25 && $0.rect.midY >= 0.07 && $0.rect.midY <= 0.16 }) {
                let cleaned = header.text
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "<-•")))
                if !cleaned.isEmpty { name = cleaned }
            }

            if let meta = tokens.first(where: { $0.rect.midX < 0.35 && $0.rect.midY >= 0.17 && $0.rect.midY <= 0.22 }) {
                for el in ["Fire", "Ice", "Earth", "Light", "Dark"] where meta.text.localizedCaseInsensitiveContains(el) {
                    element = el
                }
                for cls in ["Soul Weaver", "Knight", "Warrior", "Thief", "Ranger", "Mage"] where meta.text.localizedCaseInsensitiveContains(cls) {
                    heroClass = cls
                }
                let words = meta.text.split(separator: " ").map(String.init)
                if let last = words.last, last.count >= 3, last.allSatisfy(\.isLetter) {
                    zodiac = last
                }
            }

            levelText = tokens.first(where: {
                $0.rect.midX < 0.25 && $0.rect.midY >= 0.31 && $0.rect.midY <= 0.37 && $0.text.lowercased().contains("lv")
            })?.text

            if let cpToken = tokens.first(where: { $0.rect.midX >= 0.05 && $0.rect.midX <= 0.22 && $0.rect.midY >= 0.54 && $0.rect.midY <= 0.60 }) {
                cp = extractLastInteger(in: cpToken.text)
            }
        } else if screen == .manageEquipment {
            if let heroTok = tokens.first(where: { $0.rect.midX >= 0.05 && $0.rect.midX <= 0.26 && $0.rect.midY >= 0.18 && $0.rect.midY <= 0.24 }) {
                let parts = heroTok.text.split(separator: " ").map(String.init)
                let cleanParts = parts.filter { part in
                    !part.contains("*") && part.first?.isUppercase == true && part.allSatisfy(\.isLetter) && part.count >= 3
                }
                if !cleanParts.isEmpty {
                    name = cleanParts.joined(separator: " ")
                }
            }

            if let cpTok = tokens.first(where: { $0.rect.midX >= 0.12 && $0.rect.midX <= 0.23 && $0.rect.midY >= 0.50 && $0.rect.midY <= 0.55 }) {
                cp = extractLastInteger(in: cpTok.text)
            }
        }

        let statRegionTokens: [OCRToken]
        if screen == .heroDetails {
            statRegionTokens = tokens.filter { $0.rect.midX >= 0.04 && $0.rect.midX <= 0.28 && $0.rect.midY >= 0.58 && $0.rect.midY <= 0.87 }
        } else {
            statRegionTokens = tokens.filter { $0.rect.midX >= 0.03 && $0.rect.midX <= 0.24 && $0.rect.midY >= 0.54 && $0.rect.midY <= 0.84 }
        }

        let statRows = groupIntoRows(statRegionTokens, yTolerance: 0.015)
        var statMap: [String: HeroStatValue] = [:]

        for row in statRows {
            let rowText = row.map(\.text).joined(separator: " ")
            guard let matchedStat = canonicalStatsLongestFirst.first(where: {
                rowText.localizedCaseInsensitiveContains($0)
            }) else {
                continue
            }
            if let parsed = parseHeroStatNumbers(rowText: rowText, statName: matchedStat) {
                statMap[matchedStat] = parsed
            }
        }

        let activeSets: [String]
        if screen == .heroDetails {
            activeSets = tokens
                .filter { $0.rect.midX < 0.25 && $0.rect.midY >= 0.86 && $0.rect.midY <= 0.98 }
                .compactMap { token -> String? in
                    let low = token.text.lowercased()
                    guard low.contains("set"), !low.contains("no set") else { return nil }
                    return extractSetInfo(from: token.text)?.name
                }
        } else {
            activeSets = []
        }

        if statMap.isEmpty && cp == nil && name == nil {
            return nil
        }

        return HeroStats(
            name: name,
            element: element,
            heroClass: heroClass,
            zodiac: zodiac,
            levelText: levelText,
            cp: cp,
            attack: statMap["Attack"],
            defense: statMap["Defense"],
            health: statMap["Health"],
            speed: statMap["Speed"],
            critChance: statMap["Critical Hit Chance"],
            critDamage: statMap["Critical Hit Damage"],
            effectiveness: statMap["Effectiveness"],
            effectResistance: statMap["Effect Resistance"],
            dualAttackChance: statMap["Dual Attack Chance"],
            activeSets: activeSets
        )
    }

    // MARK: - Manage Equipment Swap Preview

    public static func parseSwapPreview(
        tokens rawTokens: [OCRToken],
        deltaSignDetector: ((NormalizedRect) -> Int?)? = nil
    ) -> SwapPreview? {
        let tokens = rawTokens.map {
            OCRToken(text: normalizeOCRText($0.text), rect: $0.rect, confidence: $0.confidence)
        }

        var heroName: String?
        if let heroTok = tokens.first(where: { $0.rect.midX >= 0.05 && $0.rect.midX <= 0.26 && $0.rect.midY >= 0.18 && $0.rect.midY <= 0.24 }) {
            let parts = heroTok.text.split(separator: " ").map(String.init)
            let cleanParts = parts.filter {
                !$0.contains("*") && $0.first?.isUppercase == true && $0.allSatisfy(\.isLetter) && $0.count >= 3
            }
            if !cleanParts.isEmpty {
                heroName = cleanParts.joined(separator: " ")
            }
        }

        let previewTokens = tokens.filter {
            $0.rect.midX >= 0.245 && $0.rect.midX <= 0.42 && $0.rect.midY >= 0.495 && $0.rect.midY <= 0.84
        }
        if previewTokens.isEmpty { return nil }

        let rows = groupIntoRows(previewTokens, yTolerance: 0.014)

        var newCP: Int?
        var cpDelta: Int?

        let statSlots: [(y: Double, name: String, isPercent: Bool)] = [
            (0.577, "Attack", false),
            (0.607, "Defense", false),
            (0.638, "Health", false),
            (0.667, "Speed", false),
            (0.695, "Critical Hit Chance", true),
            (0.727, "Critical Hit Damage", true),
            (0.756, "Effectiveness", true),
            (0.785, "Effect Resistance", true),
            (0.815, "Dual Attack Chance", true),
        ]

        var statValues: [String: SwapPreviewStat] = [:]

        for row in rows {
            let rowY = row.map(\.rect.midY).reduce(0, +) / Double(row.count)

            if rowY < 0.555 {
                let intRegex = try? NSRegularExpression(pattern: #"\d{1,3}(?:,\d{3})+|\d+"#)
                var nums: [(x: Double, rect: NormalizedRect, val: Int)] = []
                for tok in row.sorted(by: { $0.rect.midX < $1.rect.midX }) {
                    guard let intRegex else { continue }
                    let ns = tok.text as NSString
                    let matches = intRegex.matches(in: tok.text, range: NSRange(location: 0, length: ns.length))
                    for (idx, m) in matches.enumerated() {
                        let raw = ns.substring(with: m.range).replacingOccurrences(of: ",", with: "")
                        guard let val = Int(raw) else { continue }
                        let subRect = matches.count > 1 && idx > 0
                            ? NormalizedRect(x: tok.rect.midX, y: tok.rect.y, width: tok.rect.width * 0.5, height: tok.rect.height)
                            : tok.rect
                        nums.append((tok.rect.midX + Double(idx) * 0.01, subRect, val))
                    }
                }

                // Prefer the realistic CP magnitude (>= 1000) if a single tiny icon-noise digit appeared first.
                if let cpEntry = nums.first(where: { $0.val >= 1000 }) ?? nums.first {
                    newCP = cpEntry.val
                    if let deltaEntry = nums.drop(while: { $0.x <= cpEntry.x }).first {
                        let sign = deltaSignDetector?(deltaEntry.rect) ?? -1
                        cpDelta = deltaEntry.val * sign
                    }
                }
                continue
            }

            guard let matchedSlot = statSlots.min(by: { abs($0.y - rowY) < abs($1.y - rowY) }),
                  abs(matchedSlot.y - rowY) <= 0.017
            else {
                continue
            }

            let leftTokens = row.filter { $0.rect.midX < 0.32 }
            let rightTokens = row.filter { $0.rect.midX >= 0.32 }

            let newValToken = leftTokens.last ?? row.first
            guard let tok = newValToken,
                  let newVal = extractSwapStatNumber(in: tok.text, isPercent: matchedSlot.isPercent)
            else {
                continue
            }

            var signedDelta: Double?
            if let rTok = rightTokens.first,
               let absDelta = extractSwapStatNumber(in: rTok.text, isPercent: matchedSlot.isPercent)
            {
                let sign = deltaSignDetector?(rTok.rect) ?? 1
                signedDelta = absDelta * Double(sign)
            }

            statValues[matchedSlot.name] = SwapPreviewStat(
                newValue: newVal,
                delta: signedDelta,
                isPercent: matchedSlot.isPercent
            )
        }

        if newCP == nil && statValues.isEmpty {
            return nil
        }

        return SwapPreview(
            heroName: heroName,
            newCP: newCP,
            cpDelta: cpDelta,
            attack: statValues["Attack"],
            defense: statValues["Defense"],
            health: statValues["Health"],
            speed: statValues["Speed"],
            critChance: statValues["Critical Hit Chance"],
            critDamage: statValues["Critical Hit Damage"],
            effectiveness: statValues["Effectiveness"],
            effectResistance: statValues["Effect Resistance"],
            dualAttackChance: statValues["Dual Attack Chance"]
        )
    }

    // MARK: - Badge & Lock Enrichment

    private static func enrichCard(
        _ card: EquipmentCard,
        tokens: [OCRToken],
        image: CGImage?,
        expNeeded: Int?
    ) -> EquipmentCard {
        var out = card

        // 1. Check full-frame OCR tokens near the icon for `+N` enhance badge.
        let iconTokens: [OCRToken]
        let iconCropRect: NormalizedRect?
        let padlockCropRect: NormalizedRect?

        switch card.sourceScreen {
        case .inventory:
            iconCropRect = NormalizedRect(x: 0.735, y: 0.275, width: 0.075, height: 0.125)
            padlockCropRect = NormalizedRect(x: 0.928, y: 0.288, width: 0.028, height: 0.038)
            iconTokens = tokens.filter { $0.rect.midX >= 0.72 && $0.rect.midX <= 0.84 && $0.rect.midY >= 0.25 && $0.rect.midY <= 0.40 }
        case .enhanceEquipment:
            iconCropRect = NormalizedRect(x: 0.112, y: 0.175, width: 0.090, height: 0.145)
            padlockCropRect = NormalizedRect(x: 0.208, y: 0.892, width: 0.036, height: 0.052)
            iconTokens = tokens.filter { $0.rect.midX >= 0.10 && $0.rect.midX <= 0.22 && $0.rect.midY >= 0.18 && $0.rect.midY <= 0.32 }
        case .manageEquipment:
            iconCropRect = NormalizedRect(x: 0.045, y: 0.250, width: 0.075, height: 0.135)
            padlockCropRect = nil
            iconTokens = tokens.filter { $0.rect.midX >= 0.04 && $0.rect.midX <= 0.14 && $0.rect.midY >= 0.24 && $0.rect.midY <= 0.38 }
        default:
            iconCropRect = nil
            padlockCropRect = nil
            iconTokens = []
        }

        for tok in iconTokens {
            if let range = tok.text.range(of: #"\+(\d{1,2})"#, options: .regularExpression),
               let val = Int(tok.text[range].dropFirst()), (1...15).contains(val)
            {
                out.enhanceLevel = val
            }
        }

        if let image, let iconRect = iconCropRect {
            let badges = VisionOCR.recognizeIconBadges(in: image, rect: iconRect)
            if out.itemLevel == nil { out.itemLevel = badges.itemLevel }
            if out.enhanceLevel == nil { out.enhanceLevel = badges.enhanceLevel }
        }

        if let image, let lockRect = padlockCropRect {
            out.isLocked = VisionOCR.detectPadlockLocked(in: image, rect: lockRect)
        }

        // On Enhance Equipment, +0 items have expNeeded == 525 and no `+N` badge,
        // while enhanced items have rollCount totals (or the center-circle +N badge).
        if card.sourceScreen == .enhanceEquipment && out.enhanceLevel == nil {
            let centerBadgeTokens = tokens.filter {
                $0.rect.midX >= 0.49 && $0.rect.midX <= 0.58 && $0.rect.midY >= 0.22 && $0.rect.midY <= 0.32
            }
            for tok in centerBadgeTokens {
                if let range = tok.text.range(of: #"\+(\d{1,2})"#, options: .regularExpression),
                   let val = Int(tok.text[range].dropFirst()), (1...15).contains(val)
                {
                    out.enhanceLevel = val
                    break
                }
            }
        }
        if card.sourceScreen == .enhanceEquipment && out.enhanceLevel == nil {
            let totalRolls = card.substats.compactMap(\.rollCount).reduce(0, +)
            if totalRolls > 0 {
                out.enhanceLevel = totalRolls * 3
            } else if expNeeded == 525 || image != nil {
                out.enhanceLevel = 0
            }
        }

        return out
    }

    private static func extractSwapStatNumber(in text: String, isPercent: Bool) -> Double? {
        if isPercent,
           let pctRegex = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*%"#)
        {
            let ns = text as NSString
            let matches = pctRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            if let last = matches.last {
                return Double(ns.substring(with: last.range(at: 1)))
            }
        }
        return extractLastNumber(in: text)
    }

    private static func extractLastNumber(in text: String) -> Double? {
        let pattern = #"\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return nil }
        return Double(ns.substring(with: last.range).replacingOccurrences(of: ",", with: ""))
    }

    // MARK: - Episode / Adventure Parsing

    private static func parseEpisodeState(
        tokens: [OCRToken],
        screen: GameScreenKind,
        energyString: String?
    ) -> EpisodeState {
        let allLower = tokens.map { $0.text.lowercased() }.joined(separator: " ")

        let episodeLabel = tokens.first {
            $0.rect.midX < 0.35 && $0.rect.midY >= 0.07 && $0.rect.midY <= 0.17
                && $0.text.lowercased().contains("episode")
        }?.text.trimmingCharacters(in: CharacterSet(charactersIn: "<>- ").union(.whitespacesAndNewlines))

        let chapterLabel = tokens.first {
            $0.rect.midX < 0.35 && $0.rect.midY >= 0.17 && $0.rect.midY <= 0.24
                && $0.text.lowercased().contains("chapter")
        }?.text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Selected stage on Episode Select is typically at y ~ 0.35..0.40 on the left list.
        let stageLabel = tokens.first {
            $0.rect.midX < 0.30 && $0.rect.midY >= 0.33 && $0.rect.midY <= 0.42
                && $0.text.range(of: #"^\d+\."#, options: .regularExpression) != nil
        }?.text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Parse currentEnergy from top-bar energyString ("191/322") or fallback single number ("$ 18" at x 0.52..0.65, y 0.08..0.16).
        var currentEnergy: Int?
        if let energyString, let slashIdx = energyString.firstIndex(of: "/") {
            currentEnergy = Int(energyString[..<slashIdx])
        } else if let topEnergyToken = tokens.first(where: {
            $0.rect.midX >= 0.52 && $0.rect.midX <= 0.65 && $0.rect.midY >= 0.08 && $0.rect.midY <= 0.16
        }), let val = extractLastNumber(in: topEnergyToken.text) {
            currentEnergy = Int(val)
        }

        // On Team Prep, bottom-right Start Quest shows "+8/191" or "8/191" (cost/current).
        var energyCost: Int?
        if screen == .teamPrep,
           let costRatio = findRatio(in: tokens, minX: 0.78, maxX: 0.90, minY: 0.88, maxY: 0.98),
           let slashIdx = costRatio.firstIndex(of: "/")
        {
            energyCost = Int(costRatio[..<slashIdx])
            if currentEnergy == nil {
                currentEnergy = Int(costRatio[costRatio.index(after: slashIdx)...])
            }
        }

        let wave: String? = tokens.compactMap { token -> String? in
            guard token.rect.midX < 0.20, token.rect.midY >= 0.06, token.rect.midY <= 0.29 else {
                return nil
            }
            guard let range = token.text.range(of: #"[1-9]/[1-9]"#, options: .regularExpression) else {
                return nil
            }
            return String(token.text[range])
        }.first

        let isStorySkipConfirmVisible = allLower.contains("are you sure you want to skip the story")
        let isStoryClearPopupVisible = allLower.contains("story clear") && allLower.contains("tap to close")
        let isInsufficientEnergyPopupVisible =
            allLower.contains("insufficient energy")
            || allLower.contains("not enough energy")
            || allLower.contains("purchase energy")
            || allLower.contains("recharge energy")
        let isAutoBattlePromptingInput = screen == .battle && tokens.contains {
            $0.rect.midX >= 0.60 && $0.rect.midX <= 0.75 && $0.rect.midY >= 0.85
                && $0.text.lowercased().contains("req.")
        }

        return EpisodeState(
            episodeLabel: episodeLabel,
            chapterLabel: chapterLabel,
            stageLabel: stageLabel,
            energyCost: energyCost,
            currentEnergy: currentEnergy,
            wave: wave,
            isStorySkipConfirmVisible: isStorySkipConfirmVisible,
            isStoryClearPopupVisible: isStoryClearPopupVisible,
            isInsufficientEnergyPopupVisible: isInsufficientEnergyPopupVisible,
            isAutoBattlePromptingInput: isAutoBattlePromptingInput
        )
    }

    // MARK: - Buttons

    private static func collectButtons(in tokens: [OCRToken]) -> [UIButtonTarget] {
        var seen: [UIButtonTarget] = []
        for token in tokens {
            let trimmed = token.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedForButton = trimmed
                .replacingOccurrences(of: " >", with: "")
                .replacingOccurrences(of: " →", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            for label in buttonLabels {
                if trimmed.caseInsensitiveCompare(label) == .orderedSame
                    || (label == "Skip" && normalizedForButton.caseInsensitiveCompare("Skip") == .orderedSame)
                {
                    if !seen.contains(where: { $0.label == label && abs($0.rect.midX - token.rect.midX) < 0.03 && abs($0.rect.midY - token.rect.midY) < 0.03 }) {
                        seen.append(UIButtonTarget(label: label, rect: token.rect))
                    }
                    break
                }
            }
        }
        return seen.sorted { $0.rect.midY == $1.rect.midY ? $0.rect.midX < $1.rect.midX : $0.rect.midY < $1.rect.midY }
    }

    private static func findButtonRect(
        in tokens: [OCRToken],
        matching label: String,
        minY: Double,
        minX: Double = 0.0
    ) -> NormalizedRect? {
        tokens.first {
            $0.rect.midY >= minY
                && $0.rect.midX >= minX
                && $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == label
        }?.rect
    }

    // MARK: - Row & Number Parsing Helpers

    private static func groupIntoRows(_ tokens: [OCRToken], yTolerance: Double) -> [[OCRToken]] {
        let sorted = tokens.sorted { $0.rect.midY < $1.rect.midY }
        var groups: [[OCRToken]] = []
        for token in sorted {
            if var last = groups.last,
               let anchorY = last.first?.rect.midY,
               abs(token.rect.midY - anchorY) <= yTolerance
            {
                last.append(token)
                groups[groups.count - 1] = last.sorted { $0.rect.midX < $1.rect.midX }
            } else {
                groups.append([token])
            }
        }
        return groups
    }

    private static func parseEquipmentStatRow(_ rowText: String) -> EquipmentStat? {
        guard let statName = canonicalStatsLongestFirst.first(where: {
            rowText.localizedCaseInsensitiveContains($0)
        }) else {
            return nil
        }

        // Remove the stat name so any number inside the name won't confuse extraction.
        var remainder = rowText
        if let range = remainder.range(of: statName, options: .caseInsensitive) {
            remainder.removeSubrange(range)
        }

        // Extract optional roll count `(1)` before the value.
        var rollCount: Int?
        if let regex = try? NSRegularExpression(pattern: #"\((\d)\)"#) {
            let ns = remainder as NSString
            if let match = regex.firstMatch(in: remainder, range: NSRange(location: 0, length: ns.length)) {
                rollCount = Int(ns.substring(with: match.range(at: 1)))
                remainder = ns.replacingCharacters(in: match.range, with: "")
            }
        }

        // Extract optional roll delta `(+5%)` or `(+4)`
        var delta: String?
        if let regex = try? NSRegularExpression(pattern: #"\(([+-]\d+(?:\.\d+)?%?)\)"#) {
            let ns = remainder as NSString
            if let match = regex.firstMatch(in: remainder, range: NSRange(location: 0, length: ns.length)) {
                delta = ns.substring(with: match.range(at: 1))
                remainder = ns.replacingCharacters(in: match.range, with: "")
            }
        }

        // Extract main numeric value (`2,835`, `17%`, `14`, `12%`)
        let valuePattern = #"\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?%?"#
        // Wait: match `17%` together! Put `(?:\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)%?`
        let fullValuePattern = #"(?:\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)%?"#
        _ = valuePattern
        guard let range = remainder.range(of: fullValuePattern, options: .regularExpression) else {
            return nil
        }

        let rawVal = String(remainder[range])
        let isPercent = rawVal.hasSuffix("%") || percentOnlyStats.contains(statName)
        let numeric = Double(rawVal.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "%", with: "")) ?? 0

        return EquipmentStat(
            name: statName,
            value: rawVal,
            numericValue: numeric,
            isPercent: isPercent,
            rollCount: rollCount,
            delta: delta
        )
    }

    private static func parseHeroStatNumbers(rowText: String, statName: String) -> HeroStatValue? {
        var remainder = rowText
        if let range = remainder.range(of: statName, options: .caseInsensitive) {
            remainder.removeSubrange(range)
        }

        let pattern = #"(?:\d{1,3}(?:,\d{3})+|\d+(?:\.\d+)?)%?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = remainder as NSString
        let matches = regex.matches(in: remainder, range: NSRange(location: 0, length: ns.length))
        let parsed: [(value: Double, hasPercent: Bool)] = matches.compactMap { match in
            let s = ns.substring(with: match.range)
            let hasPct = s.hasSuffix("%")
            guard let v = Double(s.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "%", with: "")) else {
                return nil
            }
            return (v, hasPct)
        }

        guard let first = parsed.first else { return nil }
        let bonus = parsed.count >= 2 ? parsed[1].value : nil
        let isPct = first.hasPercent || percentOnlyStats.contains(statName)
        return HeroStatValue(total: first.value, bonus: bonus, isPercent: isPct)
    }

    private static func extractSetInfo(from text: String) -> (name: String, progress: String?)? {
        let pattern = #"([A-Za-z]+(?:\s+[A-Za-z]+)?\s+Set)(?:\s*\((\d+/\d+)\))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let name = ns.substring(with: match.range(at: 1))
        let progress = match.range(at: 2).location != NSNotFound ? ns.substring(with: match.range(at: 2)) : nil
        return (name, progress)
    }

    private static func extractLastInteger(in text: String) -> Int? {
        let pattern = #"\d{1,3}(?:,\d{3})+|\d+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return nil }
        return Int(ns.substring(with: last.range).replacingOccurrences(of: ",", with: ""))
    }

    private static func extractParenthesizedDelta(in text: String) -> String? {
        let pattern = #"\(([+-]\d+(?:\.\d+)?%?)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }
}
