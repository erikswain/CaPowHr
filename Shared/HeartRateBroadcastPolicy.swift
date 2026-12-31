//
//  HeartRateBroadcastPolicy.swift
//  Shared between the iOS companion and the watch test target.
//
//  Pure decision logic for when the iPhone should advertise and notify BLE
//  heart rate (0x180D / 0x2A37). Prevents idle advertising and echo loops
//  when heart rate originates from the connected bike/equipment.
//

import Foundation

enum HeartRateBroadcastDecision: Equatable {
    /// Stop advertising and clear any active keepalive stream.
    case stopped
    /// Keep the BLE service advertised/connected so brief drops don't force
    /// re-pairing, but stop notifying BPM until fresh Watch HR arrives.
    case waitingForWatchHR
    /// Advertise and notify this Watch-measured BPM at ~1 Hz.
    case broadcast(bpm: Int)
}

enum HeartRateBroadcastPolicy {
    static let validRange = 20...250
    static let maxAdvertisedNameLength = 10
    static let defaultAdvertisedName = "Tach"
    /// How long to keep re-sending the last valid Watch BPM during a `.stale`
    /// gap so trainers/head units don't drop the BLE HR link on brief watch stalls.
    static let staleKeepaliveGrace: TimeInterval = 15

    /// Determines broadcaster behavior from the user toggle and ride phase.
    /// Only snapshots explicitly tagged `hrIsFromWatch == true` are broadcast,
    /// avoiding an echo loop when equipment HR arrives over FTMS (0x2AD2).
    static func decide(enabled: Bool, phase: CompanionRideState.Phase) -> HeartRateBroadcastDecision {
        guard enabled else { return .stopped }

        switch phase {
        case .idle, .ended:
            return .stopped
        case .waiting, .stale:
            return .waitingForWatchHR
        case .live(let snapshot):
            return broadcastDecision(for: snapshot)
        }
    }

    /// Time-aware decision used by `CompanionSession`: during a brief `.stale`
    /// gap (up to `staleKeepaliveGrace` since `lastReceivedAt`), keeps notifying
    /// the last valid Watch BPM so the trainer doesn't disconnect.
    static func decide(
        enabled: Bool,
        phase: CompanionRideState.Phase,
        lastReceivedAt: Date?,
        now: Date
    ) -> HeartRateBroadcastDecision {
        guard enabled else { return .stopped }

        switch phase {
        case .idle, .ended:
            return .stopped
        case .waiting:
            return .waitingForWatchHR
        case .stale(let snapshot):
            guard let lastReceivedAt,
                  now.timeIntervalSince(lastReceivedAt) <= staleKeepaliveGrace else {
                return .waitingForWatchHR
            }
            return broadcastDecision(for: snapshot)
        case .live(let snapshot):
            return broadcastDecision(for: snapshot)
        }
    }

    private static func broadcastDecision(for snapshot: LiveRideSnapshot) -> HeartRateBroadcastDecision {
        guard snapshot.hrIsFromWatch == true,
              let raw = snapshot.heartRateBpm,
              raw.isFinite else {
            return .waitingForWatchHR
        }
        let bpm = Int(raw.rounded())
        guard validRange.contains(bpm) else {
            return .waitingForWatchHR
        }
        return .broadcast(bpm: bpm)
    }

    /// Human-readable reason shown in the companion UI when broadcasting is in
    /// `.waitingForWatchHR`, so device tests immediately reveal whether snapshots
    /// are missing, stale, from an old watch build, or rejected as equipment HR.
    static func waitingReason(
        phase: CompanionRideState.Phase,
        lastReceivedAt: Date?,
        now: Date
    ) -> String {
        switch phase {
        case .idle, .ended:
            return "Off"
        case .waiting:
            return "Waiting for first watch snapshot"
        case .stale(let snapshot):
            if let lastReceivedAt {
                let age = max(0, now.timeIntervalSince(lastReceivedAt))
                if age > staleKeepaliveGrace {
                    return "Watch stream stale (\(Int(age))s)"
                }
            }
            return snapshotWaitingReason(for: snapshot)
        case .live(let snapshot):
            return snapshotWaitingReason(for: snapshot)
        }
    }

    private static func snapshotWaitingReason(for snapshot: LiveRideSnapshot) -> String {
        if snapshot.hrIsFromWatch == false {
            return "HR from bike/FTMS (set Watch HR)"
        }
        if snapshot.hrIsFromWatch == nil {
            return "Old Watch build (no HR tag)"
        }
        guard let raw = snapshot.heartRateBpm, raw.isFinite else {
            return "No HR in watch snapshot"
        }
        let bpm = Int(raw.rounded())
        if !validRange.contains(bpm) {
            return "Invalid Watch HR (\(bpm))"
        }
        return "Waiting for Watch HR"
    }

    /// Trims and caps the advertised local name so it fits in the 31-byte BLE
    /// advertising packet alongside the 0x180D service UUID.
    static func advertisedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? defaultAdvertisedName : trimmed
        return String(base.prefix(maxAdvertisedNameLength))
    }
}
