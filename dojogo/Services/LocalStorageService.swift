import Foundation

class LocalStorageService: ObservableObject {
    static let shared = LocalStorageService()

    private let userDefaults = UserDefaults.standard
    private let sessionsKey = "saved_sessions"
    private let sessionStatsKey = "saved_session_stats"
    private let userKey = "current_user"
    private let dojoNamesKey = "cached_dojo_names"
    private let dojoNamesCacheTimeKey = "dojo_names_cache_time"
    private let stageSwingsKeyPrefix = "stage_swings_"
    private let hotaruCountKeyPrefix = "hotaru_count_"
    private let logCountKeyPrefix = "log_count_"
    private let logsCutKeyPrefix = "logs_cut_total_"
    private let landedIslandsKeyPrefix = "landed_islands_v2_"   // v2: landing now needs a shimenawa
    private let shimenawaHeldKeyPrefix = "shimenawa_held_"
    private let boatShimenawaTakenKeyPrefix = "boat_shimenawa_taken_"
    private let kobuneAwakenedKeyPrefix = "kobune_awakened_"   // a bottle woke the boat once
    private let firstBottleSeenKeyPrefix = "first_bottle_seen_"   // NIMOTSU opened with a full bottle
    private let currentIslandKeyPrefix = "current_island_"
    private let litCandlesKeyPrefix = "lit_candles_"
    private let stageHotaruKeyPrefix = "stage_hotaru_"
    private let selectedAvatarKey = "selected_avatar"
    private let customAvatarKey = "custom_avatar"
    private let sessionIntroSeenKey = "session_intro_seen"
    private let lastSensorModeKey = "last_sensor_mode"
    private let lastSeenAnnouncementIdKey = "last_seen_announcement_id"

    static let availableAvatars: [String] = ["kendoka","kendoka2","kendoka3","kendoka4","kendoka5","kendoka6","kendoka7","kendoka8","kendoka9","kendoka10","Profile_men"]

    private init() {}

    // MARK: - Session Management

    func saveSession(_ session: Session) {
        var savedSessions = getSavedSessions()
        savedSessions.append(session)

        do {
            let encoded = try JSONEncoder().encode(savedSessions)
            userDefaults.set(encoded, forKey: sessionsKey)
        } catch {
            print("Failed to save session: \(error)")
        }
    }

    func getSavedSessions() -> [Session] {
        guard let data = userDefaults.data(forKey: sessionsKey) else {
            return []
        }

        do {
            let sessions = try JSONDecoder().decode([Session].self, from: data)
            return sessions
        } catch {
            print("Failed to decode sessions: \(error)")
            return []
        }
    }

    func getSessionsForUser(_ userId: String) -> [Session] {
        return getSavedSessions().filter { $0.userId == userId }
    }

    func getSessionsForDate(_ date: Date, userId: String) -> [Session] {
        let calendar = Calendar.current
        return getSessionsForUser(userId).filter { session in
            calendar.isDate(session.date, inSameDayAs: date)
        }
    }

    func getTotalSwingsForUser(_ userId: String) -> Int {
        return getSessionsForUser(userId).reduce(0) { $0 + $1.swingCount }
    }

    func getStreakForUser(_ userId: String) -> Int {
        let sessions = getSessionsForUser(userId)
        guard !sessions.isEmpty else { return 0 }

        // Sort sessions by date (most recent first)
        let sortedSessions = sessions.sorted { $0.date > $1.date }
        let calendar = Calendar.current
        var streak = 0
        var currentDate = Date()

        // Start from today and count backwards
        for i in 0..<365 { // Max 365 days
            let checkDate = calendar.date(byAdding: .day, value: -i, to: currentDate)!
            let hasSessionOnDate = sortedSessions.contains { session in
                calendar.isDate(session.date, inSameDayAs: checkDate)
            }

            if hasSessionOnDate {
                streak += 1
            } else if i > 0 { // If no session and it's not today, break the streak
                break
            }
        }

        return streak
    }

    // MARK: - Session Stats (for Insights)

    func saveSessionStats(_ stats: SessionStats, for sessionId: UUID) {
        var allStats = getAllSessionStats()
        allStats[sessionId.uuidString] = StoredSessionStats.from(stats)
        do {
            let encoded = try JSONEncoder().encode(allStats)
            userDefaults.set(encoded, forKey: sessionStatsKey)
        } catch {
            print("Failed to save session stats: \(error)")
        }
    }

    func getSessionStats(for sessionId: UUID) -> StoredSessionStats? {
        return getAllSessionStats()[sessionId.uuidString]
    }

    private func getAllSessionStats() -> [String: StoredSessionStats] {
        guard let data = userDefaults.data(forKey: sessionStatsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: StoredSessionStats].self, from: data)) ?? [:]
    }

    /// Merge server sessions into local storage (inserts only new ones)
    func mergeSessionsFromServer(_ sessions: [Session], stats: [UUID: StoredSessionStats]) {
        var existing = getSavedSessions()
        let existingIds = Set(existing.map { $0.id })

        var newCount = 0
        for session in sessions {
            guard !existingIds.contains(session.id) else { continue }
            existing.append(session)
            newCount += 1
        }

        if newCount > 0 {
            do {
                let encoded = try JSONEncoder().encode(existing)
                userDefaults.set(encoded, forKey: sessionsKey)
            } catch {
                print("Failed to save merged sessions: \(error)")
            }
        }

        // Merge stats
        if !stats.isEmpty {
            var allStats = getAllSessionStats()
            for (sessionId, stat) in stats {
                if allStats[sessionId.uuidString] == nil {
                    allStats[sessionId.uuidString] = stat
                }
            }
            if let encoded = try? JSONEncoder().encode(allStats) {
                userDefaults.set(encoded, forKey: sessionStatsKey)
            }
        }

        print("Merged \(newCount) new sessions from server (total local: \(existing.count))")
    }

    // MARK: - User Management

    func saveUser(_ user: User) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970  // Fix: Use Unix epoch, not Apple reference date
            let encoded = try encoder.encode(user)
            userDefaults.set(encoded, forKey: userKey)
        } catch {
            print("Failed to save user: \(error)")
        }
    }

    func getCurrentUser() -> User? {
        guard let data = userDefaults.data(forKey: userKey) else {
            return nil
        }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970  // Fix: Use Unix epoch, not Apple reference date
            let user = try decoder.decode(User.self, from: data)
            return user
        } catch {
            print("Failed to decode user: \(error)")
            return nil
        }
    }

    func clearUserData() {
        userDefaults.removeObject(forKey: userKey)
        userDefaults.removeObject(forKey: sessionsKey)
        userDefaults.removeObject(forKey: sessionStatsKey)
        // Clear stage swings for all users (iterate known keys)
        for key in userDefaults.dictionaryRepresentation().keys
            where key.hasPrefix(stageSwingsKeyPrefix) || key.hasPrefix(hotaruCountKeyPrefix)
                || key.hasPrefix(landedIslandsKeyPrefix) || key.hasPrefix(currentIslandKeyPrefix)
                || key.hasPrefix(shimenawaHeldKeyPrefix) || key.hasPrefix(boatShimenawaTakenKeyPrefix)
                || key.hasPrefix(kobuneAwakenedKeyPrefix) || key.hasPrefix(firstBottleSeenKeyPrefix)
                || key.hasPrefix(litCandlesKeyPrefix) || key.hasPrefix(stageHotaruKeyPrefix) {
            userDefaults.removeObject(forKey: key)
        }
    }

    // MARK: - Hotaru (collected fireflies, local only for now)

    func getHotaruCount(for userId: String) -> Int {
        userDefaults.integer(forKey: hotaruCountKeyPrefix + userId)
    }

    /// Adds to the user's hotaru total and returns the new total.
    @discardableResult
    func addHotaru(_ count: Int, for userId: String) -> Int {
        let total = getHotaruCount(for: userId) + count
        userDefaults.set(total, forKey: hotaruCountKeyPrefix + userId)
        return total
    }

    // MARK: - Logs (wood from straight cuts in the forest, local only for now)

    func getLogCount(for userId: String) -> Int {
        userDefaults.integer(forKey: logCountKeyPrefix + userId)
    }

    /// Adds to the user's log total (and, for new logs, to the logs ever cut) and returns the new total.
    @discardableResult
    func addLogs(_ count: Int, for userId: String) -> Int {
        let total = getLogCount(for: userId) + count
        userDefaults.set(total, forKey: logCountKeyPrefix + userId)
        if count > 0 { userDefaults.set(getLogsCut(for: userId) + count, forKey: logsCutKeyPrefix + userId) }
        return total
    }

    /// Logs ever cut in the forest (spending logs doesn't lower it): clears the north path.
    func getLogsCut(for userId: String) -> Int {
        userDefaults.integer(forKey: logsCutKeyPrefix + userId)
    }

    // MARK: - World (islands)

    /// Islands the user has landed on. Once landed (shimenawa hung at the dock),
    /// the boat docks there freely on every later voyage.
    func getLandedIslands(for userId: String) -> Set<Int> {
        Set(userDefaults.array(forKey: landedIslandsKeyPrefix + userId) as? [Int] ?? [])
    }

    func markLanded(_ island: Int, for userId: String) {
        var landed = getLandedIslands(for: userId)
        landed.insert(island)
        userDefaults.set(Array(landed).sorted(), forKey: landedIslandsKeyPrefix + userId)
    }

    // MARK: - Shimenawa (the key for landing on a new island)

    func getShimenawaHeld(for userId: String) -> Int {
        userDefaults.integer(forKey: shimenawaHeldKeyPrefix + userId)
    }

    /// The first shimenawa waits on the voyage boat until the user takes it.
    func hasTakenBoatShimenawa(for userId: String) -> Bool {
        userDefaults.bool(forKey: boatShimenawaTakenKeyPrefix + userId)
    }

    func takeBoatShimenawa(for userId: String) {
        guard !hasTakenBoatShimenawa(for: userId) else { return }
        userDefaults.set(true, forKey: boatShimenawaTakenKeyPrefix + userId)
        userDefaults.set(getShimenawaHeld(for: userId) + 1, forKey: shimenawaHeldKeyPrefix + userId)
    }

    /// The kobune's lantern is lit once with a full bottle of hotaru (spent); after
    /// that the boat is awake: lit whenever the avatar comes aboard, sailing freely.
    func isKobuneAwakened(for userId: String) -> Bool {
        userDefaults.bool(forKey: kobuneAwakenedKeyPrefix + userId)
    }

    func awakenKobune(for userId: String) {
        userDefaults.set(true, forKey: kobuneAwakenedKeyPrefix + userId)
    }

    /// The first full bottle puts a mark on NIMOTSU until the bag is opened.
    func hasSeenFirstBottle(for userId: String) -> Bool {
        userDefaults.bool(forKey: firstBottleSeenKeyPrefix + userId)
    }

    func markFirstBottleSeen(for userId: String) {
        userDefaults.set(true, forKey: firstBottleSeenKeyPrefix + userId)
    }

    /// Spends one full bottle on the kobune's lantern and wakes the boat, in one step.
    /// Returns false if it's already awake or no full bottle is held.
    @discardableResult
    func lightKobuneLantern(for userId: String) -> Bool {
        let held = getHotaruCount(for: userId)
        guard !isKobuneAwakened(for: userId), held >= HotaruEconomy.perBottle else { return false }
        userDefaults.set(held - HotaruEconomy.perBottle, forKey: hotaruCountKeyPrefix + userId)
        awakenKobune(for: userId)
        return true
    }

    /// Hangs a shimenawa at the island's dock: spends one and marks the island landed
    /// in the same step, so a used rope can never leave the island unopened.
    /// Returns false if none are held.
    @discardableResult
    func landWithShimenawa(on island: Int, for userId: String) -> Bool {
        let held = getShimenawaHeld(for: userId)
        guard held > 0 else { return false }
        userDefaults.set(held - 1, forKey: shimenawaHeldKeyPrefix + userId)
        markLanded(island, for: userId)
        return true
    }

    #if DEBUG
    /// Testing only: undo the voyage — not landed anywhere, no shimenawa held,
    /// the boat's shimenawa back on deck, no candles lit or stage hotaru, and back on the home island.
    func resetWorldForTesting(for userId: String) {
        for prefix in [landedIslandsKeyPrefix, shimenawaHeldKeyPrefix, boatShimenawaTakenKeyPrefix, kobuneAwakenedKeyPrefix,
                       firstBottleSeenKeyPrefix,
                       currentIslandKeyPrefix, litCandlesKeyPrefix, stageHotaruKeyPrefix] {
            userDefaults.removeObject(forKey: prefix + userId)
        }
    }

    /// Testing only: everything a new player starts without, on this phone. Island stage swings
    /// come back from the server for a signed-in account (only guests start truly fresh there).
    func resetProgressForTesting(for userId: String) {
        resetWorldForTesting(for: userId)
        for prefix in [stageSwingsKeyPrefix, hotaruCountKeyPrefix, logCountKeyPrefix, logsCutKeyPrefix] {
            userDefaults.removeObject(forKey: prefix + userId)
        }
        userDefaults.removeObject(forKey: sessionIntroSeenKey)
    }
    #endif

    // MARK: - Shrine candles (lit with bottles of hotaru to open a north island stage)

    func getLitCandles(for userId: String) -> [Int: Int] {
        guard let data = userDefaults.data(forKey: litCandlesKeyPrefix + userId) else { return [:] }
        return (try? JSONDecoder().decode([Int: Int].self, from: data)) ?? [:]
    }

    /// Spends one bottle of hotaru to light one more candle on `stageId`.
    /// Returns false (and changes nothing) without a full bottle or once the shrine is fully lit.
    @discardableResult
    func lightCandle(stageId: Int, required: Int, for userId: String) -> Bool {
        let held = getHotaruCount(for: userId)
        var lit = getLitCandles(for: userId)
        guard held >= HotaruEconomy.perBottle, (lit[stageId] ?? 0) < required else { return false }
        lit[stageId] = (lit[stageId] ?? 0) + 1
        guard let data = try? JSONEncoder().encode(lit) else { return false }
        userDefaults.set(held - HotaruEconomy.perBottle, forKey: hotaruCountKeyPrefix + userId)
        userDefaults.set(data, forKey: litCandlesKeyPrefix + userId)
        return true
    }

    // MARK: - Stage hotaru (formed at each stage, for north island goals)

    func getStageHotaru(for userId: String) -> [Int: Int] {
        guard let data = userDefaults.data(forKey: stageHotaruKeyPrefix + userId) else { return [:] }
        return (try? JSONDecoder().decode([Int: Int].self, from: data)) ?? [:]
    }

    /// Adds the hotaru a session formed (caught or not) to its stage's total.
    func addStageHotaru(_ count: Int, stageId: Int, for userId: String) {
        var current = getStageHotaru(for: userId)
        current[stageId] = (current[stageId] ?? 0) + count
        if let data = try? JSONEncoder().encode(current) {
            userDefaults.set(data, forKey: stageHotaruKeyPrefix + userId)
        }
    }

    /// The island the map opens on (where the user last was).
    func getCurrentIsland(for userId: String) -> Int {
        let v = userDefaults.integer(forKey: currentIslandKeyPrefix + userId)
        return v == 0 ? 1 : v
    }

    func setCurrentIsland(_ island: Int, for userId: String) {
        userDefaults.set(island, forKey: currentIslandKeyPrefix + userId)
    }

    // MARK: - Stage Swings (cumulative progress)

    func getStageSwings(for userId: String) -> [Int: Int] {
        let key = stageSwingsKeyPrefix + userId
        guard let data = userDefaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([Int: Int].self, from: data)) ?? [:]
    }

    func addSwingsToStage(_ stageId: Int, swings: Int, for userId: String) {
        var current = getStageSwings(for: userId)
        current[stageId] = (current[stageId] ?? 0) + swings
        let key = stageSwingsKeyPrefix + userId
        if let data = try? JSONEncoder().encode(current) {
            userDefaults.set(data, forKey: key)
        }
    }

    func clearStoredUser() {
        userDefaults.removeObject(forKey: userKey)
    }

    // MARK: - Dojo Names Cache

    func saveDojoNames(_ names: [String]) {
        userDefaults.set(names, forKey: dojoNamesKey)
        userDefaults.set(Date().timeIntervalSince1970, forKey: dojoNamesCacheTimeKey)
    }

    func getCachedDojoNames() -> [String] {
        return userDefaults.stringArray(forKey: dojoNamesKey) ?? []
    }

    /// Returns true if cache is older than 24 hours or doesn't exist
    func shouldRefreshDojoNames() -> Bool {
        guard let cacheTime = userDefaults.object(forKey: dojoNamesCacheTimeKey) as? Double else {
            return true
        }
        let cacheDate = Date(timeIntervalSince1970: cacheTime)
        let hoursSinceCache = Date().timeIntervalSince(cacheDate) / 3600
        return hoursSinceCache > 24
    }

    /// Add a new dojo name to local cache (for immediate UI feedback)
    func addDojoNameToCache(_ name: String) {
        var names = getCachedDojoNames()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !names.contains(where: { $0.lowercased() == trimmed.lowercased() }) {
            names.append(trimmed)
            names.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            userDefaults.set(names, forKey: dojoNamesKey)
        }
    }

    // MARK: - Avatar

    func saveSelectedAvatar(_ name: String) {
        userDefaults.set(name, forKey: selectedAvatarKey)
    }

    func getSelectedAvatar() -> String {
        return userDefaults.string(forKey: selectedAvatarKey) ?? LocalStorageService.availableAvatars[0]
    }

    /// The player's custom avatar code, kept while an OG avatar is selected.
    func getCustomAvatar() -> String {
        userDefaults.string(forKey: customAvatarKey) ?? CustomAvatar.default.code
    }

    func saveCustomAvatar(_ code: String) {
        userDefaults.set(code, forKey: customAvatarKey)
    }

    // MARK: - Session Intro

    func hasSeenSessionIntro() -> Bool {
        return userDefaults.bool(forKey: sessionIntroSeenKey)
    }

    func setSessionIntroSeen() {
        userDefaults.set(true, forKey: sessionIntroSeenKey)
    }

    // MARK: - Announcements

    func getLastSeenAnnouncementId() -> Int {
        return userDefaults.integer(forKey: lastSeenAnnouncementIdKey)
    }

    func saveLastSeenAnnouncementId(_ id: Int) {
        userDefaults.set(id, forKey: lastSeenAnnouncementIdKey)
    }

    func getDismissedAnnouncementIds() -> Set<Int> {
        let array = userDefaults.array(forKey: "dismissed_announcement_ids") as? [Int] ?? []
        return Set(array)
    }

    func dismissAnnouncement(_ id: Int) {
        var current = getDismissedAnnouncementIds()
        current.insert(id)
        userDefaults.set(Array(current), forKey: "dismissed_announcement_ids")
    }

    func undismissAnnouncement(_ id: Int) {
        var current = getDismissedAnnouncementIds()
        current.remove(id)
        userDefaults.set(Array(current), forKey: "dismissed_announcement_ids")
    }

    // MARK: - Last Sensor Mode

    func getLastSensorMode() -> SensorMode {
        guard let raw = userDefaults.string(forKey: lastSensorModeKey),
              let mode = SensorMode(rawValue: raw) else { return .phone }
        return mode == .sensor && !SensorMode.sensorAvailable ? .phone : mode
    }

    func saveLastSensorMode(_ mode: SensorMode) {
        userDefaults.set(mode.rawValue, forKey: lastSensorModeKey)
    }

    // MARK: - Last Session

    func getLastSession(for userId: String) -> (session: Session, stats: StoredSessionStats?)? {
        let sessions = getSessionsForUser(userId)
        guard let latest = sessions.sorted(by: { $0.date > $1.date }).first else { return nil }
        let stats = getSessionStats(for: latest.id)
        return (latest, stats)
    }

    // MARK: - Session Reports (file-based)

    private func sessionReportsDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("session_reports", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func saveSessionReport(_ report: StoredSessionReport) {
        let dir = sessionReportsDirectory()
        let fileURL = dir.appendingPathComponent("\(report.sessionId.uuidString).json")
        do {
            let data = try JSONEncoder().encode(report)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save session report: \(error)")
        }
        pruneOldReports(keep: 5)
    }

    func getSessionReport(for sessionId: UUID) -> StoredSessionReport? {
        let dir = sessionReportsDirectory()
        let fileURL = dir.appendingPathComponent("\(sessionId.uuidString).json")
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(StoredSessionReport.self, from: data)
    }

    func getLastSessionReport(for userId: String) -> StoredSessionReport? {
        let sessions = getSessionsForUser(userId)
        let sorted = sessions.sorted { $0.date > $1.date }
        for session in sorted {
            if let report = getSessionReport(for: session.id) {
                return report
            }
        }
        return nil
    }

    private func pruneOldReports(keep: Int) {
        let dir = sessionReportsDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles
        ) else { return }

        guard files.count > keep else { return }

        let sorted = files.sorted { a, b in
            let dateA = (try? a.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let dateB = (try? b.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return dateA < dateB
        }

        for file in sorted.prefix(sorted.count - keep) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: - Statistics

    func getSessionReport(for session: Session) -> SessionReport {
        let totalSessions = getSessionsForUser(session.userId).count
        let totalSwings = getTotalSwingsForUser(session.userId)
        let currentStreak = getStreakForUser(session.userId)

        return SessionReport(
            session: session,
            totalSessions: totalSessions,
            totalSwings: totalSwings,
            currentStreak: currentStreak
        )
    }
}

struct SessionReport {
    let session: Session
    let totalSessions: Int
    let totalSwings: Int
    let currentStreak: Int
}

struct StoredSessionStats: Codable {
    let tempo: Double?
    let avgSpeed: Double?
    let maxSpeed: Double?
    let maxPower: Double?
    let avgReactionMs: Double?
    let avgStrikeTimeMs: Double?

    static func from(_ stats: SessionStats) -> StoredSessionStats {
        StoredSessionStats(
            tempo: stats.tempo,
            avgSpeed: stats.avgSpeed,
            maxSpeed: stats.maxSpeed,
            maxPower: stats.maxPower,
            avgReactionMs: stats.reactionResult?.avgReactionMs,
            avgStrikeTimeMs: stats.avgStrikeTimeMs
        )
    }
}