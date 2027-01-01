//
//  CompanionSession.swift
//  CaPowHr (iOS companion)
//
//  Receives the mirrored workout session from the watch, feeds snapshots
//  into `CompanionRideState`, starts rides on the watch, and asks for Health
//  permissions (docs/specs/ios-companion.md, AC16, AC21, AC22, AC29).
//

import Foundation
import HealthKit
#if DEBUG
import os

enum PhoneLog {
    static let companion = Logger(subsystem: "capowhr", category: "companion")
    static let zones = Logger(subsystem: "capowhr", category: "zones")
}
#endif

final class CompanionSession: NSObject, ObservableObject {
    let healthStore = HKHealthStore()
    let hrBroadcaster = BLEHeartRateBroadcaster()

    private static let broadcastHeartRateKey = "broadcastHeartRateEnabled"

    @Published private(set) var state = CompanionRideState()
    /// Whether the iPhone broadcasts Watch HR over BLE (0x180D) during active rides.
    /// Defaults to off now that the Watch writes HR directly to Grupetto (`7A4C0002`).
    @Published var isHeartRateBroadcastEnabled: Bool = {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: CompanionSession.broadcastHeartRateKey) == nil { return false }
        return defaults.bool(forKey: CompanionSession.broadcastHeartRateKey)
    }() {
        didSet {
            UserDefaults.standard.set(isHeartRateBroadcastEnabled, forKey: Self.broadcastHeartRateKey)
            syncHeartRateBroadcaster()
        }
    }
    /// Shown on the start screen when the watch couldn't be started (AC22).
    @Published var startError: String?
    /// Set after `startWatchApp` succeeds until the mirrored session arrives,
    /// while the wearer chooses an FTMS sensor on Apple Watch.
    @Published private(set) var waitingForWatchStart: PhoneWorkoutKind?
    /// Exact diagnostic reason while BLE HR broadcast is waiting for Watch HR.
    @Published private(set) var broadcastWaitingReason: String?

    /// Called on the main thread when a mirrored ride ends (AC13 refresh).
    var onRideEnded: (() -> Void)?

    private var mirroredSession: HKWorkoutSession?
    private var tickTimer: DispatchSourceTimer?
    private var startTimeoutWorkItem: DispatchWorkItem?
    private static let startRequestTimeout: TimeInterval = 60

    deinit {
        stopTicking()
        startTimeoutWorkItem?.cancel()
    }

    // MARK: - Launch

    /// Must run at launch: the system may launch the app in the background
    /// just to deliver a mirrored session (AC21).
    func activate() {
        healthStore.workoutSessionMirroringStartHandler = { [weak self] session in
            DispatchQueue.main.async { self?.attach(session) }
        }
        #if DEBUG
        scheduleDebugAutoStart()
        #endif
    }

    /// Phone-side Health permissions (AC16). Shows the sheet only the first time.
    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [HKObjectType.workoutType()]
        let read: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKQuantityType(.cyclingPower),
            HKQuantityType(.cyclingFunctionalThresholdPower)
        ]
        do {
            try await healthStore.requestAuthorization(toShare: share, read: read)
        } catch {
            #if DEBUG
            PhoneLog.companion.error("health authorization failed: \(error.localizedDescription, privacy: .public)")
            #endif
        }
    }

    // MARK: - Start a ride on the watch (AC22)

    func startRide(_ kind: PhoneWorkoutKind) {
        startError = nil
        waitingForWatchStart = kind
        scheduleStartTimeout(for: kind)
        healthStore.startWatchApp(with: kind.configuration) { [weak self] success, error in
            #if DEBUG
            PhoneLog.companion.notice("startWatchApp \(kind.rawValue, privacy: .public): success=\(success, privacy: .public) \(error?.localizedDescription ?? "", privacy: .public)")
            #endif
            guard !success else { return }
            DispatchQueue.main.async {
                self?.clearStartTimeout()
                self?.waitingForWatchStart = nil
                self?.startError = "Couldn't reach the watch: \(error?.localizedDescription ?? "unknown error")"
            }
        }
    }

    /// Clears the pending Watch-start spinner (from Watch cancel message or iPhone Cancel button).
    func cancelPendingStart() {
        clearStartTimeout()
        waitingForWatchStart = nil
        startError = nil
    }

    private func scheduleStartTimeout(for kind: PhoneWorkoutKind) {
        clearStartTimeout()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.waitingForWatchStart == kind else { return }
            self.startTimeoutWorkItem = nil
            self.waitingForWatchStart = nil
            self.startError = "Watch didn't start \(kind.title). Try again or start from your Watch."
        }
        startTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.startRequestTimeout, execute: workItem)
    }

    private func clearStartTimeout() {
        startTimeoutWorkItem?.cancel()
        startTimeoutWorkItem = nil
    }

    // MARK: - Mirrored session

    private func attach(_ session: HKWorkoutSession) {
        clearStartTimeout()
        waitingForWatchStart = nil
        let isSameActiveSession =
            state.keepsScreenAwake &&
            mirroredSession != nil &&
            mirroredSession?.startDate != nil &&
            mirroredSession?.startDate == session.startDate

        if let previous = mirroredSession, previous !== session {
            previous.delegate = nil
        }
        mirroredSession = session
        session.delegate = self
        if !isSameActiveSession {
            state.mirroringStarted(at: Date())
        }
        syncHeartRateBroadcaster()
        startTicking()
        #if DEBUG
        PhoneLog.companion.notice("mirrored session received (reattach=\(isSameActiveSession, privacy: .public))")
        #endif
    }

    private func startTicking() {
        stopTicking()
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 1.0, repeating: 1.0, leeway: .milliseconds(100))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.state.tick(now: Date())
            self.syncHeartRateBroadcaster()
        }
        tickTimer = source
        source.resume()
    }

    private func stopTicking() {
        tickTimer?.cancel()
        tickTimer = nil
    }

    private func endRide() {
        guard state.keepsScreenAwake else { return }
        state.sessionEnded()
        syncHeartRateBroadcaster()
        stopTicking()
        mirroredSession = nil
        #if DEBUG
        PhoneLog.companion.notice("ride ended")
        #endif
        onRideEnded?()
    }

    /// "Done" on the ended screen: back to the start screen.
    func dismissEndedRide() {
        if case .ended = state.phase {
            state = CompanionRideState()
            syncHeartRateBroadcaster()
        }
    }

    private func syncHeartRateBroadcaster() {
        let now = Date()
        let decision = HeartRateBroadcastPolicy.decide(
            enabled: isHeartRateBroadcastEnabled,
            phase: state.phase,
            lastReceivedAt: state.lastReceivedAt,
            now: now
        )
        hrBroadcaster.apply(decision)
        let reason: String?
        if decision == .waitingForWatchHR {
            reason = HeartRateBroadcastPolicy.waitingReason(
                phase: state.phase,
                lastReceivedAt: state.lastReceivedAt,
                now: now
            )
        } else {
            reason = nil
        }
        if broadcastWaitingReason != reason {
            broadcastWaitingReason = reason
        }
    }

    // MARK: - Simulator stand-in for mirroring (AC33)

    #if DEBUG && targetEnvironment(simulator)
    /// A WatchConnectivity message from the simulated watch, treated like
    /// mirrored-session data.
    func receiveSimulatorMessage(_ message: [String: Any]) {
        if message[SimulatorCompanionTransport.endedKey] != nil {
            endRide()
            return
        }
        guard let data = message[SimulatorCompanionTransport.snapshotKey] as? Data,
              let snapshot = LiveRideSnapshot.decode(data) else { return }
        switch state.phase {
        case .idle, .ended:
            state.mirroringStarted(at: Date())
            startTicking()
        case .waiting, .live, .stale:
            break
        }
        PhoneLog.companion.notice("debug transport received")
        state.receive(snapshot, at: Date())
        syncHeartRateBroadcaster()
    }
    #endif

    // MARK: - Debug feed (AC25)

    #if DEBUG
    /// Lets the demo feed drive the same state the mirrored session drives.
    func applyDemo(_ apply: (inout CompanionRideState) -> Void) {
        apply(&state)
        syncHeartRateBroadcaster()
    }

    private func scheduleDebugAutoStart() {
        guard let raw = UserDefaults.standard.string(forKey: "autoStartWatch"),
              let kind = PhoneWorkoutKind(rawValue: raw) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            PhoneLog.companion.notice("autoStartWatch: \(kind.rawValue, privacy: .public)")
            self?.startRide(kind)
        }
    }
    #endif
}

// MARK: - HKWorkoutSessionDelegate (called on a background queue)

extension CompanionSession: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended || toState == .stopped else { return }
        DispatchQueue.main.async {
            guard self.mirroredSession === workoutSession else { return }
            self.endRide()
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        #if DEBUG
        PhoneLog.companion.error("mirrored session failed: \(error.localizedDescription, privacy: .public)")
        #endif
        DispatchQueue.main.async {
            guard self.mirroredSession === workoutSession else { return }
            self.endRide()
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didReceiveDataFromRemoteWorkoutSession data: [Data]) {
        let snapshots = data.compactMap(LiveRideSnapshot.decode)
        #if DEBUG
        PhoneLog.companion.notice("received snapshots=\(snapshots.count, privacy: .public) of \(data.count, privacy: .public)")
        #endif
        DispatchQueue.main.async {
            guard self.mirroredSession === workoutSession else { return }
            let now = Date()
            for snapshot in snapshots {
                self.state.receive(snapshot, at: now)
            }
            self.syncHeartRateBroadcaster()
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didDisconnectFromRemoteDeviceWithError error: Error?) {
        // Temporary disconnects show as "Waiting for watch…" via the stale timer.
        #if DEBUG
        PhoneLog.companion.notice("mirroring disconnected: \(error?.localizedDescription ?? "no error", privacy: .public)")
        #endif
    }
}
