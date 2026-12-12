import Foundation

public struct ShopSessionRecord: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var stopReason: String
    public var refreshes: Int
    public var skystonesSpent: Int
    public var covenantBookmarks: Int
    public var mysticMedals: Int
    public var friendshipBookmarks: Int
    public var estimatedGoldSpent: Int

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date = Date(),
        stopReason: String,
        refreshes: Int,
        skystonesSpent: Int,
        covenantBookmarks: Int,
        mysticMedals: Int,
        friendshipBookmarks: Int,
        estimatedGoldSpent: Int
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.stopReason = stopReason
        self.refreshes = refreshes
        self.skystonesSpent = skystonesSpent
        self.covenantBookmarks = covenantBookmarks
        self.mysticMedals = mysticMedals
        self.friendshipBookmarks = friendshipBookmarks
        self.estimatedGoldSpent = estimatedGoldSpent
    }
}

public struct LifetimeShopStats: Equatable, Codable, Sendable {
    public var totalSessions: Int
    public var totalRefreshes: Int
    public var totalSkystonesSpent: Int
    public var totalCovenantBookmarks: Int
    public var totalMysticMedals: Int
    public var totalFriendshipBookmarks: Int
    public var totalEstimatedGoldSpent: Int
    public var skystonesPerCovenantPack: Double?
    public var skystonesPerMysticPack: Double?
    public var covenantPer1000SS: Double?
    public var mysticPer1000SS: Double?

    public init(sessions: [ShopSessionRecord]) {
        self.totalSessions = sessions.count
        self.totalRefreshes = sessions.reduce(0) { $0 + $1.refreshes }
        self.totalSkystonesSpent = sessions.reduce(0) { $0 + $1.skystonesSpent }
        self.totalCovenantBookmarks = sessions.reduce(0) { $0 + $1.covenantBookmarks }
        self.totalMysticMedals = sessions.reduce(0) { $0 + $1.mysticMedals }
        self.totalFriendshipBookmarks = sessions.reduce(0) { $0 + $1.friendshipBookmarks }
        self.totalEstimatedGoldSpent = sessions.reduce(0) { $0 + $1.estimatedGoldSpent }

        let covPacks = Double(totalCovenantBookmarks) / 5.0
        let mysPacks = Double(totalMysticMedals) / 50.0
        let ss = Double(totalSkystonesSpent)

        self.skystonesPerCovenantPack = covPacks > 0 ? ((ss / covPacks) * 10.0).rounded() / 10.0 : nil
        self.skystonesPerMysticPack = mysPacks > 0 ? ((ss / mysPacks) * 10.0).rounded() / 10.0 : nil
        self.covenantPer1000SS = ss > 0 ? (((Double(totalCovenantBookmarks) / ss) * 1000.0) * 10.0).rounded() / 10.0 : nil
        self.mysticPer1000SS = ss > 0 ? (((Double(totalMysticMedals) / ss) * 1000.0) * 10.0).rounded() / 10.0 : nil
    }
}

public struct ShopHistorySummary: Equatable, Codable, Sendable {
    public var lifetime: LifetimeShopStats
    public var sessions: [ShopSessionRecord]

    public init(lifetime: LifetimeShopStats, sessions: [ShopSessionRecord]) {
        self.lifetime = lifetime
        self.sessions = sessions
    }
}

/// Persists Secret Shop reroll sessions to Application Support JSON and exports CSV.
public enum SessionHistoryStore {
    public static var defaultFileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("E7ShopReroller", isDirectory: true)
            .appendingPathComponent("shop-history.json")
    }

    public static func load(from url: URL = defaultFileURL) -> [ShopSessionRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ShopSessionRecord].self, from: data)) ?? []
    }

    public static func append(_ record: ShopSessionRecord, to url: URL = defaultFileURL) throws {
        var existing = load(from: url)
        existing.insert(record, at: 0)
        if existing.count > 500 {
            existing = Array(existing.prefix(500))
        }
        try save(existing, to: url)
    }

    public static func save(_ records: [ShopSessionRecord], to url: URL = defaultFileURL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(records)
        try data.write(to: url, options: .atomic)
    }

    public static func clear(at url: URL = defaultFileURL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public static func summary(from url: URL = defaultFileURL) -> ShopHistorySummary {
        let sessions = load(from: url)
        return ShopHistorySummary(lifetime: LifetimeShopStats(sessions: sessions), sessions: sessions)
    }

    public static func exportCSV(records: [ShopSessionRecord]) -> String {
        let fmt = ISO8601DateFormatter()
        var lines = ["started_at,ended_at,refreshes,skystones_spent,covenant_bookmarks,mystic_medals,friendship_bookmarks,estimated_gold_spent,stop_reason"]
        for r in records {
            let escapedReason = r.stopReason.replacingOccurrences(of: "\"", with: "\"\"")
            lines.append(
                "\(fmt.string(from: r.startedAt)),\(fmt.string(from: r.endedAt)),\(r.refreshes),\(r.skystonesSpent),\(r.covenantBookmarks),\(r.mysticMedals),\(r.friendshipBookmarks),\(r.estimatedGoldSpent),\"\(escapedReason)\""
            )
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
