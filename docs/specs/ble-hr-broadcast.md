# iPhone BLE Heart Rate Broadcast (`0x180D`)

**Branch:** `feature/ios-companion-hr-broadcast`  
**Status:** implemented on Linux; awaiting Mac/Xcode build, unit tests, and real-device check with `doudar/grupetto`

## Goal
Sync Apple Watch heart rate back to a Peloton Bike+ running `doudar/grupetto` (or any standard BLE HR consumer) **without modifying Grupetto**, without ANT+ hardware, and without idle broadcasting or a permanent Live Activity.

## Design
1. **Base:** Ported clean app slices from `anishp55/CaPowHr` (`dev` at `84f8c97`) into this fork:
   - `app-identity` (`Config/Identity.xcconfig`, `AppIdentity.swift`)
   - `calorie-fix` (`PowerEnergyAccumulator`, Energy read permission, power-based cycling calories default)
   - `cycling-speed` (`SpeedSampleKind`, `cyclingSpeed` Health write)
   - `ios-companion` + `watch-zones` (HealthKit Workout Mirroring 1 Hz `LiveRideSnapshot`, `CompanionSession`, `PhoneViews`, `ZoneContextPublisher`, `PowerZone*`)
2. **BLE `0x180D` peripheral on iPhone** (adapted from MIT-licensed `HeartRateBroadcaster`):
   - `Shared/HeartRateFrame.swift` — encodes `0x2A37` Heart Rate Measurement (`0x00` + `UInt8` / `0x01` + `UInt16` LE) and `0x2A38` Body Sensor Location = Wrist (`0x02`).
   - `Shared/HeartRateBroadcastPolicy.swift` — pure gating logic:
     - Disabled, `.idle`, or `.ended` → `.stopped` (no advertising, no keepalive, no Bluetooth prompt before a ride).
     - `.waiting` or `.stale` → `.waitingForWatchHR` (keeps advertising/link open across brief gaps, stops notifying stale BPM).
     - `.live(snapshot)` with `hrIsFromWatch == true` and BPM in `20...250` → `.broadcast(bpm:)`.
   - `Shared/LiveRideSnapshot.swift` + `WorkoutManager.swift` + `CompanionSender.swift` — optional `hrIsFromWatch: Bool?` echo-loop guard so equipment HR received over FTMS (`0x2AD2`) is **never** re-broadcast back to Grupetto.
   - `CaPowHr/BLEHeartRateBroadcaster.swift` — `CBPeripheralManager` with `UUID` subscriber tracking, 1 Hz keepalive (`RunLoop.main`, `.common`), `willRestoreState` handling (does not auto-resume advertising without an active ride).
   - `CaPowHr/Info.plist` — `UIBackgroundModes: [bluetooth-peripheral]` and `NSBluetoothAlwaysUsageDescription`.
   - `CaPowHr/CompanionSession.swift` — persists `broadcastHeartRateEnabled` (default `true`, rides only) and drives `hrBroadcaster` on every phase/snapshot/tick/end/toggle change.
   - `CaPowHr/PhoneViews.swift` — `Broadcast HR (BLE)` toggle + live status row on `StartView` and `RideView`.

## Mac verification checklist
1. Create gitignored `Config/Identity.local.xcconfig` with your own `DEVELOPMENT_TEAM` and `CAPOWHR_BUNDLE_PREFIX` (do not set team in Xcode's Signing tab).
2. Run `scripts/verify.sh` on macOS (builds watchOS + iOS targets, runs all unit tests including `HeartRateBroadcastTests`).
3. Install on paired iPhone + Apple Watch and grant Health + Bluetooth permissions.
4. Start an Indoor Cycle ride:
   - Confirm `StartView` before the ride does **not** advertise `0x180D` or show a Live Activity.
   - Confirm `RideView` transitions to `Advertising` → `Connected (1 device) · <bpm> bpm` when paired from the Peloton / Grupetto HR menu (**not** Android OS Classic Bluetooth settings, which can cause GATT `status=133`).
   - Confirm live HR stops notifying when Watch HR goes stale, and advertising stops completely when the ride ends.
   - With `Heart Rate Source = Auto`, confirm Watch HR keeps updating continuously (no echo-loop freeze).
