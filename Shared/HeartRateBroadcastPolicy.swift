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
    static let defaultAdvertisedName = "CaPowHr"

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
    }

    /// Trims and caps the advertised local name so it fits in the 31-byte BLE
    /// advertising packet alongside the 0x180D service UUID.
    static func advertisedName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? defaultAdvertisedName : trimmed
        return String(base.prefix(maxAdvertisedNameLength))
    }
}
