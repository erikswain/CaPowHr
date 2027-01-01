import Foundation
import Testing
@testable import CaPowHr_Watch_App

struct HeartRateBroadcastTests {

    private func makeSnapshot(
        bpm: Double? = 142,
        hrIsFromWatch: Bool? = true
    ) -> LiveRideSnapshot {
        LiveRideSnapshot(
            sentAt: Date(timeIntervalSince1970: 1000),
            workoutType: "indoorCycle",
            distanceUnit: "miles",
            isPaused: false,
            elapsedSeconds: 60,
            powerWatts: 180,
            heartRateBpm: bpm,
            cadenceRpm: 88,
            speedMps: 8.5,
            distanceMeters: 500,
            activeKcal: 12,
            hrZone: ZoneReading(index: 2, count: 5),
            powerZone: ZoneReading(index: 3, count: 7),
            powerZoneStatus: .custom,
            hrIsFromWatch: hrIsFromWatch
        )
    }

    // MARK: - HeartRateFrame (0x2A37)

    @Test func frameEncodesUInt8Payload() {
        #expect(HeartRateFrame.encode(bpm: 142) == Data([0x00, 142]))
        #expect(HeartRateFrame.encode(bpm: 0) == Data([0x00, 0]))
        #expect(HeartRateFrame.encode(bpm: 255) == Data([0x00, 255]))
    }

    @Test func frameEncodesUInt16PayloadAndClamps() {
        #expect(HeartRateFrame.encode(bpm: 256) == Data([0x01, 0x00, 0x01]))
        #expect(HeartRateFrame.encode(bpm: 300) == Data([0x01, 0x2C, 0x01]))
        #expect(HeartRateFrame.encode(bpm: -5) == Data([0x00, 0]))
        #expect(HeartRateFrame.encode(bpm: 99_999) == Data([0x01, 0xFF, 0xFF]))
    }

    @Test func bodySensorLocationIsWrist() {
        #expect(HeartRateFrame.bodySensorLocationWrist == Data([0x02]))
    }

    @Test func grupettoEncoderValidatesRangeAndEncodesStandardFrame() {
        #expect(HeartRateFrame.encodeGrupetto(bpm: 142.4) == Data([0x00, 142]))
        #expect(HeartRateFrame.encodeGrupetto(bpm: 25) == Data([0x00, 25]))
        #expect(HeartRateFrame.encodeGrupetto(bpm: 250) == Data([0x00, 250]))
        #expect(HeartRateFrame.encodeGrupetto(bpm: 24) == nil)
        #expect(HeartRateFrame.encodeGrupetto(bpm: 251) == nil)
        #expect(HeartRateFrame.encodeGrupetto(bpm: .nan) == nil)
        #expect(HeartRateFrame.encodeGrupetto(bpm: .infinity) == nil)
        #expect(HeartRateFrame.UUIDString.grupettoHeartRateService == "7A4C0001-8C3D-4E5B-9F12-3A6B7C8D9E0F")
        #expect(HeartRateFrame.UUIDString.grupettoHeartRateWrite == "7A4C0002-8C3D-4E5B-9F12-3A6B7C8D9E0F")
    }

    // MARK: - HeartRateBroadcastPolicy

    @Test func disabledAlwaysStops() {
        let live = CompanionRideState.Phase.live(makeSnapshot(bpm: 142, hrIsFromWatch: true))
        #expect(HeartRateBroadcastPolicy.decide(enabled: false, phase: live) == .stopped)
        #expect(HeartRateBroadcastPolicy.decide(enabled: false, phase: .waiting) == .stopped)
    }

    @Test func idleAndEndedStopBroadcasting() {
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .idle) == .stopped)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .ended(makeSnapshot())) == .stopped)
    }

    @Test func waitingAndStaleWaitWithoutNotifyingStaleBpm() {
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .waiting) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .stale(makeSnapshot())) == .waitingForWatchHR)
    }

    @Test func staleKeepsBroadcastingWithinGraceWindow() {
        let lastReceived = Date(timeIntervalSince1970: 1000)
        let stale = CompanionRideState.Phase.stale(makeSnapshot(bpm: 148.4, hrIsFromWatch: true))
        let withinGrace = lastReceived.addingTimeInterval(HeartRateBroadcastPolicy.staleKeepaliveGrace)
        let pastGrace = lastReceived.addingTimeInterval(HeartRateBroadcastPolicy.staleKeepaliveGrace + 0.1)

        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: stale, lastReceivedAt: lastReceived, now: withinGrace) == .broadcast(bpm: 148))
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: stale, lastReceivedAt: lastReceived, now: pastGrace) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: stale, lastReceivedAt: nil, now: withinGrace) == .waitingForWatchHR)
    }

    @Test func staleGraceNeverEchoesEquipmentOrUnknownHeartRate() {
        let lastReceived = Date(timeIntervalSince1970: 1000)
        let withinGrace = lastReceived.addingTimeInterval(5)
        let equipment = CompanionRideState.Phase.stale(makeSnapshot(bpm: 148, hrIsFromWatch: false))
        let unknown = CompanionRideState.Phase.stale(makeSnapshot(bpm: 148, hrIsFromWatch: nil))

        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: equipment, lastReceivedAt: lastReceived, now: withinGrace) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: unknown, lastReceivedAt: lastReceived, now: withinGrace) == .waitingForWatchHR)
    }

    @Test func waitingReasonIdentifiesEachCause() {
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .waiting, lastReceivedAt: nil, now: t0) == "Waiting for first watch snapshot")
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .live(makeSnapshot(bpm: 145, hrIsFromWatch: false)), lastReceivedAt: t0, now: t0) == "HR from bike/FTMS (set Watch HR)")
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .live(makeSnapshot(bpm: 145, hrIsFromWatch: nil)), lastReceivedAt: t0, now: t0) == "Old Watch build (no HR tag)")
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .live(makeSnapshot(bpm: nil, hrIsFromWatch: true)), lastReceivedAt: t0, now: t0) == "No HR in watch snapshot")
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .live(makeSnapshot(bpm: 12, hrIsFromWatch: true)), lastReceivedAt: t0, now: t0) == "Invalid Watch HR (12)")
        #expect(HeartRateBroadcastPolicy.waitingReason(phase: .stale(makeSnapshot(bpm: 145, hrIsFromWatch: true)), lastReceivedAt: t0, now: t0.addingTimeInterval(20)) == "Watch stream stale (20s)")
    }

    @Test func buildInfoDisplayStringIncludesBuildNumber() {
        #expect(BuildInfo.buildNumber >= 1)
        #expect(BuildInfo.displayString.contains("(b\(BuildInfo.buildNumber))"))
    }

    @Test func liveWatchHeartRateBroadcastsRoundedBpm() {
        let phase = CompanionRideState.Phase.live(makeSnapshot(bpm: 142.6, hrIsFromWatch: true))
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: phase) == .broadcast(bpm: 143))
    }

    @Test func equipmentOrUnknownHeartRateIsNotEchoed() {
        let equipment = CompanionRideState.Phase.live(makeSnapshot(bpm: 142, hrIsFromWatch: false))
        let unknown = CompanionRideState.Phase.live(makeSnapshot(bpm: 142, hrIsFromWatch: nil))
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: equipment) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: unknown) == .waitingForWatchHR)
    }

    @Test func invalidOrMissingBpmWaitsForWatchHR() {
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: nil))) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: 0))) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: 19))) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: 251))) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: .nan))) == .waitingForWatchHR)
        #expect(HeartRateBroadcastPolicy.decide(enabled: true, phase: .live(makeSnapshot(bpm: .infinity))) == .waitingForWatchHR)
    }

    @Test func advertisedNameIsTrimmedAndCapped() {
        #expect(HeartRateBroadcastPolicy.advertisedName("  ") == "Tach")
        #expect(HeartRateBroadcastPolicy.advertisedName("Tach") == "Tach")
        #expect(HeartRateBroadcastPolicy.advertisedName("Tach-Watch-Long") == "Tach-Watch")
    }

    // MARK: - LiveRideSnapshot compatibility

    @Test func snapshotRoundTripsHrIsFromWatch() {
        let watch = makeSnapshot(bpm: 150, hrIsFromWatch: true)
        #expect(LiveRideSnapshot.decode(watch.encoded())?.hrIsFromWatch == true)

        let bike = makeSnapshot(bpm: 150, hrIsFromWatch: false)
        #expect(LiveRideSnapshot.decode(bike.encoded())?.hrIsFromWatch == false)
    }

    @Test func legacyV1SnapshotWithoutHrIsFromWatchStillDecodes() throws {
        let json = """
        {"v":1,"sentAt":1000,"workoutType":"indoorCycle","distanceUnit":"miles","isPaused":false,"elapsedSeconds":10,"heartRateBpm":140,"powerZoneStatus":"ftpPending"}
        """
        let decoded = LiveRideSnapshot.decode(Data(json.utf8))
        #expect(decoded != nil)
        #expect(decoded?.hrIsFromWatch == nil)
        #expect(decoded?.heartRateBpm == 140)
    }
}
