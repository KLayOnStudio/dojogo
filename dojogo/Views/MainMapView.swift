import SwiftUI

struct MainMapView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var gameViewModel = GameViewModel()
    @State private var showActionView = false
    @State private var showSensorPicker = false
    @State private var showSessionIntro = false
    @State private var showLeaderboard = false
    @State private var showInsights = false
    @State private var showNakama = false
    @State private var showProfile = false
    @State private var showLastSessionReport = false
    @State private var lastSessionReport: StoredSessionReport? = nil

    // Stage map state
    @State private var selectedStage: Stage? = nil
    @State private var showFreePracticeSheet = false
    @State private var showFreePracticeBubble = false
    @State private var komainuFocusStage: Stage? = nil

    // World: islands and the voyage boat (see WorldViews.swift)
    @State private var camera: WorldCamera = .home
    @State private var currentIsland: Island = .home
    @State private var isSailing = false
    /// The sailing boat's world position, facing, and voyage clock (stepped every frame).
    @State private var sailBoat: CGPoint = .zero
    @State private var sailFacingLeft = false
    @State private var sailClock: Double = 0
    /// 0 → 1: the pool of light around the north island's port (lit once landed).
    @State private var portLight: CGFloat = 0
    /// From tying the shimenawa until the boat has docked (hides the offshore bubble).
    @State private var isLanding = false
    /// The avatar on the north island (north island coordinates): steps ashore at the
    /// dock, then walks up the island to the SHORE gate.
    @State private var northAvatar: CGPoint = WorldLayout.northUpStand
    /// North island: places REVEALED once landed ("105", "forest", "campaign") show in
    /// the half-dark; the newest fade in with `newShownAmount`.
    @State private var northShown: [String] = []
    @State private var newShown: [String] = []
    @State private var newShownAmount: CGFloat = 1
    /// North island stages that are OPEN (all candles lit) are fully lit; the newest
    /// light grows in with `newNorthAmount`.
    @State private var northLit: [String] = []
    @State private var newNorthLit: [String] = []
    @State private var newNorthAmount: CGFloat = 1
    /// Where the avatar is on the north island: a place key ("101", "forest", …), "bank"
    /// (stopped at the water), or nil. Tapping the place it's at opens that stage.
    @State private var northAt: String? = "101"
    /// The path north through the forest: cleared once enough logs have been cut there.
    @State private var pathCleared = false
    /// Trees cut to stumps on the forest's left: one per 3 logs cut, up to 3.
    @State private var forestStumps = 0
    @State private var showPathNote = false
    @State private var showWreckNote = false
    @State private var shimenawaHeld = 0
    /// North island stages: candles lit and hotaru formed per stage id, and the stage entered (close up).
    @State private var litCandles: [Int: Int] = [:]
    @State private var stageHotaru: [Int: Int] = [:]
    @State private var shrineFocusStage: Stage?
    /// Bumped when the player confirms a bottle in NIMOTSU: the stage close up lights its candle.
    @State private var shrineLightRequest = 0
    @State private var boatShimenawaTaken = false
    /// A full bottle (spent) lit the kobune's lantern once; after that it sails without one.
    @State private var kobuneAwakened = false
    @State private var lanternFlare: CGFloat = 0
    /// NIMOTSU has been opened since the first full bottle (its mark goes away).
    @State private var firstBottleSeen = true
    /// The map's size, for flights started outside the GeometryReader (e.g. from NIMOTSU).
    @State private var mapSize: CGSize = .zero
    /// What NIMOTSU's bottles would light right now (shown in the bag's question).
    private enum BottleUse { case candle, lantern }
    @State private var awaitingLanding = false        // boat offshore at an island not yet landed on
    @State private var ropeProgress: Double = 0       // shimenawa flying to the pier
    @State private var ropeFlying = false
    @State private var keepsakeFlight: KeepsakeFlight?
    @State private var keepsakeProgress: Double = 0
    @State private var bagPulse = false
    @State private var landedIslands: Set<Int> = []
    @State private var hotaruHeld = 0
    @State private var showItemBag = false
    @State private var showDevMenu = false   // DEBUG: long-press NIMOTSU
    @State private var showBoatBubble = false
    @State private var stageSwings: [Int: Int] = [:]
    @State private var stageChampions: [Int: StageChampionsEntry] = [:]
    @State private var avatarPosition: CGPoint = Stage.allStages[0].mapPosition
    @State private var avatarFacingRight = true
    @State private var selectedAvatar: String = LocalStorageService.shared.getSelectedAvatar()
    #if DEBUG
    @State private var showDebugAvatarBuilder = false
    @State private var showHotaruPreview = false
    @State private var showLogPreview = false
    @State private var showLogCatchPreview = false
    #endif
    @State private var boatBob: CGFloat = 0
    @State private var boatSway: CGFloat = 0
    @State private var showAnnouncements = false
    @State private var hasUnreadAnnouncements = false
    @State private var unreadNotificationCount = 0
    @State private var showCampaign = false
    @State private var isPlayingEnterAnim = false
    @State private var enterFrameIndex = 0
    private let enterFrames = (1...3).map { "CampaignEnter400_\($0)" }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.clear
                    .onAppear { mapSize = geometry.size }
                    .onChange(of: geometry.size) { _, size in mapSize = size }
                    // A candle lit at a shrine may have opened its stage: light it on the way back
                    .onChange(of: shrineFocusStage) { _, stage in
                        if stage == nil { updateNorthLights(animated: true) }
                    }
                // World layer: sea, island maps and everything on them, under the camera.
                // The top bar and navigation below stay fixed on screen.
                ZStack {
                WorldOceanView(screen: geometry.size)
                    .frame(width: geometry.size.width * 4, height: geometry.size.height * 5)
                    .offset(y: -geometry.size.height / 2)

                // Map background image
                Image("MapVer0")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                    .ignoresSafeArea()
                    .simultaneousGesture(TapGesture().onEnded {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            selectedStage = nil
                            showFreePracticeBubble = false
                            showBoatBubble = false
                            komainuFocusStage = nil
                            avatarFacingRight.toggle()
                        }
                    })

                // The north island: the user's Tsuba island art (art/tsubashimaSprite.png,
                // 64×96, transparent sea) over the shared ocean
                // Drawn smaller than full screen (northArtScale) so the whole island shows
                // with ocean on the sides; not clipped, so its edges aren't cut.
                // Two layers from tools/split_island_waves.py: the island, and its waves,
                // which lap side to side one art pixel at a time and shimmer.
                ZStack {
                    Image("tsubashimaBase")
                        .interpolation(.none)
                        .resizable()
                        .scaledToFill()
                    TimelineView(.animation(minimumInterval: 1.0 / 8)) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        let artPx = geometry.size.height / 96
                        Image("tsubashimaWaves")
                            .interpolation(.none)
                            .resizable()
                            .scaledToFill()
                            .offset(y: -max(0, sin(t * 1.3)).rounded() * artPx)   // rise one pixel and back; never below the rest line
                            .opacity(0.7 + 0.3 * sin(t * 2.1))
                    }
                }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(WorldLayout.northArtScale,
                                 anchor: UnitPoint(x: WorldLayout.northArtAnchor.x, y: WorldLayout.northArtAnchor.y))
                    // No ignoresSafeArea: the art shares the map's frame with everything
                    // placed on it (WorldLayout.northPixel), so gates and the dock line up.
                    .offset(y: WorldLayout.northIslandOffsetY * geometry.size.height)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.15)) { showBoatBubble = false }
                    }

                // Uncharted waters stay dark, the north island included until its port is lit.
                // The layer is 4×5 screens centered on the home map and lifted half a screen,
                // so its top-left is world (-1.5, -2.5).
                WorldFogView(screen: geometry.size, origin: CGPoint(x: -1.5, y: -2.5), portLight: portLight,
                             boatLight: boatLightPoint,
                             areaLights: northLit.map { WorldLayout.world(northSpot($0), on: .north) },
                             newAreaLights: newNorthLit.map { WorldLayout.world(northSpot($0), on: .north) },
                             newAreaAmount: newNorthAmount)
                    .frame(width: geometry.size.width * 4, height: geometry.size.height * 5)
                    .offset(y: -geometry.size.height / 2)

                // Home island content (unchanged)
                ZStack {
                // Stage nodes overlaid on map
                ForEach(Stage.allStages) { stage in
                    let swings = stageSwings[stage.id] ?? 0
                    let unlocked = authViewModel.isGuest || stage.isUnlocked(stageSwings: stageSwings)
                    StageNodeView(
                        stage: stage,
                        swings: swings,
                        isUnlocked: unlocked,
                        onTap: {
                            showFreePracticeBubble = false
                            showBoatBubble = false
                            komainuFocusStage = nil
                            avatarFacingRight.toggle()
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedStage = selectedStage == stage ? nil : stage
                            }
                            withAnimation(.easeInOut(duration: 0.4)) {
                                avatarPosition = stage.mapPosition
                            }
                        },
                        // TODO: re-enable komainu on every stage once it feels
                        // less busy on the map — for now, summit gate only.
                        championsEntry: stage.id == Stage.allStages.last?.id ? stageChampions[stage.id] : nil,
                        onTapKomainu: { komainuFocusStage = stage }
                    )
                    .position(
                        x: stage.mapPosition.x * geometry.size.width,
                        y: stage.mapPosition.y * geometry.size.height
                    )
                }

                // Free practice ship
                FreePracticeShipView(
                    onTap: {
                        selectedStage = nil
                        showBoatBubble = false
                        komainuFocusStage = nil
                        avatarFacingRight.toggle()
                        withAnimation(.easeInOut(duration: 0.15)) {
                            showFreePracticeBubble.toggle()
                        }
                        withAnimation(.easeInOut(duration: 0.4)) {
                            avatarPosition = Stage.freePracticePosition
                        }
                    },
                    bobOffset: boatBob,
                    swayOffset: boatSway
                )
                .position(
                    x: Stage.freePracticePosition.x * geometry.size.width,
                    y: Stage.freePracticePosition.y * geometry.size.height
                )

                // Campaign dojo icon
                if !authViewModel.isGuest {
                    Button(action: {
                        guard !isPlayingEnterAnim else { return }
                        isPlayingEnterAnim = true
                        enterFrameIndex = 0
                        Task {
                            for i in 0..<enterFrames.count {
                                await MainActor.run { enterFrameIndex = i }
                                try? await Task.sleep(nanoseconds: 120_000_000)
                            }
                            await MainActor.run {
                                isPlayingEnterAnim = false
                                enterFrameIndex = 0
                                showCampaign = true
                            }
                        }
                    }) {
                        VStack(spacing: 4) {
                            CampaignIconView(
                                isPlayingEnterAnim: isPlayingEnterAnim,
                                enterFrameIndex: enterFrameIndex,
                                alwaysSakura: true   // memento of the first campaign
                            )

                            Text("CAMPAIGN")
                                .font(.pixelify(size: 16, weight: .bold))
                                .foregroundColor(Color(red: 0.68, green: 0.93, blue: 0.93))
                                .shadow(color: .black, radius: 2, x: 0, y: 1)
                        }
                    }
                    .position(
                        x: 0.82 * geometry.size.width,
                        y: 0.5 * geometry.size.height - 100
                    )
                    .zIndex(4)
                }

                // Player avatar
                let isAtBoat = avatarPosition == Stage.freePracticePosition
                let avatarX = avatarPosition.x * geometry.size.width + (isAtBoat ? -20 : 30)
                let avatarY = avatarPosition.y * geometry.size.height + (isAtBoat ? -30 : 0)
                let bubbleX = min(max(avatarX, 100), geometry.size.width - 100)

                AvatarView(avatarName: selectedAvatar)
                    .opacity(currentIsland == .home && !isSailing ? 1 : 0)
                    .scaleEffect(x: avatarFacingRight ? 1 : -1, y: 1)
                    .animation(.easeInOut(duration: 0.15), value: avatarFacingRight)
                    .offset(x: isAtBoat ? boatSway : 0, y: isAtBoat ? boatBob : 0)
                    .position(x: avatarX, y: avatarY)
                    .zIndex(5)

                // Speech bubble for selected stage (bottom-aligned above avatar)
                if let stage = selectedStage {
                    let swings = stageSwings[stage.id] ?? 0
                    let unlocked = authViewModel.isGuest || stage.isUnlocked(stageSwings: stageSwings)
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: .bottom) {
                            StageBubbleView(
                                stage: stage,
                                swings: swings,
                                isUnlocked: unlocked,
                                onHajime: {
                                    selectedStage = nil
                                    startStageSession(stage)
                                }
                            )
                            .fixedSize()
                        }
                        .position(x: bubbleX, y: avatarY - 36)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                        .zIndex(10)
                }

                // Free practice speech bubble (bottom-aligned above avatar)
                if showFreePracticeBubble {
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: .bottom) {
                            FreePracticeBubbleView(onHajime: {
                                showFreePracticeBubble = false
                                showFreePracticeSheet = true
                            })
                            .fixedSize()
                        }
                        .position(x: bubbleX, y: avatarY - 36)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                        .zIndex(10)
                }

                // Voyage boat bubble. First time: the lantern asks for a full bottle
                // (bottle → kobune), used from NIMOTSU. Then the shimenawa, then SET SAIL.
                if showBoatBubble && currentIsland == .home && !isSailing {
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: .bottom) {
                            BoatBubbleView(
                                mode: !kobuneAwakened
                                    ? .lightLantern(hasBottle: hotaruHeld >= HotaruEconomy.perBottle,
                                                    fill: Double(hotaruHeld % HotaruEconomy.perBottle) / Double(HotaruEconomy.perBottle))
                                    : !boatShimenawaTaken ? .collect : .sail,
                                onCollect: {
                                    collectBoatShimenawa(from: CGPoint(x: bubbleX, y: avatarY - 70), screen: geometry.size)
                                },
                                onSail: setSail,
                                onNudgeBag: nudgeBag
                            )
                            .fixedSize()
                        }
                        .position(x: bubbleX, y: avatarY - 36)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                        .zIndex(10)
                }

                // Voyage boat, moored off the north-west shore
                if currentIsland == .home && !isSailing {
                    VoyageBoatView(
                        ready: boatLit,
                        bottleFill: Double(hotaruHeld % HotaruEconomy.perBottle) / Double(HotaruEconomy.perBottle),
                        fullBottles: hotaruHeld / HotaruEconomy.perBottle,
                        showsBottle: false,
                        showsShimenawa: !boatShimenawaTaken,
                        flare: lanternFlare,
                        onTap: walkToBoat
                    )
                    .position(x: WorldLayout.homeBoat.x * geometry.size.width,
                              y: WorldLayout.homeBoat.y * geometry.size.height)
                    .zIndex(6)
                }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .allowsHitTesting(currentIsland == .home && !isSailing)

                // North island content
                northIslandContent(size: geometry.size)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .offset(y: WorldLayout.northIslandOffsetY * geometry.size.height)
                    .allowsHitTesting(currentIsland == .north && !isSailing)

                if isSailing {
                    SailingBoatView(position: sailBoat, facingLeft: sailFacingLeft, clock: sailClock,
                                    screen: geometry.size, avatarName: selectedAvatar)
                        // Same screen-sized frame as the island layers, so world positions line up
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(camera.scale)
                .offset(camera.offset(in: geometry.size))

                // Komainu focus overlay — enlarged icon + info, centered on screen
                if let komainuStage = komainuFocusStage {
                    KomainuFocusView(
                        entry: stageChampions[komainuStage.id],
                        onDismiss: { komainuFocusStage = nil }
                    )
                    .zIndex(20)
                }

                // Shrine focus overlay — a dark north island stage's candles, lit with bottles
                if let shrine = shrineFocusStage {
                    ShrineFocusView(
                        stage: shrine,
                        canLight: shrine.canLightCandles(litCandles: litCandles, swings: stageSwings, hotaru: stageHotaru),
                        previousSwings: shrine.previousNorthStage.map { stageSwings[$0.id] ?? 0 } ?? 0,
                        initialLit: litCandles[shrine.id] ?? 0,
                        hotaruHeld: hotaruHeld,
                        swingsHere: stageSwings[shrine.id] ?? 0,
                        hotaruHere: stageHotaru[shrine.id] ?? 0,
                        logsCut: LocalStorageService.shared.getLogsCut(for: hotaruUserId),
                        bagPoint: CGPoint(x: geometry.size.width / (authViewModel.isGuest ? 1 : 5) / 2,
                                          y: geometry.size.height - 40),
                        lightRequest: shrineLightRequest,
                        onNudgeBag: nudgeBag,
                        lightCandle: { lightCandle(on: shrine) },
                        onHajime: {
                            withAnimation(.easeInOut(duration: 0.2)) { shrineFocusStage = nil }
                            startStageSession(shrine)
                        },
                        onDismiss: {
                            withAnimation(.easeInOut(duration: 0.2)) { shrineFocusStage = nil }
                        }
                    )
                    .zIndex(20)
                }

                VStack(spacing: 0) {
                    // Top bar: user info + sign out
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            if let user = authViewModel.currentUser {
                                Text("Welcome, \(user.displayName)")
                                    .font(.pixelifySmall)
                                    .foregroundColor(.white)
                                    .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 2)

                                if !authViewModel.isGuest {
                                    Button(action: {
                                        showProfile = true
                                    }) {
                                        Text(user.nickname == nil ? "Set Nickname" : "View Profile")
                                            .font(.pixelify(size: 9))
                                            .foregroundColor(.yellow)
                                            .underline()
                                    }
                                }
                            }
                        }

                        Spacer()

                        if authViewModel.isGuest {
                            Button("EXIT") {
                                authViewModel.exitGuestMode()
                            }
                            .font(.pixelify(size: 12, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.red)
                            .overlay(
                                RoundedRectangle(cornerRadius: 0)
                                    .stroke(Color.white, lineWidth: 2)
                            )
                            .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 4)
                        } else {
                            Button("SIGN OUT") {
                                Task {
                                    await authViewModel.signOut()
                                }
                            }
                            .font(.pixelify(size: 12, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.yellow)
                            .overlay(
                                RoundedRectangle(cornerRadius: 0)
                                    .stroke(Color.white, lineWidth: 2)
                            )
                            .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 4)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, max(geometry.safeAreaInsets.top + 8, 20))
                    .padding(.bottom, 8)
                    .background(Color.black.opacity(0.3))
                    .opacity(shrineFocusStage == nil ? 1 : 0)
                    .allowsHitTesting(shrineFocusStage == nil)

                    Spacer()

                    // Last session report button (lower-left)
                    if !authViewModel.isGuest, lastSessionReport != nil, shrineFocusStage == nil {
                        HStack {
                            Button(action: {
                                showLastSessionReport = true
                            }) {
                                Image(systemName: "scroll.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(.yellow)
                                    .padding(8)
                                    .background(Color.black.opacity(0.6))
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .stroke(Color.yellow.opacity(0.5), lineWidth: 1)
                                    )
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                    }

                    // Navigation Bar
                    HStack(spacing: 0) {
                        // Nimotsu (item bag): bottles of hotaru, keepsakes, and the tegami (letters)
                        Button(action: {
                            hotaruHeld = LocalStorageService.shared.getHotaruCount(for: hotaruUserId)
                            if firstBottleMark {
                                LocalStorageService.shared.markFirstBottleSeen(for: hotaruUserId)
                                firstBottleSeen = true
                            }
                            showItemBag = true
                        }) {
                            VStack(spacing: 6) {
                                Image("furoshikiSprite")
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 32, height: 32)   // 32×32 art at 1 pt per px: sharp
                                    .background {
                                        if landingPromptActive || candlePromptActive || lanternPromptActive {
                                            Circle()
                                                .fill(RadialGradient(colors: [Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.55), .clear],
                                                                     center: .center, startRadius: 0, endRadius: 30))
                                                .frame(width: 60, height: 60)
                                        }
                                    }
                                    .scaleEffect(bagPulse ? 1.3 : 1)
                                    .overlay(alignment: .topLeading) {
                                        // The first full bottle is waiting inside
                                        if firstBottleMark { FirstBottleMark().offset(x: -4, y: -4) }
                                    }
                                    .overlay(alignment: .topTrailing) {
                                        // Unread letters wait inside the bag
                                        if hasUnreadAnnouncements || unreadNotificationCount > 0 {
                                            ZStack {
                                                Circle()
                                                    .fill(Color.red)
                                                    .frame(width: unreadNotificationCount > 0 ? 16 : 10,
                                                           height: unreadNotificationCount > 0 ? 16 : 10)
                                                if unreadNotificationCount > 0 {
                                                    Text("\(min(unreadNotificationCount, 9))")
                                                        .font(.pixelify(size: 8, weight: .bold))
                                                        .foregroundColor(.white)
                                                }
                                            }
                                            .offset(x: 4, y: -4)
                                        }
                                    }
                                Text("NIMOTSU")
                                    .font(.pixelify(size: 9, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(PixelButtonStyle())
                        #if DEBUG
                        // Testing only: long-press for the DEV menu (debug builds, never in TestFlight/App Store)
                        .simultaneousGesture(LongPressGesture(minimumDuration: 1.5).onEnded { _ in
                            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                            showDevMenu = true
                        })
                        .confirmationDialog("DEV", isPresented: $showDevMenu, titleVisibility: .visible) {
                            Button("Start over as a new player", role: .destructive) { resetProgressForTesting() }
                            Button("Replay the voyage (+2 bottles)") { resetWorldForTesting() }
                            Button("+1 bottle (6 hotaru)") {
                                hotaruHeld = LocalStorageService.shared.addHotaru(HotaruEconomy.perBottle, for: hotaruUserId)
                            }
                            Button("+5 logs") {
                                LocalStorageService.shared.addLogs(5, for: hotaruUserId)
                                loadWorld()
                            }
                            Button(SensorMode.sensorAvailable ? "Shinai sensor: ON (turn off)" : "Shinai sensor: OFF (turn on)") {
                                SensorMode.sensorAvailable.toggle()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Debug builds only. Progress lives on this phone; a signed-in account gets its island stage swings back from the server.")
                        }
                        #endif

                        if !authViewModel.isGuest {
                            // Insights Button
                            Button(action: {
                                showInsights = true
                            }) {
                                VStack(spacing: 6) {
                                    Image("insights")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 36, height: 36)
                                    Text("INSIGHTS")
                                        .font(.pixelify(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(PixelButtonStyle())

                            // Leaderboard Button
                            Button(action: {
                                showLeaderboard = true
                            }) {
                                VStack(spacing: 6) {
                                    Image("badgeLeague")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 36, height: 36)
                                    Text("RANKS")
                                        .font(.pixelify(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(PixelButtonStyle())

                            // Nakama Button
                            Button(action: {
                                showNakama = true
                            }) {
                                VStack(spacing: 6) {
                                    Image("nakamaIcon")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 36, height: 36)
                                    Text("NAKAMA")
                                        .font(.pixelify(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(PixelButtonStyle())

                            // Profile Button
                            Button(action: {
                                showProfile = true
                            }) {
                                VStack(spacing: 6) {
                                    Image("Profile_men")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 36, height: 36)
                                    Text("PROFILE")
                                        .font(.pixelify(size: 9, weight: .bold))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(PixelButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.85))
                    .overlay(
                        Rectangle()
                            .fill(Color.white.opacity(0.2))
                            .frame(height: 1),
                        alignment: .top
                    )
                }
                // Above a stage close up, so NIMOTSU stays at hand (the top bar hides)
                .zIndex(21)
            }
        }
        .overlay {
            if let flight = keepsakeFlight {
                FlyingKeepsakeView(progress: keepsakeProgress, sprite: flight.sprite,
                                   from: flight.from, to: flight.to, size: flight.size)
            }
        }
        .onChange(of: authViewModel.currentUser?.id) { _ in
            // World progress is saved per user; reload if the account arrives after the map
            if !isSailing { loadWorld() }
        }
        .onAppear {
            loadData()
            #if DEBUG
            runWorldDebugLaunchOptions()
            #endif
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                boatBob = -3
            }
            withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true)) {
                boatSway = 4
            }
        }
        .fullScreenCover(isPresented: $showSensorPicker) {
            SensorModePickerView(isPresented: $showSensorPicker) { mode in
                afterSensorPicked(mode)
            }
        }
        .fullScreenCover(isPresented: $showSessionIntro) {
            SessionIntroView(isPresented: $showSessionIntro) {
                launchSession()
            }
        }
        .fullScreenCover(isPresented: $showActionView, onDismiss: {
            if let userId = authViewModel.currentUser?.id {
                // Track stage progress
                if let stageId = gameViewModel.currentStageId,
                   let session = gameViewModel.currentSession,
                   session.swingCount > 0 {
                    LocalStorageService.shared.addSwingsToStage(stageId, swings: session.swingCount, for: userId)
                }
                // Reload data
                stageSwings = LocalStorageService.shared.getStageSwings(for: userId)
                hotaruHeld = LocalStorageService.shared.getHotaruCount(for: hotaruUserId)
                lastSessionReport = LocalStorageService.shared.getLastSessionReport(for: userId)
                stageHotaru = LocalStorageService.shared.getStageHotaru(for: hotaruUserId)
                updateNorthReveals(animated: true)
                updateNorthLights(animated: true)
                updateNorthPath()
                // Move avatar to current stage after progress update
                if let current = self.currentStage {
                    withAnimation(.easeInOut(duration: 0.4)) {
                        avatarPosition = current.mapPosition
                    }
                }
            }
        }) {
            ActionView(gameViewModel: gameViewModel)
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showFreePracticeSheet) {
            FreePracticeSheet(
                gameViewModel: gameViewModel,
                onStart: {
                    startFreePracticeSession()
                }
            )
            .presentationBackground(.clear)
        }
        #if DEBUG
        .fullScreenCover(isPresented: $showDebugAvatarBuilder) {
            AvatarBuilderView(initial: CustomAvatar(code: selectedAvatar) ?? .default) { selectedAvatar = $0 }
        }
        .fullScreenCover(isPresented: $showLogPreview) {
            LogCutPreviewView()
        }
        .fullScreenCover(isPresented: $showLogCatchPreview) {
            LogCatchPreviewView()
        }
        .fullScreenCover(isPresented: $showHotaruPreview) {
            HotaruPreviewView()
        }
        #endif
        .sheet(isPresented: $showItemBag) {
            ItemBagView(
                hotaruHeld: hotaruHeld,
                shimenawaHeld: shimenawaHeld,
                logsHeld: LocalStorageService.shared.getLogCount(for: hotaruUserId),
                onUseShimenawa: landingPromptActive ? {
                    showItemBag = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { useShimenawa() }
                } : nil,
                onUseBottle: candlePromptActive ? {
                    showItemBag = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { shrineLightRequest += 1 }
                } : lanternPromptActive ? {
                    showItemBag = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { lightLantern() }
                } : nil,
                bottleTarget: lanternPromptActive ? "kobuneSprite" : "candleSprite",
                bottleTargetSize: lanternPromptActive ? CGSize(width: 48, height: 32) : CGSize(width: 15, height: 35),
                unreadLetters: unreadNotificationCount,
                hasUnread: hasUnreadAnnouncements || unreadNotificationCount > 0,
                onOpenTegami: {
                    showItemBag = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showAnnouncements = true }
                }
            )
        }
        .sheet(isPresented: $showInsights) {
            InsightsView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showLeaderboard) {
            LeaderboardView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showNakama) {
            NakamaView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showProfile, onDismiss: {
            selectedAvatar = LocalStorageService.shared.getSelectedAvatar()
        }) {
            ProfileView()
                .environmentObject(authViewModel)
        }
        .sheet(isPresented: $showCampaign) {
            CampaignPlaceholderView()
        }
        .sheet(isPresented: $showLastSessionReport) {
            if let report = lastSessionReport {
                SavedReportView(report: report)
            }
        }
        .sheet(isPresented: $showAnnouncements, onDismiss: {
            hasUnreadAnnouncements = false
            unreadNotificationCount = 0
        }) {
            InboxView(onOpenCampaign: {
                showAnnouncements = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    showCampaign = true
                }
            })
        }
    }

    /// The first incomplete unlocked stage (or last stage if all completed)
    private var currentStage: Stage? {
        Stage.allStages.first { stage in
            let unlocked = authViewModel.isGuest || stage.isUnlocked(stageSwings: stageSwings)
            let swings = stageSwings[stage.id] ?? 0
            return unlocked && !stage.isCompleted(swings: swings)
        } ?? Stage.allStages.last
    }

    // MARK: - Actions

    private func loadData() {
        if let userId = authViewModel.currentUser?.id {
            if !authViewModel.isGuest {
                logSessionStart(userId: userId)
                lastSessionReport = LocalStorageService.shared.getLastSessionReport(for: userId)
            }
            stageSwings = LocalStorageService.shared.getStageSwings(for: userId)
        }
        loadWorld()
        if let current = currentStage {
            avatarPosition = current.mapPosition
        }
        Task {
            await syncStageProgressFromServer()
            await checkAnnouncements()
            await fetchStageChampions()
        }
    }

    // MARK: - World

    /// Hotaru and island progress are saved under "guest" when there's no user id (see ActionView).
    private var hotaruUserId: String { authViewModel.currentUser?.id ?? "guest" }

    private func loadWorld() {
        let store = LocalStorageService.shared
        hotaruHeld = store.getHotaruCount(for: hotaruUserId)
        shimenawaHeld = store.getShimenawaHeld(for: hotaruUserId)
        boatShimenawaTaken = store.hasTakenBoatShimenawa(for: hotaruUserId)
        // Repair saves from before landing was atomic: the boat's shimenawa (the only
        // one so far) was taken and is gone, so it was tied at the north island's pier.
        if boatShimenawaTaken && shimenawaHeld == 0
            && !store.getLandedIslands(for: hotaruUserId).contains(Island.north.rawValue) {
            store.markLanded(Island.north.rawValue, for: hotaruUserId)
        }
        landedIslands = store.getLandedIslands(for: hotaruUserId)
        // Anyone who has already sailed north woke the boat back then
        if !landedIslands.isEmpty || store.getCurrentIsland(for: hotaruUserId) == Island.north.rawValue {
            store.awakenKobune(for: hotaruUserId)
        }
        kobuneAwakened = store.isKobuneAwakened(for: hotaruUserId)
        // Players who already used a bottle don't need the first-bottle mark
        if kobuneAwakened { store.markFirstBottleSeen(for: hotaruUserId) }
        firstBottleSeen = store.hasSeenFirstBottle(for: hotaruUserId)
        litCandles = store.getLitCandles(for: hotaruUserId)
        stageHotaru = store.getStageHotaru(for: hotaruUserId)
        currentIsland = Island(rawValue: store.getCurrentIsland(for: hotaruUserId)) ?? .home
        awaitingLanding = currentIsland == .north && !landedIslands.contains(Island.north.rawValue)
        portLight = landedIslands.contains(Island.north.rawValue) ? 1 : 0
        pathCleared = store.getLogsCut(for: hotaruUserId) >= WorldLayout.northPathCost
        forestStumps = Self.stumps(forLogsCut: store.getLogsCut(for: hotaruUserId))
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-clearPath") { pathCleared = true; forestStumps = 2 }   // see the cleared way
        #endif
        camera = .at(currentIsland)
        updateNorthReveals(animated: false)
        updateNorthLights(animated: false)
    }

    // MARK: - North island: areas revealed by clearing stages

    /// Every place shows once landed (the volcano, the forest, the campaign).
    private func northRevealed() -> [String] {
        func cleared(_ id: Int) -> Bool {
            guard let stage = Stage.northIslandStages.first(where: { $0.id == id }) else { return false }
            return stage.goalsMet(swings: stageSwings[id] ?? 0, hotaru: stageHotaru[id] ?? 0)
        }
        guard landedIslands.contains(Island.north.rawValue) else { return [] }
        #if DEBUG
        // -revealNorth: show every gate and the forest (for checking the layout)
        if ProcessInfo.processInfo.arguments.contains("-revealNorth") { return ["105", "forest", "campaign"] }
        #endif
        // Every place on the island shows once landed (dim until open); the way to the
        // east side is the bridge, not clearing stages
        _ = cleared
        return ["105", "forest", "campaign", "103"]
    }

    /// North island coordinates of a revealed area.
    private func northSpot(_ key: String) -> CGPoint {
        if key == "forest" { return WorldLayout.northForest }
        if key == "campaign" { return WorldLayout.northCampaign }
        return Stage.northIslandStages.first { String($0.id) == key }?.mapPosition ?? WorldLayout.northPortLight
    }

    /// 0…1: how visible a north stage (or the forest) is. SHORE shows with the port light.
    private func northVisibility(_ key: String) -> Double {
        if key == String(WorldLayout.northDockStageId) { return Double(portLight) }
        if newShown.contains(key) { return Double(newShownAmount) }
        return northShown.contains(key) ? 1 : 0
    }

    /// Show newly revealed places: fading in when it just happened (back from a
    /// session), straight away when loading.
    private func updateNorthReveals(animated: Bool) {
        let keys = northRevealed()
        let fresh = keys.filter { !northShown.contains($0) && !newShown.contains($0) }
        guard animated, !fresh.isEmpty else {
            northShown = keys
            newShown = []
            newShownAmount = 1
            return
        }
        northShown = keys.filter { !fresh.contains($0) }
        newShown = fresh
        newShownAmount = 0
        withAnimation(.easeOut(duration: 1.8).delay(0.6)) { newShownAmount = 1 }
    }

    /// Open stages (all candles lit) on the north island, by id.
    private func northOpen() -> [String] {
        guard landedIslands.contains(Island.north.rawValue) else { return [] }
        let visible = [String(WorldLayout.northDockStageId)] + northRevealed()
        #if DEBUG
        // -openNorth: every visible stage counts as open (for checking the lights)
        if ProcessInfo.processInfo.arguments.contains("-openNorth") {
            return visible.filter { $0 != "forest" }
        }
        #endif
        // The forest needs no candles: open as soon as it's visible
        return Stage.northIslandStages
            .filter { visible.contains(String($0.id)) && $0.isLit(litCandles: litCandles) }
            .map { String($0.id) } + visible.filter { $0 == "forest" || $0 == "campaign" }   // always open
    }

    /// Light up newly opened stages: the light grows in (merging with any lit area
    /// nearby) when it just happened, straight away when loading.
    private func updateNorthLights(animated: Bool) {
        let keys = northOpen()
        let fresh = keys.filter { !northLit.contains($0) && !newNorthLit.contains($0) }
        guard animated, !fresh.isEmpty else {
            northLit = keys
            newNorthLit = []
            newNorthAmount = 1
            return
        }
        northLit = keys.filter { !fresh.contains($0) }
        newNorthLit = fresh
        newNorthAmount = 0
        withAnimation(.easeInOut(duration: 1.6).delay(0.4)) { newNorthAmount = 1 }
    }

    #if DEBUG
    /// Testing only (debug builds): back home, the shimenawa back on the boat, the
    /// north island not landed, the kobune dark again, and two full bottles, so the whole voyage
    /// and landing can be replayed.
    private func resetProgressForTesting() {
        guard !isSailing else { return }
        LocalStorageService.shared.resetProgressForTesting(for: hotaruUserId)
        if let uid = authViewModel.currentUser?.id, uid != hotaruUserId {
            LocalStorageService.shared.resetProgressForTesting(for: uid)
        }
        stageSwings = authViewModel.currentUser.map { LocalStorageService.shared.getStageSwings(for: $0.id) } ?? [:]
        hotaruHeld = 0
        showBoatBubble = false
        loadWorld()
        avatarPosition = currentStage?.mapPosition ?? avatarPosition
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    private func resetWorldForTesting() {
        guard !isSailing else { return }
        LocalStorageService.shared.resetWorldForTesting(for: hotaruUserId)
        // Two bottles: one for the kobune's lantern, one for SHORE's candle
        let held = LocalStorageService.shared.getHotaruCount(for: hotaruUserId)
        if held < 2 * HotaruEconomy.perBottle {
            LocalStorageService.shared.addHotaru(2 * HotaruEconomy.perBottle - held, for: hotaruUserId)
        }
        showBoatBubble = false
        loadWorld()
        avatarPosition = currentStage?.mapPosition ?? avatarPosition
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }

    /// Simulator/device testing of the voyage, from launch arguments:
    ///   -worldDebug  grant a full bottle, take the boat's shimenawa, light the kobune
    ///   -autoLantern walk to the dark kobune and light it with a bottle from NIMOTSU
    ///   -autoSail    set sail 2 s after the map appears
    ///   -autoLand    tie the shimenawa as soon as the boat stops at the mist
    ///   -autoReturn  (with -autoLand) sail home again 4 s after landing
    ///   -autoShrine  (with -autoLand) enter SHORE 4 s after landing
    ///   -revealNorth show every north gate and the forest, as if cleared
    ///   -openNorth   treat every visible north stage as open (its candles lit)
    ///   -clearPath   the forest path north is cleared (as if 10 logs were cut)
    ///   -autoBag     (with -autoShrine) then open NIMOTSU (add -autoAskBottle for the bottle question)
    private func runWorldDebugLaunchOptions() {
        let args = ProcessInfo.processInfo.arguments
        let store = LocalStorageService.shared
        // -customAvatar: wear a sample custom avatar; -avatarBuilder: open the builder
        if args.contains("-customAvatar") {
            selectedAvatar = "c1:020102010202040103"
        }
        if args.contains("-logCatchPreview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showLogCatchPreview = true }
        }
        if args.contains("-logPreview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showLogPreview = true }
        }
        if args.contains("-hotaruPreview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showHotaruPreview = true }
        }
        if args.contains("-avatarBuilder") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showDebugAvatarBuilder = true }
        }
        if args.contains("-worldDebug") {
            if store.getHotaruCount(for: hotaruUserId) < HotaruEconomy.perBottle {
                store.addHotaru(HotaruEconomy.perBottle, for: hotaruUserId)
            }
            store.takeBoatShimenawa(for: hotaruUserId)
            // The lantern is lit already, unless -autoLantern is here to show it
            if !args.contains("-autoLantern") { store.awakenKobune(for: hotaruUserId) }
            loadWorld()
        }
        if args.contains("-autoLantern") {
            // Walk to the dark kobune, then light its lantern as if confirmed in NIMOTSU
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { walkToBoat() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { lightLantern() }
        }
        if args.contains("-autoSail") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { setSail() }
        }
        if args.contains("-autoLand") {
            Task { @MainActor in
                while !(awaitingLanding && !isSailing) { try? await Task.sleep(nanoseconds: 200_000_000) }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                useShimenawa()
                if args.contains("-autoShrine") {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    shrineFocusStage = Stage.northIslandStages.first
                    if args.contains("-autoBag") {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        showItemBag = true
                    }
                }
                if args.contains("-autoReturn") {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    setSail()
                }
            }
        }
    }
    #endif

    /// Where the kobune's lantern lights the fog: the sailing boat, or the boat
    /// waiting at the north dock for the shimenawa (the port isn't lit yet).
    /// Moored at a lit island, the island's own light is enough.
    private var boatLightPoint: CGPoint? {
        if isSailing { return sailBoat }
        if currentIsland == .north && awaitingLanding {
            return WorldLayout.world(WorldLayout.northBoat, on: .north)
        }
        return nil
    }

    /// Offshore at an island with a shimenawa in the bag: the bag and bubble invite using it.
    private var landingPromptActive: Bool {
        awaitingLanding && shimenawaHeld > 0 && currentIsland == .north && !isSailing
    }

    /// Take the shimenawa off the boat: it flies into the NIMOTSU icon.
    private func collectBoatShimenawa(from start: CGPoint, screen: CGSize) {
        LocalStorageService.shared.takeBoatShimenawa(for: hotaruUserId)
        boatShimenawaTaken = true
        shimenawaHeld = LocalStorageService.shared.getShimenawaHeld(for: hotaruUserId)

        let navItems: CGFloat = authViewModel.isGuest ? 1 : 5   // NIMOTSU is first; TEGAMI lives inside it
        let bag = CGPoint(x: screen.width / navItems / 2, y: screen.height - 40)
        keepsakeProgress = 0
        keepsakeFlight = KeepsakeFlight(sprite: "shimenawaSprite", from: start, to: bag)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeIn(duration: 0.8)) { keepsakeProgress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            keepsakeFlight = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { bagPulse = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bagPulse = false }
            }
        }
    }

    /// In a dark stage with a full bottle to spend: NIMOTSU glows, and its bottles can light the candle.
    private var candlePromptActive: Bool {
        guard let stage = shrineFocusStage else { return false }
        return stage.canLightCandles(litCandles: litCandles, swings: stageSwings, hotaru: stageHotaru)
            && hotaruHeld >= HotaruEconomy.perBottle
    }

    /// Points the player to NIMOTSU (where the bottles are).
    private func nudgeBag() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { bagPulse = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bagPulse = false }
        }
    }

    /// Spend one bottle on the next candle of a north island shrine; called as each bottle lands.
    private func lightCandle(on stage: Stage) -> Bool {
        let store = LocalStorageService.shared
        guard store.lightCandle(stageId: stage.id, required: stage.candlesRequired, for: hotaruUserId) else { return false }
        litCandles = store.getLitCandles(for: hotaruUserId)
        hotaruHeld = store.getHotaruCount(for: hotaruUserId)
        return true
    }

    /// Hang the shimenawa between the two rocks at the dock: the mist there clears,
    /// a small pool of light opens around the port (the rest of the island stays
    /// dark), and the avatar steps off the boat onto the dock.
    private func useShimenawa() {
        guard awaitingLanding else { return }
        // Saved before the animation plays, so leaving mid-flight can't lose the landing
        guard LocalStorageService.shared.landWithShimenawa(on: Island.north.rawValue, for: hotaruUserId) else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        shimenawaHeld = LocalStorageService.shared.getShimenawaHeld(for: hotaruUserId)
        isLanding = true
        ropeProgress = 0
        ropeFlying = true
        withAnimation(.easeInOut(duration: 0.9)) { ropeProgress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            ropeFlying = false
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) {
                landedIslands = LocalStorageService.shared.getLandedIslands(for: hotaruUserId)
            }
            updateNorthReveals(animated: true)
            updateNorthLights(animated: true)
            withAnimation(.easeOut(duration: 1.2)) { portLight = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                // Step ashore, then walk up the island
                northAvatar = WorldLayout.northDockStand
                withAnimation(.easeInOut(duration: 0.6)) { awaitingLanding = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { isLanding = false }
                walkUpNorthIsland(after: 0.7)
            }
        }
    }

    /// The avatar walks from the dock up to the SHORE gate.
    private func walkUpNorthIsland(after delay: Double) {
        northAt = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            withAnimation(.easeInOut(duration: 1.2)) { northAvatar = WorldLayout.northUpStand }
            northAt = "101"
        }
    }

    /// North island places: the first tap walks the avatar there, a tap on the place it's
    /// at opens it. Past the forest (north-west gate, volcano, east gate) the way is shut
    /// until the path is cleared: the avatar stops at the forest and a note says how many
    /// logs are still needed.
    private func tapNorth(_ key: String) {
        showBoatBubble = false
        let pastForest = key == "105" || key == "103"   // the volcano and the east gate: past the forest
        if pastForest && !pathCleared {
            walkNorth(to: WorldLayout.northStands["forest"] ?? northAvatar, at: "forest")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                withAnimation(.easeInOut(duration: 0.2)) { showPathNote = true }
            }
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        if northAt == key {
            if key == "campaign" {
                guard !authViewModel.isGuest else { return }
                showCampaign = true
                return
            }
            let stage = key == "forest" ? Stage.forest : Stage.northIslandStages.first { String($0.id) == key }
            if let stage { withAnimation(.easeInOut(duration: 0.2)) { shrineFocusStage = stage } }
            return
        }
        if let stand = WorldLayout.northStands[key] { walkNorth(to: stand, at: key) }
    }

    private func walkNorth(to point: CGPoint, at key: String) {
        withAnimation(.easeInOut(duration: 0.2)) { showPathNote = false }
        let d = hypot(point.x - northAvatar.x, point.y - northAvatar.y)
        withAnimation(.easeInOut(duration: 0.4 + Double(d) * 2)) { northAvatar = point }
        northAt = key
    }

    /// A path through the middle of the forest (user, 2026-12-09): the bottom-middle tree
    /// falls at half the goal, the top-middle one when the way opens. Not the whole forest.
    static func stumps(forLogsCut cut: Int) -> Int {
        cut >= WorldLayout.northPathCost ? 2 : (cut >= WorldLayout.northPathCost / 2 ? 1 : 0)
    }

    /// After a forest session: trees fall to stumps as logs are cut; at northPathCost the
    /// way north is open.
    private func updateNorthPath() {
        let cut = LocalStorageService.shared.getLogsCut(for: hotaruUserId)
        let stumps = Self.stumps(forLogsCut: cut)
        let cleared = cut >= WorldLayout.northPathCost
        guard stumps != forestStumps || cleared != pathCleared else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            UINotificationFeedbackGenerator().notificationOccurred(cleared && !pathCleared ? .success : .warning)
            withAnimation(.easeInOut(duration: 1.2)) { forestStumps = stumps }
            pathCleared = cleared
        }
    }

    /// Once its lantern has been lit with a bottle, the kobune glows (and the
    /// shimenawa on deck with it) whenever the avatar is at the boat.
    private var boatLit: Bool {
        currentIsland == .home && avatarPosition == WorldLayout.homeDock && kobuneAwakened
    }

    /// The first full bottle ever: a lime mark on NIMOTSU until the bag is opened.
    private var firstBottleMark: Bool {
        !firstBottleSeen && hotaruHeld >= HotaruEconomy.perBottle
    }

    /// At the dark kobune with a full bottle: NIMOTSU glows, and its bottles can light the lantern.
    private var lanternPromptActive: Bool {
        currentIsland == .home && !isSailing && !kobuneAwakened
            && avatarPosition == WorldLayout.homeDock && hotaruHeld >= HotaruEconomy.perBottle
    }

    /// A bottle leaves the NIMOTSU icon, slides to the kobune's lantern and lights it
    /// (the bottle is spent). The boat wakes for good; the shimenawa on deck starts to glow.
    private func lightLantern() {
        guard lanternPromptActive, mapSize != .zero else { return }
        guard LocalStorageService.shared.lightKobuneLantern(for: hotaruUserId) else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            return
        }
        hotaruHeld = LocalStorageService.shared.getHotaruCount(for: hotaruUserId)
        let navItems: CGFloat = authViewModel.isGuest ? 1 : 5
        let bag = CGPoint(x: mapSize.width / navItems / 2, y: mapSize.height - 40)
        let boat = CGPoint(x: WorldLayout.homeBoat.x * mapSize.width, y: WorldLayout.homeBoat.y * mapSize.height)
        let l = KobuneArt.offset(ofPixel: KobuneArt.lantern)
        let lantern = CGPoint(x: boat.x + l.width, y: boat.y + l.height)

        keepsakeProgress = 0
        keepsakeFlight = KeepsakeFlight(sprite: "bottleSprite", from: bag, to: lantern, size: BottleIcon.size)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.easeInOut(duration: 0.9)) { keepsakeProgress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            keepsakeFlight = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            lanternFlare = 1
            withAnimation(.easeOut(duration: 0.3)) { kobuneAwakened = true }
            withAnimation(.easeOut(duration: 1.2)) { lanternFlare = 0 }
            // The bubble moves on to the shimenawa (or SET SAIL)
            withAnimation(.easeInOut(duration: 0.15)) { showBoatBubble = true }
        }
    }

    /// Walk the avatar to the boat; on arrival the lantern lights (with a full
    /// bottle) and the bubble offers SET SAIL — or shows the bottle still filling.
    private func walkToBoat() {
        selectedStage = nil
        showFreePracticeBubble = false
        komainuFocusStage = nil
        let alreadyThere = avatarPosition == WorldLayout.homeDock
        withAnimation(.easeInOut(duration: 0.4)) { avatarPosition = WorldLayout.homeDock }
        DispatchQueue.main.asyncAfter(deadline: .now() + (alreadyThere ? 0 : 0.4)) {
            if boatLit { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            withAnimation(.easeInOut(duration: 0.15)) { showBoatBubble.toggle() }
        }
    }

    /// The voyage, in legs. Northbound: the boat rounds the shore to the top center of
    /// the screen, the camera zooms out, then the boat sails slowly north while the
    /// screen pans with it, ending near the north island's south port, then glides
    /// in to the dock as the camera zooms in. An island not yet landed on waits
    /// there, dark, until a shimenawa is hung between the dock's rocks.
    /// Homebound runs the same way in reverse.
    private func setSail() {
        guard !isSailing else { return }
        let from = currentIsland
        let to: Island = from == .home ? .north : .home
        selectedStage = nil
        showFreePracticeBubble = false
        showBoatBubble = false
        komainuFocusStage = nil
        let needsLanding = to == .north && !landedIslands.contains(Island.north.rawValue)
        let offshore = WorldLayout.world(WorldLayout.northOffshore, on: .north)
        let northPier = WorldLayout.world(WorldLayout.northBoat, on: .north)
        let homeBoat = WorldLayout.world(WorldLayout.homeBoat, on: .home)
        let top = WorldLayout.homeSailTop, bend = WorldLayout.homeSailBend
        let bottom = WorldLayout.northSailBottom
        let scale = WorldCamera.voyageScale

        sailBoat = from == .home ? homeBoat : northPier
        sailClock = 0
        isSailing = true

        Task { @MainActor in
            if from == .home {
                // 1. Round the shore to the top center of the screen, then zoom out
                let raised = WorldCamera.pinning(top, atScreenY: 0.24, scale: 1)
                await sailLeg(1.6, boat: { SailingBoatView.curve(homeBoat, bend, top, $0) },
                              camera: { t, _ in WorldCamera.home.interpolated(to: raised, t) })
                await sailLeg(1.0, boat: { _ in top },
                              camera: { t, _ in .pinning(top, atScreenY: 0.24, scale: 1 + (scale - 1) * t) })
                // 2. Sail slowly north as the screen pans along, ending near the south port
                let wide = WorldCamera.pinning(top, atScreenY: 0.24, scale: scale)
                await sailLeg(4.0, boat: { SailingBoatView.curve(top, CGPoint(x: 0.6, y: -0.2), offshore, $0) },
                              camera: { t, _ in wide.interpolated(to: .northArrival, t) })
                // Glide in to the dock as the island fills the screen
                await sailLeg(1.4, boat: { SailingBoatView.curve(offshore, CGPoint(x: offshore.x, y: (offshore.y + northPier.y) / 2), northPier, $0) },
                              camera: { t, _ in WorldCamera.northArrival.interpolated(to: .north, t) })
            } else {
                // Mirror image: pull out below the pier, zoom out, sail south, round into home
                let start = sailBoat, startCam = camera
                let lowered = WorldCamera.pinning(bottom, atScreenY: 0.85, scale: startCam.scale)
                await sailLeg(1.6, boat: { SailingBoatView.curve(start, CGPoint(x: start.x, y: bottom.y), bottom, $0) },
                              camera: { t, _ in startCam.interpolated(to: lowered, t) })
                await sailLeg(1.0, boat: { _ in bottom },
                              camera: { t, _ in .pinning(bottom, atScreenY: 0.85,
                                                         scale: startCam.scale + (scale - startCam.scale) * t) })
                let wide = WorldCamera.pinning(bottom, atScreenY: 0.85, scale: scale)
                await sailLeg(4.0, boat: { SailingBoatView.curve(bottom, CGPoint(x: 0.4, y: -0.2), top, $0) },
                              camera: { t, _ in wide.interpolated(to: .homeArrival, t) })
                await sailLeg(1.6, boat: { SailingBoatView.curve(top, bend, homeBoat, $0) },
                              camera: { t, _ in WorldCamera.homeArrival.interpolated(to: .home, t) })
            }

            currentIsland = to
            awaitingLanding = needsLanding
            if to == .home { avatarPosition = WorldLayout.homeDock }
            if to == .north && !needsLanding {
                // Already landed here: step ashore and walk up the island
                northAvatar = WorldLayout.northDockStand
                walkUpNorthIsland(after: 0.3)
            }
            LocalStorageService.shared.setCurrentIsland(to.rawValue, for: hotaruUserId)
            isSailing = false

            if needsLanding {
                // Docked but not landed: the bag holds the way in (or shows it's missing)
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                if shimenawaHeld > 0 {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { bagPulse = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { bagPulse = false }
                    }
                }
            }
        }
    }

    /// One leg of a voyage: steps the boat and the camera together every frame
    /// for `duration` seconds, with ease-in-out. `boat` maps 0…1 to a world point;
    /// `camera` gets 0…1 and the boat's current point.
    @MainActor
    private func sailLeg(_ duration: Double,
                         boat: (CGFloat) -> CGPoint,
                         camera cameraAt: (CGFloat, CGPoint) -> WorldCamera) async {
        let began = Date()
        let clockAtStart = sailClock
        while true {
            let elapsed = Date().timeIntervalSince(began)
            let t = CGFloat(min(elapsed / duration, 1))
            let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            let p = boat(eased)
            let dx = p.x - sailBoat.x
            if abs(dx) > 0.0005 { sailFacingLeft = dx < 0 }
            sailBoat = p
            sailClock = clockAtStart + elapsed
            camera = cameraAt(eased, p)
            if t >= 1 { break }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
    }

    @ViewBuilder
    private func northIslandContent(size: CGSize) -> some View {
        let rocks = CGPoint(x: WorldLayout.northDockRocks.x * size.width, y: WorldLayout.northDockRocks.y * size.height)
        let ropeMid = CGPoint(x: rocks.x + DockRocksArt.ropeOffset.width, y: rocks.y + DockRocksArt.ropeOffset.height)
        let landed = landedIslands.contains(Island.north.rawValue)
        let moored = CGPoint(x: WorldLayout.northBoat.x * size.width, y: WorldLayout.northBoat.y * size.height)

        ZStack {
            // Gates are drawn above the fog, so only show the ones in light: SHORE once the
            // port is lit; the others stay hidden until their areas are lit (coming next).
            // Tapping a gate enters the stage, close up (ShrineFocusView): its candles while
            // dark, its scroll and HAJIME once lit.
            ForEach(Stage.northIslandStages.filter { $0.id != 105 }) { stage in
                let inLight = stage.id == WorldLayout.northDockStageId
                let swings = stageSwings[stage.id] ?? 0
                let hotaru = stageHotaru[stage.id] ?? 0
                let hotaruGoal = stage.goals.compactMap { goal -> Int? in
                    if case .hotaru(let n) = goal { return n } else { return nil }
                }.first
                StageNodeView(stage: stage, swings: swings, isUnlocked: stage.isLit(litCandles: litCandles),
                              litCandles: litCandles[stage.id] ?? 0,
                              canLight: stage.canLightCandles(litCandles: litCandles, swings: stageSwings, hotaru: stageHotaru),
                              goalProgress: stage.goalProgress(swings: swings, hotaru: hotaru),
                              progressText: hotaruGoal.map { "\(min(hotaru, $0))/\($0)" },
                              onTap: { tapNorth(String(stage.id)) })
                    .position(x: stage.mapPosition.x * size.width, y: stage.mapPosition.y * size.height)
                    .opacity(northVisibility(String(stage.id)))
                    .allowsHitTesting(northVisibility(String(stage.id)) > 0)
            }

            // The forest on the south-west: the log stage's place (placeholder until it's built)
            // Rocks east of SHORE close the south shore (placeholder art)
            if landed {
                RockPilePlaceholderView(px: 4)
                    .position(x: WorldLayout.northRockPile.x * size.width, y: WorldLayout.northRockPile.y * size.height)
                    .opacity(Double(portLight))
            }

            // The volcano on the north rim: a stage (placeholder art)
            Button(action: { tapNorth("105") }) {
                VolcanoPlaceholderView(px: 5)
                    .contentShape(Rectangle())   // the whole volcano is tappable
            }
            .buttonStyle(.plain)
            .position(x: WorldLayout.northVolcano.x * size.width, y: WorldLayout.northVolcano.y * size.height)
            .opacity(northVisibility("105"))
            .allowsHitTesting(northVisibility("105") > 0)

            // The campaign on the middle-west (the snowman in winter), reachable from SHORE
            if !authViewModel.isGuest {
                Button(action: { tapNorth("campaign") }) {
                    CampaignIconView(isPlayingEnterAnim: false, enterFrameIndex: 0, size: 72)
                }
                .buttonStyle(.plain)
                .position(x: WorldLayout.northCampaign.x * size.width, y: WorldLayout.northCampaign.y * size.height)
                .opacity(northVisibility("campaign"))
                .allowsHitTesting(northVisibility("campaign") > 0)
            }

            // A broken boat off the north-east shore (placeholder): a hint of what logs are for
            if landed {
                Button(action: { withAnimation(.easeInOut(duration: 0.2)) { showWreckNote.toggle() } }) {
                    BrokenBoatPlaceholderView(px: 4)
                }
                .buttonStyle(.plain)
                .position(x: WorldLayout.northWreck.x * size.width, y: WorldLayout.northWreck.y * size.height)
                .opacity(Double(portLight))
                .overlay {
                    if showWreckNote {
                        Text("A broken boat. With enough wood,\nit might sail again.")
                            .font(.pixelify(size: 11, weight: .bold))
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                            .padding(10)
                            .background(Color.black.opacity(0.85))
                            .overlay(Rectangle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                            .position(x: WorldLayout.northWreck.x * size.width - 70,
                                      y: WorldLayout.northWreck.y * size.height - 50)
                            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { showWreckNote = false } }
                            .transition(.opacity)
                    }
                }
            }

            ForestPlaceholderView(stumps: forestStumps, onTap: { tapNorth("forest") })
            .position(x: WorldLayout.northForest.x * size.width, y: WorldLayout.northForest.y * size.height)
            .opacity(northVisibility("forest"))
            .allowsHitTesting(northVisibility("forest") > 0)

            // The note at the forest while the way north is shut
            if showPathNote && !pathCleared {
                let cut = LocalStorageService.shared.getLogsCut(for: hotaruUserId)
                VStack(spacing: 6) {
                    Text("THE FOREST BLOCKS THE WAY")
                        .font(.pixelify(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    HStack(spacing: 6) {
                        Image("logSprite").interpolation(.none).resizable().frame(width: 24, height: 24)
                        Text("\(min(cut, WorldLayout.northPathCost)) / \(WorldLayout.northPathCost)")
                            .font(.pixelify(size: 14, weight: .bold))
                            .foregroundColor(Color(red: 0.86, green: 0.66, blue: 0.42))
                    }
                    Text("Cut logs in the forest to clear the way")
                        .font(.pixelify(size: 10))
                        .foregroundColor(.white.opacity(0.7))
                }
                .padding(12)
                .frame(width: 210)
                .background(Color.black.opacity(0.88))
                .overlay(Rectangle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                .position(x: WorldLayout.northForest.x * size.width, y: WorldLayout.northForest.y * size.height - 90)
                .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { showPathNote = false } }
                .transition(.opacity)
                .zIndex(5)
            }

            // The two rocks at the dock; once the shimenawa hangs between them,
            // this island is open to you. Dim in the dark until the port is lit.
            ZStack {
                Image("dockRocks")
                    .interpolation(.none)
                    .resizable()
                if landed {
                    Image("dockRocksShimenawa")
                        .interpolation(.none)
                        .resizable()
                        .transition(.opacity)
                }
            }
            .frame(width: DockRocksArt.size.width, height: DockRocksArt.size.height)
            .brightness(-0.3 * (1 - Double(portLight)))
            .position(rocks)

            // Mist across the dock: you can't step ashore until the shimenawa is hung
            if awaitingLanding {
                MistBarrierView()
                    .frame(width: size.width * 0.7, height: size.height * 0.07)
                    .position(ropeMid)
                    .transition(.opacity)
            }

            if ropeFlying {
                FlyingKeepsakeView(progress: ropeProgress, sprite: "shimenawaSprite",
                                   from: moored, to: ropeMid, size: ItemArt.slotSize)
            }

            if currentIsland == .north && !isSailing {
                if !awaitingLanding {
                    AvatarView(avatarName: selectedAvatar)
                        .position(x: northAvatar.x * size.width, y: northAvatar.y * size.height)
                        .transition(.opacity)
                }

                VoyageBoatView(ready: showBoatBubble || awaitingLanding, bottleFill: 0, fullBottles: 0,
                               flipped: true, showsBottle: false,
                               rider: awaitingLanding ? selectedAvatar : nil,   // still aboard until landed
                               onTap: { withAnimation(.easeInOut(duration: 0.15)) { showBoatBubble.toggle() } })
                    .position(moored)

                // Not landed yet: hang the shimenawa (or see it's missing). Landed: sail home.
                if (awaitingLanding || showBoatBubble) && !isLanding {
                    let anchor = awaitingLanding ? CGPoint(x: moored.x, y: moored.y - 34)
                                                 : CGPoint(x: moored.x + 34, y: moored.y - 82)
                    Color.clear
                        .frame(width: 0, height: 0)
                        .overlay(alignment: .bottom) {
                            BoatBubbleView(
                                mode: awaitingLanding ? .land(hasShimenawa: shimenawaHeld > 0) : .sail,
                                onSail: setSail,
                                onLand: useShimenawa
                            )
                            .fixedSize()
                            // Normal size even while the camera is zoomed out
                            .scaleEffect(1 / camera.scale, anchor: .bottom)
                        }
                        .position(anchor)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
        }
    }

    private func fetchStageChampions() async {
        guard !authViewModel.isGuest else { return }
        do {
            let champions = try await APIService.shared.getStageChampions()
            await MainActor.run {
                stageChampions = champions
            }
        } catch {
            print("Failed to fetch stage champions: \(error)")
        }
    }

    private func syncStageProgressFromServer() async {
        guard !authViewModel.isGuest,
              let userId = authViewModel.currentUser?.id else { return }
        do {
            let serverSwings = try await APIService.shared.getStageProgress()
            await MainActor.run {
                for (stageId, serverCount) in serverSwings {
                    let localCount = stageSwings[stageId] ?? 0
                    if serverCount > localCount {
                        stageSwings[stageId] = serverCount
                        LocalStorageService.shared.addSwingsToStage(stageId, swings: serverCount - localCount, for: userId)
                    }
                }
            }
        } catch {
            print("Failed to sync stage progress: \(error)")
        }
    }

    private func checkAnnouncements() async {
        do {
            let items = try await APIService.shared.getAnnouncements()
            if let newest = items.first {
                let lastSeen = LocalStorageService.shared.getLastSeenAnnouncementId()
                if newest.id > lastSeen {
                    await MainActor.run { hasUnreadAnnouncements = true }
                }
            }
        } catch {
            print("Failed to check announcements: \(error)")
        }
        guard !authViewModel.isGuest else { return }
        do {
            let result = try await APIService.shared.getNotifications()
            if result.unreadCount > 0 {
                await MainActor.run { unreadNotificationCount = result.unreadCount }
            }
        } catch {
            print("Failed to check notifications: \(error)")
        }
    }

    private func startStageSession(_ stage: Stage) {
        gameViewModel.configureForStage(stage)
        showSensorPicker = true
    }

    private func startFreePracticeSession() {
        showSensorPicker = true
    }

    private func afterSensorPicked(_ mode: SensorMode) {
        gameViewModel.sensorMode = mode
        if LocalStorageService.shared.hasSeenSessionIntro() {
            launchSession()
        } else {
            showSessionIntro = true
        }
    }

    private func launchSession() {
        guard let userId = authViewModel.currentUser?.id else { return }
        gameViewModel.startSession(userId: userId)
        showActionView = true
    }

    private func logSessionStart(userId: String) {
        Task {
            do {
                try await APIService.shared.logSessionStart(userId: userId)
            } catch {
                print("Failed to log session start: \(error.localizedDescription)")
            }
        }
    }
}

struct CampaignIconView: View {
    let isPlayingEnterAnim: Bool
    let enterFrameIndex: Int
    var size: CGFloat = 100
    /// The home island keeps the sakura all year, as a memento of the first campaign.
    var alwaysSakura = false

    @State private var frameIndex = 0
    /// Winter (December–February): the snowman, for the Kangeiko campaign in January.
    /// The rest of the year: the sakura.
    private static var isWinter: Bool {
        let month = Calendar.current.component(.month, from: Date())
        return month == 12 || month <= 2
    }
    /// Before the winter campaign starts, snow builds up toward the snowman: a dusting,
    /// a mound, a ball, body + head, then the full snowman on the start day.
    static let winterCampaignStart = DateComponents(calendar: .current, year: 2027, month: 1, day: 5).date!
    static var snowStage: Int {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()),
                                                   to: winterCampaignStart).day ?? 0
        switch days {
        case 12...: return 0
        case 8..<12: return 1
        case 4..<8: return 2
        case 1..<4: return 3
        default: return 4
        }
    }
    /// The icon's idle frames for today (also shown on the campaign page, so they match).
    static var idleFrames: [String] {
        (1...5).map {
            guard isWinter else { return "SakuraCampaign400_\($0)" }
            return snowStage < 4 ? "SnowGrow\(snowStage)_\($0)" : "SnowmanCampaign400_\($0)"
        }
    }
    private var frames: [String] {
        alwaysSakura ? (1...5).map { "SakuraCampaign400_\($0)" } : CampaignIconView.idleFrames
    }
    private var enterFrames: [String] {
        (1...3).map {
            guard Self.isWinter, !alwaysSakura else { return "CampaignEnter400_\($0)" }
            return Self.snowStage < 4 ? "SnowGrow\(Self.snowStage)_\($0)" : "SnowmanEnter400_\($0)"
        }
    }
    private let timer = Timer.publish(every: 0.15, on: .main, in: .common).autoconnect()

    var body: some View {
        if isPlayingEnterAnim {
            Image(enterFrames[enterFrameIndex])
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(frames[frameIndex])
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .onReceive(timer) { _ in
                    frameIndex = (frameIndex + 1) % frames.count
                }
        }
    }
}

/// Speech bubble at the voyage boat. No words except SET SAIL:
///   .collect     — the shimenawa on deck, glowing: tap to take it into NIMOTSU
///   .lightLantern — first time only: full bottle → kobune. Holding one, it glows
///                  and a tap points to NIMOTSU; without, it's dim with its lights
///                  so far, and a tap shakes it and says how to fill one
///   .sail        — SET SAIL
///   .land        — offshore: the shimenawa pulsing (tap to land), or its empty
///                  outline when you have none (tap shakes), with sail-back
struct BoatBubbleView: View {
    enum Mode {
        case collect
        case lightLantern(hasBottle: Bool, fill: Double)
        case sail
        case land(hasShimenawa: Bool)
    }

    let mode: Mode
    var onCollect: () -> Void = {}
    var onSail: () -> Void = {}
    var onLand: () -> Void = {}
    var onNudgeBag: () -> Void = {}

    @State private var shake: CGFloat = 0
    @State private var hint: String?

    var body: some View {
        VStack(spacing: 0) {
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color.black.opacity(0.9))
                .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white, lineWidth: 2))

            Triangle()
                .fill(Color.white)
                .frame(width: 12, height: 8)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .collect:
            Button(action: onCollect) {
                GlowingKeepsake(sprite: "shimenawaSprite", size: ItemArt.slotSize)
                    .frame(width: 110, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .lightLantern(let hasBottle, let fill):
            Button(action: {
                if hasBottle { onNudgeBag() } else { missingBottle() }
            }) {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        BottleIcon(fill: hasBottle ? 1 : fill, glow: hasBottle, strong: hasBottle)
                            .opacity(hasBottle ? 1 : 0.5)
                            .offset(x: shake)
                        Text("→")
                            .font(.pixelify(size: 18, weight: .bold))
                            .foregroundColor(.white.opacity(0.5))
                        Image("kobuneSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 48, height: 32)
                    }
                    if let hint {
                        Text(hint)
                            .font(.pixelify(size: 11, weight: .regular))
                            .foregroundColor(.white.opacity(0.65))
                            .fixedSize()
                            .transition(.opacity)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        case .sail:
            sailButton
        case .land(let has):
            VStack(spacing: 10) {
                if has {
                    Button(action: onLand) {
                        GlowingKeepsake(sprite: "shimenawaSprite", size: ItemArt.slotSize, strong: true)
                            .frame(width: 110, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    // Missing: an empty outline where the shimenawa should be
                    Button(action: missing) {
                        Image("shimenawaSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: ItemArt.slotSize.width, height: ItemArt.slotSize.height)
                            .colorMultiply(.black)
                            .opacity(0.5)
                            .overlay(Rectangle().stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                            .offset(x: shake)
                            .frame(width: 110, height: 44)
                    }
                    .buttonStyle(.plain)
                    sailButton
                }
            }
        }
    }

    private var sailButton: some View {
        Button(action: onSail) {
            Text("SET SAIL")
                .font(.pixelify(size: 14, weight: .bold))
                .foregroundColor(.black)
                .frame(width: 120)
                .padding(.vertical, 8)
                .background(Color(red: 1.0, green: 0.72, blue: 0.38))
                .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white, lineWidth: 2))
        }
    }

    private func missingBottle() {
        missing()
        withAnimation(.easeOut(duration: 0.3)) { hint = "Train to fill a bottle of hotaru." }
    }

    private func missing() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation(.spring(response: 0.15, dampingFraction: 0.2)) { shake = 8 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.2, dampingFraction: 0.4)) { shake = 0 }
        }
    }
}

/// An item flying from one screen point to another (see FlyingKeepsakeView).
struct KeepsakeFlight {
    let sprite: String
    let from: CGPoint
    let to: CGPoint
    var size = ItemArt.slotSize
}

struct FreePracticeBubbleView: View {
    let onHajime: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Text("FREE PRACTICE")
                    .font(.pixelify(size: 14, weight: .bold))
                    .foregroundColor(.white)

                Text("Set your own pace.\nSwings don't count toward stages.")
                    .font(.pixelify(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: onHajime) {
                    Text("HAJIME!")
                        .font(.pixelify(size: 14, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.red)
                        .overlay(
                            RoundedRectangle(cornerRadius: 0)
                                .stroke(Color.white, lineWidth: 2)
                        )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(width: 160)
            .background(Color.black.opacity(0.9))
            .overlay(
                RoundedRectangle(cornerRadius: 0)
                    .stroke(Color.white, lineWidth: 2)
            )

            // Speech bubble tail
            Triangle()
                .fill(Color.white)
                .frame(width: 12, height: 8)
        }
        .fixedSize()
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - rect.width / 2, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX + rect.width / 2, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
