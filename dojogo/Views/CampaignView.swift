import SwiftUI

struct CampaignView: View {
    @Environment(\.dismiss) var dismiss

    @State private var leaderboardData: CampaignLeaderboardResponse? = nil
    @State private var isLoading = true
    @State private var isJoining = false
    @State private var showRules = false
    @State private var showInvite = false
    @State private var pendingRequestIds: Set<String> = []   // optimistic UI
    @StateObject private var nudgeViewModel = NakamaViewModel()
    @State private var nudgeSheetEntry: CampaignLeaderboardEntry?

    // Sprite animation
    @State private var frameIndex = 0
    private let frames = CampaignIconView.idleFrames   // the same picture as on the map (snow building up in winter)
    private let animTimer = Timer.publish(every: 0.15, on: .main, in: .common).autoconnect()

    private var campaign: Campaign? { leaderboardData?.campaign }
    private var isParticipant: Bool { leaderboardData?.isParticipant ?? false }
    private var entries: [CampaignLeaderboardEntry] { leaderboardData?.entries ?? [] }
    private var participantCount: Int { leaderboardData?.participantCount ?? 0 }

    private var cal: Calendar { Calendar.current }
    private var today: Date { cal.startOfDay(for: Date()) }

    private var campaignStarted: Bool {
        guard let c = campaign else { return false }
        return today >= cal.startOfDay(for: c.startDate)
    }

    private var status: CampaignStatus {
        guard let c = campaign else { return .upcoming }
        let startDay = cal.startOfDay(for: c.startDate)
        let endDay = cal.startOfDay(for: c.endDate)
        if today < startDay { return .upcoming }
        if today > endDay { return .ended }
        return .active
    }

    private var daysUntilStart: Int {
        guard let c = campaign else { return 0 }
        let startDay = cal.startOfDay(for: c.startDate)
        return max(cal.dateComponents([.day], from: today, to: startDay).day ?? 0, 0)
    }

    private var daysRemaining: Int {
        guard let c = campaign else { return 0 }
        let endDay = cal.startOfDay(for: c.endDate)
        return max(cal.dateComponents([.day], from: today, to: endDay).day ?? 0, 0)
    }

    private var campaignDateRangeLabel: String {
        guard let c = campaign else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        let start = fmt.string(from: c.startDate).uppercased()
        fmt.dateFormat = "MMM d, yyyy"
        let end = fmt.string(from: c.endDate).uppercased()
        return "\(start) – \(end)"
    }

    private var campaignStartLabel: String {
        guard let c = campaign else { return "" }
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return fmt.string(from: c.startDate)
    }

    enum CampaignStatus {
        case upcoming, active, ended
        var label: String {
            switch self {
            case .upcoming: return "UPCOMING"
            case .active: return "ACTIVE"
            case .ended: return "ENDED"
            }
        }
        var color: Color {
            switch self {
            case .upcoming: return .cyan
            case .active: return .green
            case .ended: return .gray
            }
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                HStack {
                    Button(action: { dismiss() }) {
                        Text("← BACK")
                            .font(.pixelifyButton)
                            .foregroundColor(.white)
                    }
                    .buttonStyle(PixelButtonStyle())
                    Spacer()
                    Text("CAMPAIGN")
                        .font(.pixelifyHeadline)
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: { showRules = true }) {
                        Text("RULES")
                            .font(.pixelify(size: 11, weight: .bold))
                            .foregroundColor(.cyan)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 0)
                                    .stroke(Color.cyan.opacity(0.6), lineWidth: 1)
                            )
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)

                if isLoading {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            heroSection

                            // Non-participants see SIGN UP above the leaderboard
                            if status != .ended && !isParticipant {
                                joinSection
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 20)
                            }

                            // Before it opens: what it is and what you can win, on the page itself
                            if status == .upcoming {
                                introSection
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 20)
                            }
                            if status != .ended, let prize = campaign?.prize, !prize.isEmpty {
                                prizeSection(prize)
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 20)
                            }

                            Divider()
                                .background(Color.white.opacity(0.15))
                                .padding(.horizontal, 20)

                            leaderboardSection

                            // Participants see YOU'RE IN + INVITE below the leaderboard
                            if status != .ended && isParticipant {
                                Divider()
                                    .background(Color.white.opacity(0.15))
                                    .padding(.horizontal, 20)
                                    .padding(.top, 8)

                                joinSection
                                    .padding(.horizontal, 20)
                                    .padding(.top, 16)
                                    .padding(.bottom, 12)

                                Button(action: { showInvite = true }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "person.2.fill")
                                            .font(.system(size: 12))
                                        Text("INVITE NAKAMA")
                                            .font(.pixelifySmall)
                                    }
                                    .foregroundColor(.cyan)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 0)
                                            .stroke(Color.cyan.opacity(0.5), lineWidth: 1)
                                    )
                                }
                                .padding(.horizontal, 20)
                                .padding(.bottom, 40)
                            } else {
                                Spacer().frame(height: 40)
                            }
                        }
                    }
                }
            }
        }
        .task {
            await loadLeaderboard()
        }
        .sheet(isPresented: $showRules) {
            CampaignRulesSheet(campaign: campaign)
        }
        .sheet(isPresented: $showInvite) {
            if let c = campaign {
                CampaignInviteSheet(campaign: c, participantIds: Set(entries.map { $0.userId }))
            }
        }
        .sheet(item: $nudgeSheetEntry) { entry in
            let target = NudgeTarget(userId: entry.userId, displayName: entry.displayName)
            let mode: NudgeSheetMode = {
                if entry.isFriend {
                    return nudgeViewModel.isOnNudgeCooldown(userId: entry.userId) ? .cooldown : .presets
                } else if entry.isPending || pendingRequestIds.contains(entry.userId) {
                    return .requestPending
                } else {
                    return .sendRequest
                }
            }()
            NudgeComposeSheet(
                target: target,
                mode: mode,
                onSendMessage: { message in
                    Task { await nudgeViewModel.sendNudge(toUserId: entry.userId, message: message) }
                },
                onSendRequest: {
                    Task { await sendNakamaRequest(to: entry.userId) }
                }
            )
        }
        .alert(
            "Couldn't do that",
            isPresented: Binding(
                get: { nudgeViewModel.errorMessage != nil },
                set: { if !$0 { nudgeViewModel.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(nudgeViewModel.errorMessage ?? "")
        }
    }

    // MARK: - Hero Section

    private var heroSection: some View {
        VStack(spacing: 10) {
            Image(frames[frameIndex])
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
                .onReceive(animTimer) { _ in
                    frameIndex = (frameIndex + 1) % frames.count
                }

            Text(status.label)
                .font(.pixelify(size: 10, weight: .bold))
                .foregroundColor(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(status.color)

            Text(campaign?.name ?? "Campaign")
                .font(.pixelifyTitle)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text(campaignDateRangeLabel)
                .font(.pixelifySmall)
                .foregroundColor(.gray)

            switch status {
            case .upcoming:
                Text("D-\(daysUntilStart) — Starts in \(daysUntilStart) day\(daysUntilStart == 1 ? "" : "s")")
                    .font(.pixelifyBody)
                    .foregroundColor(.cyan)
            case .active:
                Text("\(daysRemaining) day\(daysRemaining == 1 ? "" : "s") remaining")
                    .font(.pixelifyBody)
                    .foregroundColor(.green)
            case .ended:
                Text("Challenge complete")
                    .font(.pixelifyBody)
                    .foregroundColor(.gray)
            }

            if participantCount > 0 {
                Text("\(participantCount) kenshi\(participantCount == 1 ? "" : "s") enrolled")
                    .font(.pixelify(size: 10))
                    .foregroundColor(.gray)
            }
        }
        .padding(.bottom, 24)
    }

    // MARK: - Intro (upcoming)

    private var introSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("OPENS \(campaignStartLabel.uppercased())")
                .font(.pixelify(size: 10, weight: .bold))
                .foregroundColor(.cyan)

            if let text = campaign?.description, !text.isEmpty {
                Text(text)
                    .font(.pixelifyBody)
                    .foregroundColor(.white)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if campaign?.usesStreakDouble == true {
                HStack(spacing: 8) {
                    FormulaBox(label: "3 DAYS IN A ROW", color: .orange)
                    Text("→")
                        .font(.pixelifyBodyBold)
                        .foregroundColor(.white)
                    FormulaBox(label: "SWINGS × 2", color: .green)
                }
            }

            Button(action: { showRules = true }) {
                Text("HOW SCORING WORKS →")
                    .font(.pixelify(size: 10, weight: .bold))
                    .foregroundColor(.cyan)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white.opacity(0.15), lineWidth: 1))
    }

    // MARK: - Prize

    private func prizeSection(_ prize: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PRIZE")
                .font(.pixelify(size: 10, weight: .bold))
                .foregroundColor(.yellow)

            if let urlString = campaign?.prizeImageUrl, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFit().frame(maxWidth: .infinity)
                    } else {
                        Rectangle().fill(Color.white.opacity(0.05)).frame(maxWidth: .infinity, minHeight: 100)
                    }
                }
            }

            Text(prize)
                .font(.pixelifyBody)
                .foregroundColor(.white)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.yellow.opacity(0.5), lineWidth: 1))
    }

    // MARK: - Join Section

    private var joinSection: some View {
        Group {
            if isParticipant {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                    Text("YOU'RE IN!")
                        .font(.pixelifyBodyBold)
                }
                .foregroundColor(.green)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.green.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 0)
                        .stroke(Color.green, lineWidth: 2)
                )
            } else {
                Button(action: { Task { await joinCampaign() } }) {
                    if isJoining {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .black))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(status == .active ? Color.green : Color.cyan)
                    } else {
                        Text("SIGN UP")
                            .font(.pixelifyBodyBold)
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(status == .active ? Color.green : Color.cyan)
                            .overlay(
                                RoundedRectangle(cornerRadius: 0)
                                    .stroke(Color.white, lineWidth: 2)
                            )
                    }
                }
                .disabled(isJoining)
            }
        }
    }

    // MARK: - Leaderboard Section

    private var leaderboardSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Section header
            HStack {
                Text(campaignStarted ? "LEADERBOARD" : "PARTICIPANTS")
                    .font(.pixelify(size: 10, weight: .bold))
                    .foregroundColor(.gray)
                Spacer()
                if !campaignStarted {
                    Text("Rankings open on \(campaignStartLabel)")
                        .font(.pixelify(size: 9))
                        .foregroundColor(.gray)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 10)

            if campaignStarted {
                // Column headers
                HStack(spacing: 0) {
                    Text("#")
                        .frame(width: 32, alignment: .center)
                    Text("NAME")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("SWINGS")
                        .frame(width: 58, alignment: .trailing)
                    Text("STREAK")
                        .frame(width: 52, alignment: .trailing)
                    Text("SCORE")
                        .frame(width: 58, alignment: .trailing)
                }
                .font(.pixelify(size: 9, weight: .bold))
                .foregroundColor(.gray)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.04))
            }

            if entries.isEmpty {
                Text(campaignStarted ? "No participants yet." : "No one has signed up yet. Be the first!")
                    .font(.pixelify(size: 10))
                    .foregroundColor(.gray)
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if campaignStarted {
                ForEach(entries) { entry in
                    activeLeaderboardRow(entry: entry)
                }
            } else {
                ForEach(entries) { entry in
                    participantRow(entry: entry)
                }
            }
        }
    }

    /// Streak-double campaigns: the current streak, with ×2 while on double.
    /// Earlier campaigns: the best streak.
    @ViewBuilder
    private func streakCell(_ entry: CampaignLeaderboardEntry) -> some View {
        if campaign?.usesStreakDouble == true {
            let cur = entry.currentStreak ?? 0
            HStack(spacing: 3) {
                Text("\(cur)d")
                    .font(.pixelifySmall)
                    .foregroundColor(.orange.opacity(cur > 0 ? 0.9 : 0.4))
                if cur >= 3 {
                    Text("×2")
                        .font(.pixelify(size: 8, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 2)
                        .background(Color.orange)
                }
            }
        } else {
            Text("\(entry.maxStreak)d")
                .font(.pixelifySmall)
                .foregroundColor(.orange.opacity(0.9))
        }
    }

    // MARK: - Active leaderboard row (with scores)

    private func activeLeaderboardRow(entry: CampaignLeaderboardEntry) -> some View {
        HStack(spacing: 0) {
            Text("#\(entry.rank ?? 0)")
                .font(.pixelifyBodyBold)
                .foregroundColor(rankColor(entry.rank ?? 0))
                .frame(width: 32, alignment: .center)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                    .font(.pixelifyBody)
                    .foregroundColor(entry.isMe ? .yellow : .white)
                    .lineLimit(1)
                if entry.isMe {
                    Text("YOU")
                        .font(.pixelify(size: 7, weight: .bold))
                        .foregroundColor(.yellow.opacity(0.7))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("\(entry.totalSwings)")
                .font(.pixelifySmall)
                .foregroundColor(.white.opacity(0.8))
                .frame(width: 58, alignment: .trailing)

            streakCell(entry)
                .frame(width: 52, alignment: .trailing)

            Text("\(entry.score)")
                .font(.pixelify(size: 11, weight: .bold))
                .foregroundColor(entry.isMe ? .yellow : .green)
                .frame(width: 58, alignment: .trailing)

            if !entry.isMe {
                Button(action: { nudgeSheetEntry = entry }) {
                    Image("tegami")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .opacity(entry.isFriend ? 0.7 : 0.35)
                }
                .buttonStyle(.plain)
                .padding(.leading, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(entry.isMe ? Color.yellow.opacity(0.06) : Color.white.opacity(0.02))
        .overlay(
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    // MARK: - Pre-start participant row (no scores, nakama button)

    private func participantRow(entry: CampaignLeaderboardEntry) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.displayName)
                    .font(.pixelifyBody)
                    .foregroundColor(entry.isMe ? .yellow : .white)
                    .lineLimit(1)
                if entry.isMe {
                    Text("YOU")
                        .font(.pixelify(size: 7, weight: .bold))
                        .foregroundColor(.yellow.opacity(0.7))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !entry.isMe {
                nakamaButton(entry: entry)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(entry.isMe ? Color.yellow.opacity(0.06) : Color.white.opacity(0.02))
        .overlay(
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 1),
            alignment: .bottom
        )
    }

    @ViewBuilder
    private func nakamaButton(entry: CampaignLeaderboardEntry) -> some View {
        let alreadySent = pendingRequestIds.contains(entry.userId)
        if entry.isFriend {
            Text("NAKAMA")
                .font(.pixelify(size: 9, weight: .bold))
                .foregroundColor(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .overlay(
                    RoundedRectangle(cornerRadius: 0)
                        .stroke(Color.green.opacity(0.5), lineWidth: 1)
                )
        } else if entry.isPending || alreadySent {
            Text("PENDING")
                .font(.pixelify(size: 9, weight: .bold))
                .foregroundColor(.gray)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .overlay(
                    RoundedRectangle(cornerRadius: 0)
                        .stroke(Color.gray.opacity(0.4), lineWidth: 1)
                )
        } else {
            Button(action: { Task { await sendNakamaRequest(to: entry.userId) } }) {
                Text("+ NAKAMA")
                    .font(.pixelify(size: 9, weight: .bold))
                    .foregroundColor(.yellow)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 0)
                            .stroke(Color.yellow.opacity(0.6), lineWidth: 1)
                    )
            }
        }
    }

    private func rankColor(_ rank: Int) -> Color {
        switch rank {
        case 1: return .yellow
        case 2: return Color(white: 0.75)
        case 3: return Color(red: 0.8, green: 0.5, blue: 0.2)
        default: return .white.opacity(0.5)
        }
    }

    // MARK: - Actions

    private func loadLeaderboard() async {
        #if DEBUG
        // -campaignPreview: show an upcoming Kangeiko with no sign-ups, without the server
        if ProcessInfo.processInfo.arguments.contains("-campaignPreview") {
            let day = { (d: Int) in DateComponents(calendar: .current, year: 2027, month: 1, day: d).date! }
            let c = Campaign(id: 0, name: "Kangeiko 寒稽古",
                             description: "Happy New Year, kenshis! Kangeiko (寒稽古) is winter training: in the coldest days of the year, we show up and swing anyway. From January 5 to Daikan (大寒) on the 20th, let's start 2027 by training together every day.",
                             rules: "Train 3 days in a row and your swings count double.",
                             prize: "#1: a KIKENTAI bokken bag, made to carry a tachi and kodachi pair (photos coming soon).\n\nTop 3, and everyone who reaches 2,027 points: a tare for your DojoGo avatar.",
                             prizeUrl: nil, prizeImageUrl: nil,
                             startDate: day(5), endDate: day(20), isActive: true)
            await MainActor.run {
                leaderboardData = CampaignLeaderboardResponse(campaign: c, isParticipant: false,
                                                              participantCount: 0, entries: [])
                isLoading = false
            }
            return
        }
        #endif
        do {
            let data = try await APIService.shared.getCampaignLeaderboard()
            await MainActor.run { leaderboardData = data }
        } catch {
            print("Failed to load campaign leaderboard: \(error)")
        }
        await MainActor.run { isLoading = false }
    }

    private func joinCampaign() async {
        guard let campaignId = campaign?.id else { return }
        await MainActor.run { isJoining = true }
        do {
            try await APIService.shared.joinCampaign(campaignId: campaignId)
            await loadLeaderboard()
        } catch {
            print("Failed to join campaign: \(error)")
        }
        await MainActor.run { isJoining = false }
    }

    private func sendNakamaRequest(to userId: String) async {
        await MainActor.run { pendingRequestIds.insert(userId) }
        do {
            _ = try await APIService.shared.createFriendRequest(toUserId: userId)
        } catch {
            await MainActor.run { pendingRequestIds.remove(userId) }
            print("Failed to send nakama request: \(error)")
        }
    }
}

// MARK: - Rules Sheet

private struct CampaignRulesSheet: View {
    let campaign: Campaign?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: { dismiss() }) {
                        Text("CLOSE")
                            .font(.pixelifyButton)
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        // Description
                        VStack(alignment: .leading, spacing: 10) {
                            Text("FROM THE CREATOR")
                                .font(.pixelify(size: 10, weight: .bold))
                                .foregroundColor(.gray)
                            Text(campaign?.description ?? "")
                                .font(.pixelifyBody)
                                .foregroundColor(.white)
                                .lineSpacing(4)
                        }

                        Divider().background(Color.white.opacity(0.15))

                        // Rules
                        VStack(alignment: .leading, spacing: 10) {
                            Text("RULES & SCORING")
                                .font(.pixelify(size: 10, weight: .bold))
                                .foregroundColor(.gray)
                            Text(campaign?.rules ?? "")
                                .font(.pixelifyBody)
                                .foregroundColor(.white)
                                .lineSpacing(4)

                            if campaign?.usesStreakDouble == true {
                                streakDoubleRules
                            } else {
                            HStack(spacing: 8) {
                                FormulaBox(label: "SWINGS", color: .green)
                                Text("+")
                                    .font(.pixelifyBodyBold)
                                    .foregroundColor(.white)
                                FormulaBox(label: "MAX STREAK × 50", color: .orange)
                                Text("= SCORE")
                                    .font(.pixelifyBodyBold)
                                    .foregroundColor(.white)
                            }
                            .padding(.top, 4)

                            Text("e.g. 768 swings + (7-day streak × 50) = 1,118 pts")
                                .font(.pixelify(size: 10))
                                .foregroundColor(.gray)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.05))
                                .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white.opacity(0.1), lineWidth: 1))
                            }
                        }

                        Divider().background(Color.white.opacity(0.15))

                        // Prize
                        VStack(alignment: .leading, spacing: 10) {
                            Text("PRIZE")
                                .font(.pixelify(size: 10, weight: .bold))
                                .foregroundColor(.gray)

                            if let imageUrlString = campaign?.prizeImageUrl,
                               let imageUrl = URL(string: imageUrlString) {
                                AsyncImage(url: imageUrl) { phase in
                                    switch phase {
                                    case .success(let image):
                                        image
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxWidth: .infinity)
                                    case .failure:
                                        Rectangle()
                                            .fill(Color.white.opacity(0.05))
                                            .frame(maxWidth: .infinity, minHeight: 100)
                                            .overlay(
                                                Text("Prize image unavailable")
                                                    .font(.pixelifySmall)
                                                    .foregroundColor(.gray)
                                            )
                                    default:
                                        Rectangle()
                                            .fill(Color.white.opacity(0.05))
                                            .frame(maxWidth: .infinity, minHeight: 100)
                                            .overlay(ProgressView().tint(.gray))
                                    }
                                }
                            }

                            Text(campaign?.prize ?? "")
                                .font(.pixelifyBody)
                                .foregroundColor(.yellow)
                                .lineSpacing(4)

                            if let urlString = campaign?.prizeUrl, let url = URL(string: urlString) {
                                Link(destination: url) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.system(size: 12))
                                        Text("Check out Kikentai")
                                            .font(.pixelifySmall)
                                    }
                                    .foregroundColor(.cyan)
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
    }
}

// MARK: - Invite Sheet

private struct CampaignInviteSheet: View {
    let campaign: Campaign
    let participantIds: Set<String>
    @Environment(\.dismiss) var dismiss

    @State private var friends: [FriendInfo] = []
    @State private var selected: Set<String> = []
    @State private var isLoading = true
    @State private var isSending = false
    @State private var sentCount: Int? = nil

    private var eligibleFriends: [FriendInfo] {
        friends.filter { !participantIds.contains($0.userId) }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button("CANCEL") { dismiss() }
                        .font(.pixelifyButton)
                        .foregroundColor(.white)
                    Spacer()
                    Text("INVITE NAKAMA")
                        .font(.pixelifyHeadline)
                        .foregroundColor(.white)
                    Spacer()
                    Button(action: sendInvites) {
                        Text(isSending ? "..." : "SEND")
                            .font(.pixelifyButton)
                            .foregroundColor(selected.isEmpty ? .gray : .cyan)
                    }
                    .disabled(selected.isEmpty || isSending)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 20)

                if let count = sentCount {
                    Text("Invited \(count) nakama!")
                        .font(.pixelifyBody)
                        .foregroundColor(.green)
                        .padding(.bottom, 16)
                } else if isLoading {
                    Spacer()
                    ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                    Spacer()
                } else if eligibleFriends.isEmpty {
                    Spacer()
                    Text("All your nakama are already in!")
                        .font(.pixelifyBody)
                        .foregroundColor(.gray)
                        .multilineTextAlignment(.center)
                        .padding(24)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(eligibleFriends, id: \.userId) { friend in
                                HStack(spacing: 12) {
                                    Text(friend.nickname ?? "#\(friend.userNumber ?? 0)")
                                        .font(.pixelifyBody)
                                        .foregroundColor(.white)
                                    if let rank = friend.kendoRank {
                                        Text(rank)
                                            .font(.pixelify(size: 9))
                                            .foregroundColor(.gray)
                                    }
                                    Spacer()
                                    if selected.contains(friend.userId) {
                                        Image(systemName: "checkmark.square.fill")
                                            .foregroundColor(.cyan)
                                    } else {
                                        Image(systemName: "square")
                                            .foregroundColor(.gray)
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 14)
                                .background(selected.contains(friend.userId) ? Color.cyan.opacity(0.08) : Color.clear)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if selected.contains(friend.userId) {
                                        selected.remove(friend.userId)
                                    } else {
                                        selected.insert(friend.userId)
                                    }
                                }
                            }
                        }
                    }

                    if !eligibleFriends.isEmpty {
                        Button(action: {
                            if selected.count == eligibleFriends.count {
                                selected.removeAll()
                            } else {
                                selected = Set(eligibleFriends.map { $0.userId })
                            }
                        }) {
                            Text(selected.count == eligibleFriends.count ? "Deselect All" : "Select All")
                                .font(.pixelifySmall)
                                .foregroundColor(.gray)
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
        }
        .task { await loadFriends() }
    }

    private func loadFriends() async {
        friends = (try? await APIService.shared.getFriends()) ?? []
        isLoading = false
    }

    private func sendInvites() {
        guard !selected.isEmpty else { return }
        isSending = true
        Task {
            let count = (try? await APIService.shared.sendCampaignInvite(
                campaignId: campaign.id,
                userIds: Array(selected)
            )) ?? 0
            await MainActor.run {
                sentCount = count
                isSending = false
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { dismiss() }
        }
    }
}


// MARK: - Streak-double rules (Kangeiko)

extension CampaignRulesSheet {
    /// "3 days in a row = swings ×2", with an example week.
    var streakDoubleRules: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                FormulaBox(label: "3 DAYS IN A ROW", color: .orange)
                Text("→")
                    .font(.pixelifyBodyBold)
                    .foregroundColor(.white)
                FormulaBox(label: "SWINGS × 2", color: .green)
            }
            .padding(.top, 4)

            // Example week: 100 swings a day, a miss on Friday
            let days: [(String, Int?, Bool)] = [("MON", 100, false), ("TUE", 100, false), ("WED", 200, true),
                                                ("THU", 200, true), ("FRI", nil, false), ("SAT", 100, false),
                                                ("SUN", 100, false)]
            HStack(spacing: 4) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    VStack(spacing: 3) {
                        Text(d.0)
                            .font(.pixelify(size: 8, weight: .bold))
                            .foregroundColor(.gray)
                        Text(d.1.map { "\($0)" } ?? "–")
                            .font(.pixelify(size: 11, weight: .bold))
                            .foregroundColor(d.2 ? .orange : (d.1 == nil ? .gray : .white))
                        Text(d.2 ? "×2" : (d.1 == nil ? "miss" : "×1"))
                            .font(.pixelify(size: 8))
                            .foregroundColor(d.2 ? .orange : .gray)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white.opacity(0.1), lineWidth: 1))

            Text("100 swings a day: from the 3rd day in a row they count double, until you miss a day. Then start again. A day counts with at least one swing.")
                .font(.pixelify(size: 10))
                .foregroundColor(.gray)
        }
    }
}

private struct FormulaBox: View {
    let label: String
    let color: Color

    var body: some View {
        Text(label)
            .font(.pixelify(size: 9, weight: .bold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.15))
            .overlay(RoundedRectangle(cornerRadius: 0).stroke(color.opacity(0.5), lineWidth: 1))
    }
}

typealias CampaignPlaceholderView = CampaignView
