import Foundation

/// Recognized Epic Seven UI screen.
public enum GameScreenKind: String, Codable, Equatable, Sendable {
    case secretShop
    case inventory
    case enhanceEquipment
    case manageEquipment
    case heroDetails
    case episodeSelect
    case selectSupporter
    case teamPrep
    case storyDialogue
    case battle
    case stageClear
    case battleResults
    case unknown
}

/// A main stat or substat entry parsed from an equipment detail card.
public struct EquipmentStat: Equatable, Codable, Sendable {
    public var name: String
    public var value: String
    public var numericValue: Double
    public var isPercent: Bool
    public var rollCount: Int?
    public var delta: String?

    public init(
        name: String,
        value: String,
        numericValue: Double,
        isPercent: Bool,
        rollCount: Int? = nil,
        delta: String? = nil
    ) {
        self.name = name
        self.value = value
        self.numericValue = numericValue
        self.isPercent = isPercent
        self.rollCount = rollCount
        self.delta = delta
    }
}

/// Parsed equipment detail card from Inventory, Enhance Equipment, or Manage Equipment.
public struct EquipmentCard: Equatable, Codable, Sendable {
    public var sourceScreen: GameScreenKind
    public var rarity: String?
    public var slot: String?
    public var name: String?
    public var itemLevel: Int?
    public var enhanceLevel: Int?
    public var isLocked: Bool?
    public var mainStat: EquipmentStat?
    public var substats: [EquipmentStat]
    public var equipmentScore: Int?
    public var equipmentScoreDelta: String?
    public var estimatedGearScore: Double
    public var setName: String?
    public var setProgress: String?
    public var isEquipped: Bool?

    public init(
        sourceScreen: GameScreenKind,
        rarity: String? = nil,
        slot: String? = nil,
        name: String? = nil,
        itemLevel: Int? = nil,
        enhanceLevel: Int? = nil,
        isLocked: Bool? = nil,
        mainStat: EquipmentStat? = nil,
        substats: [EquipmentStat] = [],
        equipmentScore: Int? = nil,
        equipmentScoreDelta: String? = nil,
        estimatedGearScore: Double = 0,
        setName: String? = nil,
        setProgress: String? = nil,
        isEquipped: Bool? = nil
    ) {
        self.sourceScreen = sourceScreen
        self.rarity = rarity
        self.slot = slot
        self.name = name
        self.itemLevel = itemLevel
        self.enhanceLevel = enhanceLevel
        self.isLocked = isLocked
        self.mainStat = mainStat
        self.substats = substats
        self.equipmentScore = equipmentScore
        self.equipmentScoreDelta = equipmentScoreDelta
        self.estimatedGearScore = estimatedGearScore
        self.setName = setName
        self.setProgress = setProgress
        self.isEquipped = isEquipped
    }
}

/// Owned enhancement materials visible on the right panel of Enhance Equipment.
public struct EnhanceIngredients: Equatable, Codable, Sendable {
    public var powderOwned: Int?
    public var lesserCharmOwned: Int?
    public var greaterCharmOwned: Int?
    public var epicCharmOwned: Int?

    public init(
        powderOwned: Int? = nil,
        lesserCharmOwned: Int? = nil,
        greaterCharmOwned: Int? = nil,
        epicCharmOwned: Int? = nil
    ) {
        self.powderOwned = powderOwned
        self.lesserCharmOwned = lesserCharmOwned
        self.greaterCharmOwned = greaterCharmOwned
        self.epicCharmOwned = epicCharmOwned
    }
}

/// Full state of the Enhance Equipment screen.
public struct EnhanceScreenState: Equatable, Codable, Sendable {
    public var equipment: EquipmentCard
    public var expCurrent: Int?
    public var expNeeded: Int?
    public var ingredients: EnhanceIngredients
    public var autoSelectButton: NormalizedRect?
    public var enhanceButton: NormalizedRect?
    public var emptyButton: NormalizedRect?

    public init(
        equipment: EquipmentCard,
        expCurrent: Int? = nil,
        expNeeded: Int? = nil,
        ingredients: EnhanceIngredients = EnhanceIngredients(),
        autoSelectButton: NormalizedRect? = nil,
        enhanceButton: NormalizedRect? = nil,
        emptyButton: NormalizedRect? = nil
    ) {
        self.equipment = equipment
        self.expCurrent = expCurrent
        self.expNeeded = expNeeded
        self.ingredients = ingredients
        self.autoSelectButton = autoSelectButton
        self.enhanceButton = enhanceButton
        self.emptyButton = emptyButton
    }
}

/// Hero total stat and optional gear/imprint green/orange bonus.
public struct HeroStatValue: Equatable, Codable, Sendable {
    public var total: Double
    public var bonus: Double?
    public var isPercent: Bool

    public init(total: Double, bonus: Double? = nil, isPercent: Bool) {
        self.total = total
        self.bonus = bonus
        self.isPercent = isPercent
    }
}

/// Structured Hero details and stats from Hero Details or Manage Equipment.
public struct HeroStats: Equatable, Codable, Sendable {
    public var name: String?
    public var element: String?
    public var heroClass: String?
    public var zodiac: String?
    public var levelText: String?
    public var cp: Int?
    public var attack: HeroStatValue?
    public var defense: HeroStatValue?
    public var health: HeroStatValue?
    public var speed: HeroStatValue?
    public var critChance: HeroStatValue?
    public var critDamage: HeroStatValue?
    public var effectiveness: HeroStatValue?
    public var effectResistance: HeroStatValue?
    public var dualAttackChance: HeroStatValue?
    public var activeSets: [String]

    public init(
        name: String? = nil,
        element: String? = nil,
        heroClass: String? = nil,
        zodiac: String? = nil,
        levelText: String? = nil,
        cp: Int? = nil,
        attack: HeroStatValue? = nil,
        defense: HeroStatValue? = nil,
        health: HeroStatValue? = nil,
        speed: HeroStatValue? = nil,
        critChance: HeroStatValue? = nil,
        critDamage: HeroStatValue? = nil,
        effectiveness: HeroStatValue? = nil,
        effectResistance: HeroStatValue? = nil,
        dualAttackChance: HeroStatValue? = nil,
        activeSets: [String] = []
    ) {
        self.name = name
        self.element = element
        self.heroClass = heroClass
        self.zodiac = zodiac
        self.levelText = levelText
        self.cp = cp
        self.attack = attack
        self.defense = defense
        self.health = health
        self.speed = speed
        self.critChance = critChance
        self.critDamage = critDamage
        self.effectiveness = effectiveness
        self.effectResistance = effectResistance
        self.dualAttackChance = dualAttackChance
        self.activeSets = activeSets
    }
}

/// A stat value and signed change delta shown in Manage Equipment's swap preview column.
public struct SwapPreviewStat: Equatable, Codable, Sendable {
    public var newValue: Double
    public var delta: Double?
    public var isPercent: Bool

    public init(newValue: Double, delta: Double? = nil, isPercent: Bool) {
        self.newValue = newValue
        self.delta = delta
        self.isPercent = isPercent
    }
}

/// Swap comparison preview shown on Manage Equipment when previewing an unequipped item.
public struct SwapPreview: Equatable, Codable, Sendable {
    public var heroName: String?
    public var newCP: Int?
    public var cpDelta: Int?
    public var attack: SwapPreviewStat?
    public var defense: SwapPreviewStat?
    public var health: SwapPreviewStat?
    public var speed: SwapPreviewStat?
    public var critChance: SwapPreviewStat?
    public var critDamage: SwapPreviewStat?
    public var effectiveness: SwapPreviewStat?
    public var effectResistance: SwapPreviewStat?
    public var dualAttackChance: SwapPreviewStat?

    public init(
        heroName: String? = nil,
        newCP: Int? = nil,
        cpDelta: Int? = nil,
        attack: SwapPreviewStat? = nil,
        defense: SwapPreviewStat? = nil,
        health: SwapPreviewStat? = nil,
        speed: SwapPreviewStat? = nil,
        critChance: SwapPreviewStat? = nil,
        critDamage: SwapPreviewStat? = nil,
        effectiveness: SwapPreviewStat? = nil,
        effectResistance: SwapPreviewStat? = nil,
        dualAttackChance: SwapPreviewStat? = nil
    ) {
        self.heroName = heroName
        self.newCP = newCP
        self.cpDelta = cpDelta
        self.attack = attack
        self.defense = defense
        self.health = health
        self.speed = speed
        self.critChance = critChance
        self.critDamage = critDamage
        self.effectiveness = effectiveness
        self.effectResistance = effectResistance
        self.dualAttackChance = dualAttackChance
    }
}

/// Actionable triage tag assigned by `GearEvaluator`.
public enum GearTag: String, Codable, Equatable, Sendable {
    case keep
    case speedCheck
    case rollCandidate
    case extractOrSell
    case unknown
}

/// Evaluation result for one piece of gear.
public struct GearEvaluation: Equatable, Codable, Sendable {
    public var tag: GearTag
    public var reasons: [String]

    public init(tag: GearTag, reasons: [String]) {
        self.tag = tag
        self.reasons = reasons
    }
}

/// Thresholds controlling `GearEvaluator` recommendations.
public struct GearAuditRules: Equatable, Codable, Sendable {
    public var speedCheckMinSpeed: Double = 3
    public var rollCandidateMinScore: Int = 30
    public var keepEnhancedMinScore: Int = 78

    public init(
        speedCheckMinSpeed: Double = 3,
        rollCandidateMinScore: Int = 30,
        keepEnhancedMinScore: Int = 78
    ) {
        self.speedCheckMinSpeed = speedCheckMinSpeed
        self.rollCandidateMinScore = rollCandidateMinScore
        self.keepEnhancedMinScore = keepEnhancedMinScore
    }
}

/// One tile scanned during a batch Inventory / Manage Equipment sweep.
public struct ScannedGearItem: Equatable, Codable, Sendable {
    public var page: Int
    public var row: Int
    public var col: Int
    public var equipment: EquipmentCard
    public var evaluation: GearEvaluation

    public init(
        page: Int,
        row: Int,
        col: Int,
        equipment: EquipmentCard,
        evaluation: GearEvaluation
    ) {
        self.page = page
        self.row = row
        self.col = col
        self.equipment = equipment
        self.evaluation = evaluation
    }
}

/// Summary report returned by `InventoryScanner.scan`.
public struct InventoryScanReport: Equatable, Codable, Sendable {
    public var screen: GameScreenKind
    public var totalScanned: Int
    public var keepCount: Int
    public var speedCheckCount: Int
    public var rollCandidateCount: Int
    public var extractOrSellCount: Int
    public var items: [ScannedGearItem]

    public init(
        screen: GameScreenKind,
        totalScanned: Int,
        keepCount: Int,
        speedCheckCount: Int,
        rollCandidateCount: Int,
        extractOrSellCount: Int,
        items: [ScannedGearItem]
    ) {
        self.screen = screen
        self.totalScanned = totalScanned
        self.keepCount = keepCount
        self.speedCheckCount = speedCheckCount
        self.rollCandidateCount = rollCandidateCount
        self.extractOrSellCount = extractOrSellCount
        self.items = items
    }
}

/// Detected clickable button label and its normalized bounding rectangle.
public struct UIButtonTarget: Equatable, Codable, Sendable {
    public var label: String
    public var rect: NormalizedRect

    public init(label: String, rect: NormalizedRect) {
        self.label = label
        self.rect = rect
    }
}

/// Unified structured inspection snapshot of any supported Epic Seven screen.
/// Parsed state for Episode / Adventure progression screens.
public struct EpisodeState: Equatable, Codable, Sendable {
    public var episodeLabel: String?
    public var chapterLabel: String?
    public var stageLabel: String?
    public var energyCost: Int?
    public var currentEnergy: Int?
    public var wave: String?
    public var isStorySkipConfirmVisible: Bool
    public var isStoryClearPopupVisible: Bool
    public var isInsufficientEnergyPopupVisible: Bool
    public var isAutoBattlePromptingInput: Bool

    public init(
        episodeLabel: String? = nil,
        chapterLabel: String? = nil,
        stageLabel: String? = nil,
        energyCost: Int? = nil,
        currentEnergy: Int? = nil,
        wave: String? = nil,
        isStorySkipConfirmVisible: Bool = false,
        isStoryClearPopupVisible: Bool = false,
        isInsufficientEnergyPopupVisible: Bool = false,
        isAutoBattlePromptingInput: Bool = false
    ) {
        self.episodeLabel = episodeLabel
        self.chapterLabel = chapterLabel
        self.stageLabel = stageLabel
        self.energyCost = energyCost
        self.currentEnergy = currentEnergy
        self.wave = wave
        self.isStorySkipConfirmVisible = isStorySkipConfirmVisible
        self.isStoryClearPopupVisible = isStoryClearPopupVisible
        self.isInsufficientEnergyPopupVisible = isInsufficientEnergyPopupVisible
        self.isAutoBattlePromptingInput = isAutoBattlePromptingInput
    }
}

/// Complete structured inspection of the currently visible Epic Seven window.
public struct ScreenInspection: Equatable, Codable, Sendable {
    public var screen: GameScreenKind
    public var gold: Int?
    public var skystones: Int?
    public var energy: String?
    public var inventoryUsage: String?
    public var heroRosterUsage: String?
    public var heroStats: HeroStats?
    public var equipmentCard: EquipmentCard?
    public var swapPreview: SwapPreview?
    public var enhanceState: EnhanceScreenState?
    public var episodeState: EpisodeState?
    public var buttons: [UIButtonTarget]

    public init(
        screen: GameScreenKind,
        gold: Int? = nil,
        skystones: Int? = nil,
        energy: String? = nil,
        inventoryUsage: String? = nil,
        heroRosterUsage: String? = nil,
        heroStats: HeroStats? = nil,
        equipmentCard: EquipmentCard? = nil,
        swapPreview: SwapPreview? = nil,
        enhanceState: EnhanceScreenState? = nil,
        episodeState: EpisodeState? = nil,
        buttons: [UIButtonTarget] = []
    ) {
        self.screen = screen
        self.gold = gold
        self.skystones = skystones
        self.energy = energy
        self.inventoryUsage = inventoryUsage
        self.heroRosterUsage = heroRosterUsage
        self.heroStats = heroStats
        self.equipmentCard = equipmentCard
        self.swapPreview = swapPreview
        self.enhanceState = enhanceState
        self.episodeState = episodeState
        self.buttons = buttons
    }
}
