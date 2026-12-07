// CueManager.swift
// DojoGo - Guided session cue state machine
//
// Flow:
//   1. Countdown: "3 → 2 → 1" with beep + green flash, then "Men!" with beep + warm light
//   2. User swings — swing detected by SwingDetector
//   3. Swing ends → display "ZANSHIN" (hold position)
//   4. After fixed pause → display "RESET" (return to kamae)
//   5. After fixed pause → "Men!" with beep + warm light → back to step 2
//
// Publishes state for SwiftUI overlays via @Published properties.

import Foundation
import Combine
import AudioToolbox
import CoreGraphics
import UIKit

@MainActor
final class CueManager: ObservableObject {

    // MARK: - Published State

    enum Phase: Equatable {
        case idle
        case countdown(remaining: Int)   // 3, 2, 1
        case countdownGo                 // "Men!" (initial)
        case active                      // waiting for swing
        case zanshin                     // hold after swing
        case reset                       // return to kamae
        case men                         // "Men!" cue (repeat)
        case ready                       // curtain done, waiting to fire Men! cue
        case earlySwing                  // "WAIT FOR CUE" warning
        case guidanceAbandoned           // user ignoring cues, suggest turning off guide
    }

    enum CurtainDirection {
        case bottomToTop, topToBottom
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var showGreenFlash: Bool = false
    /// Increments on each Men! cue; drives the warm light overlay.
    @Published private(set) var warmLightTrigger: Int = 0
    /// Increments when a swing lands inside the cue window without a detected strike;
    /// scatters the light into embers (fallback when tenouchi isn't picked up).
    @Published private(set) var properSwingTrigger: Int = 0
    /// Increments when a strike (tenouchi stop) lands inside the cue window; shatters the light.
    @Published private(set) var strikeTrigger: Int = 0
    /// 0...1 strength of the latest strike, from its peak acceleration. Set before `strikeTrigger` bumps.
    private(set) var strikeIntensity: Double = 0.5
    /// Increments each time the proper-swing streak reaches `hotaruStreak`; embers gather into a hotaru.
    @Published private(set) var hotaruTrigger: Int = 0
    /// Forest log stage: swings cut a log instead of making embers and hotaru.
    var logMode = false
    /// Log mode: increments on a straight cut inside the cue window (the log splits, +1 log).
    @Published private(set) var logCutTrigger: Int = 0
    /// Log mode: increments on any other swing in the window (not straight, or no tenouchi stop).
    @Published private(set) var logMissTrigger: Int = 0
    /// Log mode: logs earned this session.
    @Published private(set) var logsEarned: Int = 0
    /// Log mode: the crack the latest miss leaves. Set before `logMissTrigger` bumps.
    enum Crack { case fromLeft, fromRight, center }
    private(set) var logMissCrack: Crack = .center
    private var lastStrikeStraight = false
    private var lastStrikeTilt: Float = 0
    @Published private(set) var curtainProgress: CGFloat = 0
    @Published private(set) var curtainDirection: CurtainDirection = .bottomToTop

    /// GO cue timestamps in IMU timebase (seconds since epoch, matching ts_ns / 1e9).
    /// Used by SessionStatsCalculator for reaction time and strike time.
    private(set) var goCueTimestampsNs: [Double] = []

    // MARK: - Configuration

    struct Config {
        var countdownTicks: Int = 3
        var countdownIntervalSec: Double = 1.0
        var postCountdownPauseSec: Double = 1.5   // pause after countdown before first Men!
        var interSwingSec: Double = 3.0        // total pause between swing end and next Men!
        var useRandomInterval: Bool = false    // randomize inter-swing timing
        var randomRangeSec: (min: Double, max: Double) = (2.0, 5.0)
        var curtainMinFillSec: Double = 1.0       // minimum curtain fill duration
        var curtainMaxFillSec: Double = 3.0       // max wait for user to settle
        var settledEnergyThreshold: Double = 2.0  // motion energy below this = settled
        var greenFlashDurationSec: Double = 0.3
        var warmLightFadeSec: Double = 2.0     // warm light dims out over this on each Men! cue
        var swingWindowSec: Double = 3.0       // swing must end within this after Men! to count as proper
        var hotaruStreak: Int = 3              // consecutive proper swings to form a hotaru
        var strikeAccelRange: ClosedRange<Double> = 15...60   // m/s² mapped to strike intensity 0...1
        var menDisplaySec: Double = 0.8        // how long "Men!" stays on screen
        var earlySwingDisplaySec: Double = 1.0 // how long "WAIT FOR CUE" shows
        var maxConsecutiveFalseStarts: Int = 3  // abandon guidance after this many in a row
    }

    let config: Config
    let clock: SessionClock
    let logger: CueEventLogger

    /// Returns current motion energy from IMU. Set by GameViewModel.
    var motionEnergyProvider: (() -> Double)?

    /// Whether the session's cue timing data is reliable (no abandoned guidance).
    @Published private(set) var isCueDataReliable: Bool = true

    private var stopped = false
    private var consecutiveFalseStarts: Int = 0
    private var pendingCueTask: Task<Void, Never>?
    private var lastMenCueUptime: TimeInterval?
    private var properStreak: Int = 0
    /// A strike already ended the current swing; swallow the swing detector's later report of it.
    private var strikeEndedSwing = false

    init(clock: SessionClock, logger: CueEventLogger, config: Config = Config()) {
        self.clock = clock
        self.logger = logger
        self.config = config
    }

    // MARK: - Countdown

    func startCountdown() async {
        stopped = false

        for i in stride(from: config.countdownTicks, through: 1, by: -1) {
            guard !stopped else { return }
            let scheduledMs = clock.nowMs
            phase = .countdown(remaining: i)

            let visualMs = clock.nowMs
            playBeep()
            let soundMs = clock.nowMs

            logger.log(
                type: .countdownTick,
                scheduledAtMs: scheduledMs,
                visualAtMs: visualMs,
                soundAtMs: soundMs,
                meta: ["label": "\(i)"]
            )
            flashGreen()

            try? await Task.sleep(nanoseconds: UInt64(config.countdownIntervalSec * 1_000_000_000))
        }

        guard !stopped else { return }

        // Brief pause after countdown so user can settle into ready stance
        phase = .active
        try? await Task.sleep(nanoseconds: UInt64(config.postCountdownPauseSec * 1_000_000_000))
        guard !stopped else { return }

        fireMenCue(isInitial: true)
        try? await Task.sleep(nanoseconds: UInt64(config.menDisplaySec * 1_000_000_000))
        guard !stopped else { return }
        phase = .active
    }

    // MARK: - Swing Lifecycle (called by GameViewModel)

    /// Call when StrikeDetector sees a tenouchi stop. Ends the swing immediately,
    /// so zanshin starts on the cut rather than at the next 1 Hz swing check.
    func onStrike(accel: Double, straight: Bool = false, tiltSigned: Float = 0) {
        guard !stopped, phase == .active || phase == .men else { return }
        lastStrikeStraight = straight
        lastStrikeTilt = tiltSigned
        let r = config.strikeAccelRange
        strikeIntensity = min(1, max(0, (accel - r.lowerBound) / (r.upperBound - r.lowerBound)))
        print(String(format: "🥢   intensity %.2f", strikeIntensity))
        strikeEndedSwing = true
        completeSwing(viaStrike: true)
    }

    /// Call when SwingDetector reports a swing has ended.
    func onSwingEnded() {
        guard !stopped else { return }
        if strikeEndedSwing {
            strikeEndedSwing = false
            return
        }

        // Ignore during countdown, abandoned, or already handling an early swing
        switch phase {
        case .idle, .countdown, .countdownGo, .guidanceAbandoned, .earlySwing:
            return
        default:
            break
        }

        // Early swing: user swung during zanshin, reset, or waiting-for-Men!
        if phase != .active && phase != .men {
            handleEarlySwing()
            return
        }

        // Normal flow: proper swing after Men! cue (or during Men! display = fast reaction)
        completeSwing(viaStrike: false)
    }

    private func completeSwing(viaStrike: Bool) {
        consecutiveFalseStarts = 0
        if logMode {
            // Forest: a straight cut on cue splits the log; no embers or hotaru here
            if let cueAt = lastMenCueUptime,
               ProcessInfo.processInfo.systemUptime - cueAt <= config.swingWindowSec {
                if viaStrike && lastStrikeStraight {
                    logsEarned += 1
                    logCutTrigger += 1
                } else {
                    // A leaning cut cracks from the corner it came from; anything else
                    // (twist, no clean stop) cracks a little way down the middle
                    logMissCrack = lastStrikeTilt >= StrikeDetector.Strike.maxStraightTilt ? .fromLeft
                        : lastStrikeTilt <= -StrikeDetector.Strike.maxStraightTilt ? .fromRight : .center
                    if !viaStrike { logMissCrack = .center }
                    logMissTrigger += 1
                }
            }
            lastStrikeStraight = false
            lastStrikeTilt = 0
            lastMenCueUptime = nil
            startPostSwingSequence()
            return
        }
        if let cueAt = lastMenCueUptime,
           ProcessInfo.processInfo.systemUptime - cueAt <= config.swingWindowSec {
            if viaStrike { strikeTrigger += 1 } else { properSwingTrigger += 1 }
            properStreak += 1
            if properStreak >= config.hotaruStreak {
                properStreak = 0
                hotaruTrigger += 1
            }
        } else {
            properStreak = 0
        }
        lastMenCueUptime = nil
        startPostSwingSequence()
    }

    private func handleEarlySwing() {
        // Cancel any pending cue sequence
        pendingCueTask?.cancel()
        pendingCueTask = nil

        consecutiveFalseStarts += 1
        properStreak = 0

        // Log as false start with negative reaction time marker
        logger.log(
            type: .falseStart,
            scheduledAtMs: clock.nowMs,
            visualAtMs: clock.nowMs,
            meta: ["consecutive": "\(consecutiveFalseStarts)", "reactionMs": "-1"]
        )

        // After too many consecutive false starts, abandon guidance
        if consecutiveFalseStarts >= config.maxConsecutiveFalseStarts {
            isCueDataReliable = false
            phase = .guidanceAbandoned
            return
        }

        // Haptic error buzz for "wait for cue"
        playErrorHaptic()

        // Show warning, then restart the zanshin → reset → delay → Men! cycle
        pendingCueTask = Task {
            phase = .earlySwing
            try? await Task.sleep(nanoseconds: UInt64(config.earlySwingDisplaySec * 1_000_000_000))
            guard !stopped, !Task.isCancelled else { return }

            startPostSwingSequence()
        }
    }

    private func startPostSwingSequence() {
        pendingCueTask?.cancel()
        pendingCueTask = Task {
            // Zanshin: curtain fills bottom → top
            phase = .zanshin
            curtainDirection = .bottomToTop
            curtainProgress = 0

            await animateCurtain()
            guard !stopped, !Task.isCancelled else { return }

            // Reset: curtain fills top → bottom
            phase = .reset
            curtainDirection = .topToBottom
            curtainProgress = 0

            await animateCurtain()
            guard !stopped, !Task.isCancelled else { return }

            // Curtain complete — user is "ready". Now wait the configured delay.
            curtainProgress = 0
            phase = .ready    // distinct from .active — swing here = early

            let delaySec: Double
            if config.useRandomInterval {
                delaySec = Double.random(in: config.randomRangeSec.min...config.randomRangeSec.max)
            } else {
                delaySec = config.interSwingSec
            }

            try? await Task.sleep(nanoseconds: UInt64(delaySec * 1_000_000_000))
            guard !stopped, !Task.isCancelled else { return }

            fireMenCue(isInitial: false)

            try? await Task.sleep(nanoseconds: UInt64(config.menDisplaySec * 1_000_000_000))
            guard !stopped, !Task.isCancelled else { return }
            phase = .active
        }
    }

    /// Stop all cues (call on session end).
    func stop() {
        stopped = true
        pendingCueTask?.cancel()
        pendingCueTask = nil
        phase = .idle
    }

    // MARK: - Private

    private func fireMenCue(isInitial: Bool) {
        recordGoCue()

        let scheduledMs = clock.nowMs
        phase = isInitial ? .countdownGo : .men

        let visualMs = clock.nowMs
        playBeep()
        let soundMs = clock.nowMs

        logger.log(
            type: isInitial ? .countdownGo : .postZanshinCue,
            scheduledAtMs: scheduledMs,
            visualAtMs: visualMs,
            soundAtMs: soundMs,
            meta: ["label": "Men!"]
        )
        lastMenCueUptime = ProcessInfo.processInfo.systemUptime
        strikeEndedSwing = false
        warmLightTrigger += 1
    }

    private func recordGoCue() {
        let tsNsSec = Double(clock.startTsNs) / 1_000_000_000.0 +
            (ProcessInfo.processInfo.systemUptime - clock.startUptime)
        goCueTimestampsNs.append(tsNsSec)
    }

    private func flashGreen() {
        showGreenFlash = true
        Task {
            try? await Task.sleep(nanoseconds: UInt64(config.greenFlashDurationSec * 1_000_000_000))
            showGreenFlash = false
        }
    }

    /// Animate curtain fill, adapting to user's pace.
    /// Fills at minimum pace over `curtainMinFillSec`, but won't complete
    /// until motion energy drops below threshold (up to `curtainMaxFillSec`).
    private func animateCurtain() async {
        let steps = 30
        let minStepDuration = config.curtainMinFillSec / Double(steps)
        let startTime = ProcessInfo.processInfo.systemUptime

        for i in 1...steps {
            guard !stopped, !Task.isCancelled else { return }
            curtainProgress = CGFloat(i) / CGFloat(steps)
            try? await Task.sleep(nanoseconds: UInt64(minStepDuration * 1_000_000_000))
        }

        // Curtain visually full — now wait for user to actually settle
        let elapsed = ProcessInfo.processInfo.systemUptime - startTime
        let remainingWait = config.curtainMaxFillSec - elapsed
        if remainingWait > 0, let provider = motionEnergyProvider {
            let pollInterval: Double = 0.05  // 50ms
            var waited: Double = 0
            while waited < remainingWait, !stopped, !Task.isCancelled {
                let energy = provider()
                if energy < config.settledEnergyThreshold {
                    break
                }
                try? await Task.sleep(nanoseconds: UInt64(pollInterval * 1_000_000_000))
                waited += pollInterval
            }
        }
    }

    private func playBeep() {
        guard AudioService.shared.isSFXEnabled else { return }
        AudioServicesPlaySystemSound(1052)
    }

    private func playErrorHaptic() {
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.error)
    }
}
