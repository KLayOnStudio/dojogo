import Foundation

struct Campaign: Codable, Identifiable {
    let id: Int
    let name: String
    let description: String?
    let rules: String?
    let prize: String?
    let prizeUrl: String?
    let prizeImageUrl: String?
    let startDate: Date
    let endDate: Date
    let isActive: Bool

    /// Campaigns from 2027 on (Kangeiko) score "3 days in a row = swings count double"
    /// (GetCampaignLeaderboard's STREAK_DOUBLE_FROM); earlier ones Swings + Max Streak × 50.
    var usesStreakDouble: Bool {
        startDate >= DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: 1, day: 1).date!
    }
}

struct CampaignLeaderboardEntry: Codable, Identifiable {
    let rank: Int?          // nil before campaign starts
    let userId: String
    let nickname: String?
    let userNumber: Int?
    let kendoRank: String?
    let totalSwings: Int
    let maxStreak: Int
    /// Days in a row right now (newer backends; nil from older ones).
    let currentStreak: Int?
    let score: Int
    let isMe: Bool
    let isFriend: Bool
    let isPending: Bool

    var id: String { userId }

    var displayName: String {
        if let n = nickname, !n.isEmpty { return n }
        if let num = userNumber { return "#\(num)" }
        return "???"
    }
}

struct CampaignLeaderboardResponse: Codable {
    let campaign: Campaign
    let isParticipant: Bool
    let participantCount: Int
    let entries: [CampaignLeaderboardEntry]
}
