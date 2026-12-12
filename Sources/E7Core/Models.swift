import Foundation

/// Top-left normalized point in `[0, 1] x [0, 1]`.
public struct NormalizedPoint: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

/// Top-left normalized rectangle in `[0, 1] x [0, 1]`.
public struct NormalizedRect: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width * 0.5 }
    public var midY: Double { y + height * 0.5 }
    public var center: NormalizedPoint { NormalizedPoint(x: midX, y: midY) }
}

/// Single recognized text observation from OCR in top-left normalized coordinates.
public struct OCRToken: Equatable, Hashable, Codable, Sendable {
    public var text: String
    public var rect: NormalizedRect
    public var confidence: Float

    public init(text: String, rect: NormalizedRect, confidence: Float = 1.0) {
        self.text = text
        self.rect = rect
        self.confidence = confidence
    }
}

/// Secret Shop gacha currencies/bookmarks that can be auto-purchased.
public enum TargetItem: String, CaseIterable, Identifiable, Codable, Sendable {
    case covenantBookmarks
    case mysticMedals
    case friendshipBookmarks

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .covenantBookmarks: return "Covenant Bookmarks"
        case .mysticMedals: return "Mystic Medals"
        case .friendshipBookmarks: return "Friendship Bookmarks"
        }
    }

    public var shortName: String {
        switch self {
        case .covenantBookmarks: return "Covenant BM"
        case .mysticMedals: return "Mystic Medals"
        case .friendshipBookmarks: return "Friendship BM"
        }
    }

    public var goldCost: Int {
        switch self {
        case .covenantBookmarks: return 184_000
        case .mysticMedals: return 280_000
        case .friendshipBookmarks: return 18_000
        }
    }

    public var quantityPerPurchase: Int {
        switch self {
        case .covenantBookmarks: return 5
        case .mysticMedals: return 50
        case .friendshipBookmarks: return 5
        }
    }
}

/// How the Secret Shop item list is scrolled from top slots to bottom slots.
public enum ScrollMethod: String, CaseIterable, Identifiable, Codable, Sendable {
    case drag
    case wheel

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .drag: return "Drag (Recommended)"
        case .wheel: return "Scroll Wheel"
        }
    }
}

/// Persistent user configuration for the reroll engine.
public struct RerollConfig: Equatable, Codable, Sendable {
    public var windowTitleContains: String = "Epic Seven"
    public var buyCovenant: Bool = true
    public var buyMystic: Bool = true
    public var buyFriendship: Bool = false
    public var maxSkystones: Int = 300
    public var minGold: Int = 500_000
    public var minSkystones: Int = 0
    public var actionDelaySeconds: Double = 0.50
    public var refreshDelaySeconds: Double = 0.90
    public var scrollMethod: ScrollMethod = .drag
    public var requireGreenBuyButton: Bool = true
    public var cornerFailsafeEnabled: Bool = true
    public var notifyOnFinish: Bool = true

    public init(
        windowTitleContains: String = "Epic Seven",
        buyCovenant: Bool = true,
        buyMystic: Bool = true,
        buyFriendship: Bool = false,
        maxSkystones: Int = 300,
        minGold: Int = 500_000,
        minSkystones: Int = 0,
        actionDelaySeconds: Double = 0.50,
        refreshDelaySeconds: Double = 0.90,
        scrollMethod: ScrollMethod = .drag,
        requireGreenBuyButton: Bool = true,
        cornerFailsafeEnabled: Bool = true,
        notifyOnFinish: Bool = true
    ) {
        self.windowTitleContains = windowTitleContains
        self.buyCovenant = buyCovenant
        self.buyMystic = buyMystic
        self.buyFriendship = buyFriendship
        self.maxSkystones = maxSkystones
        self.minGold = minGold
        self.minSkystones = minSkystones
        self.actionDelaySeconds = actionDelaySeconds
        self.refreshDelaySeconds = refreshDelaySeconds
        self.scrollMethod = scrollMethod
        self.requireGreenBuyButton = requireGreenBuyButton
        self.cornerFailsafeEnabled = cornerFailsafeEnabled
        self.notifyOnFinish = notifyOnFinish
    }

    public var enabledTargets: Set<TargetItem> {
        var targets: Set<TargetItem> = []
        if buyCovenant { targets.insert(.covenantBookmarks) }
        if buyMystic { targets.insert(.mysticMedals) }
        if buyFriendship { targets.insert(.friendshipBookmarks) }
        return targets
    }
}

/// A matched target item row in the Secret Shop list.
public struct DetectedItemRow: Equatable, Sendable {
    public var target: TargetItem
    public var matchedText: String
    public var titleRect: NormalizedRect
    public var buyButtonRect: NormalizedRect?
    public var stockText: String?
    public var isAlreadyBought: Bool
    public var isButtonGreen: Bool?

    public init(
        target: TargetItem,
        matchedText: String,
        titleRect: NormalizedRect,
        buyButtonRect: NormalizedRect?,
        stockText: String?,
        isAlreadyBought: Bool,
        isButtonGreen: Bool?
    ) {
        self.target = target
        self.matchedText = matchedText
        self.titleRect = titleRect
        self.buyButtonRect = buyButtonRect
        self.stockText = stockText
        self.isAlreadyBought = isAlreadyBought
        self.isButtonGreen = isButtonGreen
    }

    public var canBuy: Bool {
        buyButtonRect != nil && !isAlreadyBought && (isButtonGreen ?? true)
    }
}

/// Parsed snapshot of the Epic Seven Secret Shop window.
public struct ShopScreenState: Equatable, Sendable {
    public var isSecretShop: Bool
    public var gold: Int?
    public var skystones: Int?
    public var refreshButtonRect: NormalizedRect?
    public var modalBuyButtonRect: NormalizedRect?
    public var modalConfirmButtonRect: NormalizedRect?
    public var modalCancelButtonRect: NormalizedRect?
    public var detectedRows: [DetectedItemRow]
    public var allItemLikeTitles: [String]

    public init(
        isSecretShop: Bool,
        gold: Int?,
        skystones: Int?,
        refreshButtonRect: NormalizedRect?,
        modalBuyButtonRect: NormalizedRect?,
        modalConfirmButtonRect: NormalizedRect?,
        modalCancelButtonRect: NormalizedRect?,
        detectedRows: [DetectedItemRow],
        allItemLikeTitles: [String]
    ) {
        self.isSecretShop = isSecretShop
        self.gold = gold
        self.skystones = skystones
        self.refreshButtonRect = refreshButtonRect
        self.modalBuyButtonRect = modalBuyButtonRect
        self.modalConfirmButtonRect = modalConfirmButtonRect
        self.modalCancelButtonRect = modalCancelButtonRect
        self.detectedRows = detectedRows
        self.allItemLikeTitles = allItemLikeTitles
    }
}

/// Live counters for the current or most recent reroll session.
public struct RunStats: Equatable, Sendable {
    public var refreshes: Int = 0
    public var skystonesSpent: Int = 0
    public var covenantPurchases: Int = 0
    public var mysticPurchases: Int = 0
    public var friendshipPurchases: Int = 0
    public var estimatedGoldSpent: Int = 0
    public var currentGold: Int?
    public var currentSkystones: Int?

    public init() {}

    public var covenantBookmarks: Int { covenantPurchases * TargetItem.covenantBookmarks.quantityPerPurchase }
    public var mysticMedals: Int { mysticPurchases * TargetItem.mysticMedals.quantityPerPurchase }
    public var friendshipBookmarks: Int { friendshipPurchases * TargetItem.friendshipBookmarks.quantityPerPurchase }

    public mutating func recordPurchase(_ target: TargetItem) {
        switch target {
        case .covenantBookmarks:
            covenantPurchases += 1
        case .mysticMedals:
            mysticPurchases += 1
        case .friendshipBookmarks:
            friendshipPurchases += 1
        }
        estimatedGoldSpent += target.goldCost
    }
}

/// Timestamped status or diagnostic event displayed in the HUD log.
public struct LogEntry: Identifiable, Equatable, Sendable {
    public enum Level: String, Sendable {
        case info
        case success
        case warning
        case error
    }

    public let id: UUID
    public let timestamp: Date
    public let level: Level
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), level: Level, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.level = level
        self.message = message
    }
}
