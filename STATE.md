# CaPowHr
**Last Updated:** 2026-12-27
**Branch:** `feature/ios-companion-hr-broadcast` (cut from `main` at `8c79e93`)
**Status:** active (implemented on Linux; awaiting macOS/Xcode build & real-device test)

### 🎯 Current Phase
Ported clean app slices from `anishp55/CaPowHr` (`dev` at `84f8c97`) and added an
iPhone BLE `0x180D` Heart Rate broadcaster (`BLEHeartRateBroadcaster`) so Apple
Watch HR syncs back to Peloton / `doudar/grupetto` without modifying Grupetto,
without ANT+ hardware, without idle advertising, and without a Live Activity.

### ✅ What's on This Branch
- **Ported from `anishp55/CaPowHr` (`dev` at `84f8c97`):**
  - `app-identity` (`Config/Identity.xcconfig`, `CaPowHr Watch App/AppIdentity.swift`, updated entitlements/complication plist)
  - `calorie-fix` (`PowerEnergyAccumulator.swift`, `EnergyOwnership.swift`, `VirtualBike.swift`, Active/Basal Energy read access)
  - `cycling-speed` (`SpeedSampleKind.swift`, `cyclingSpeed` Health write)
  - `ios-companion` + `watch-zones` (`CaPowHr/` iPhone app, `Shared/`, watch-side `AppDelegate`, `CompanionSender`, `ZoneContextReceiver`, `WorkoutStartRequest`, `HealthKitManager`, `WorkoutManager`, `AppSettings`, `CaPowHrApp`, plus `CaPowHr.xcodeproj/project.pbxproj` and `CaPowHr.xcscheme`)
  - Skipped `anishp55`'s fork-only docs/diag/Codex files and `Identity.fork.xcconfig`
- **Added on top (spec: `docs/specs/ble-hr-broadcast.md`, decision: `docs/decisions.md`):**
  - `Shared/HeartRateFrame.swift` — BLE SIG `0x180D` / `0x2A37` / `0x2A38` (Wrist `0x02`) encoder (MIT-derived from `HeartRateBroadcaster`)
  - `Shared/HeartRateBroadcastPolicy.swift` — pure gating logic (stops when disabled / `.idle` / `.ended`; waits without notifying stale BPM on `.waiting` / `.stale`; broadcasts only when `hrIsFromWatch == true` and BPM is in `20...250`)
  - `CaPowHr/BLEHeartRateBroadcaster.swift` — iOS `CBPeripheralManager` peripheral with `UUID` subscriber tracking, 1 Hz keepalive (`RunLoop.main`, `.common`), and safe `willRestoreState` (no idle advertising, no Live Activity)
  - Echo-loop guard: optional `hrIsFromWatch: Bool? = nil` on `Shared/LiveRideSnapshot.swift`, set on the main queue in `WorkoutManager.swift` and sent in `CompanionSender.swift` so FTMS equipment HR (`0x2AD2`) is never echoed back
  - `CaPowHr/Info.plist` — `UIBackgroundModes: [bluetooth-peripheral]` and `NSBluetoothAlwaysUsageDescription`
  - `CaPowHr/CompanionSession.swift` & `CaPowHr/PhoneViews.swift` — persisted `broadcastHeartRateEnabled` (defaults `true`, rides only) + `Broadcast HR (BLE)` toggle and live status on `StartView` and `RideView`
  - `CaPowHr Watch AppTests/HeartRateBroadcastTests.swift` — unit tests for frame encoding, policy gating, and v1 JSON compatibility
  - `scripts/verify.sh` — updated so `scripts/sim-pair.env` is optional
- **Already checked on Linux (no Xcode):**
  - `bash -n scripts/verify.sh`
  - `xmllint --noout` on all `.plist` and `.entitlements` files
  - `swiftc -typecheck` on `HeartRateFrame.swift`, `HeartRateBroadcastPolicy.swift`, `LiveRideSnapshot.swift`, `CompanionRideState.swift`, `RideHistory.swift`
  - `swiftc -parse` on `BLEHeartRateBroadcaster.swift`, `CompanionSession.swift`, `PhoneViews.swift`, `CompanionSender.swift`, `WorkoutManager.swift`, `HeartRateBroadcastTests.swift`
  - Audited `tankbottoms/HeartRateBroadcaster` (clean MIT Swift app, zero telemetry; confirmed it only writes workout + HR + active energy to HealthKit and defaults its Live Activity on)

### 🚀 Mac Setup & Next Steps
1. **First-time Mac setup:**
   - Run `scripts/setup.sh` to install git hooks.
   - Create gitignored `Config/Identity.local.xcconfig` (covered by `Config/*.local.xcconfig` in `.gitignore`):
     ```xcconfig
     DEVELOPMENT_TEAM = <YOUR_10_CHAR_TEAM_ID>
     CAPOWHR_BUNDLE_PREFIX = <com.yourname>
     ```
     Do **not** set the team in Xcode's Signing tab (that overrides `Config/Identity.xcconfig` in `project.pbxproj`). `CAPOWHR_APP_GROUP` automatically becomes `group.$(CAPOWHR_BUNDLE_PREFIX).CaPowHr`.
   - Optionally create gitignored `Config/Secrets.local.xcconfig` if you use Strava.
2. **Run build & unit tests:**
   ```sh
   scripts/verify.sh
   ```
   Override simulators by **UDID** if names are ambiguous:
   ```sh
   VERIFY_DEST="id=<watch-sim-udid>" VERIFY_IOS_DEST="id=<iphone-sim-udid>" scripts/verify.sh
   ```
   Fix any Xcode / Swift compiler errors or warnings (especially check `@Published` / `self` initialization in `CompanionSession.swift` and `import CoreBluetooth` auto-linking in the `CaPowHr` iOS target). Confirm `HeartRateBroadcastTests`, `IOSCompanionTests`, `IOSCompanionChartTests`, `CalorieFixTests`, `CyclingSpeedTests`, and `AppIdentityTests` all pass.
3. **Run UI tests:**
   ```sh
   VERIFY_UI=1 scripts/verify.sh
   ```
   Verify `CompanionUITests` still pass with the added `Broadcast HR (BLE)` card (`broadcast.toggle`, `broadcast.status`).
4. **Docs & commit hygiene:** Update `docs/ARCHITECTURE.md` if any structural tweaks are needed after building, and check `git status` before committing so no personal signing IDs or `.local.xcconfig` files are staged.
5. **Test on real hardware (Apple Watch + iPhone + Peloton running `doudar/grupetto`):**
   - Confirm `StartView` before a ride does **not** advertise `0x180D`, prompt for Bluetooth, or show a Live Activity.
   - Start an Indoor Cycle ride and pair `CaPowHr` from the Peloton / Grupetto **HR monitor menu** (do **not** pair in Android OS Classic Bluetooth settings, which causes GATT `status=133` failures).
   - Confirm `RideView` shows `Connected (1 device) · <bpm> bpm` and HR arrives on the bike/Grupetto.
   - With `Heart Rate Source = Auto`, confirm Watch HR keeps updating continuously (no echo-loop freeze).
   - Pause/lock the iPhone mid-ride to confirm `bluetooth-peripheral` keeps notifications flowing, then end the ride and verify advertising stops cleanly.
   - Confirm `calorie-fix` saves realistic active calories and `cycling-speed` samples land in Apple Health.
   - Optionally delete `~/GitRepos/HeartRateBroadcaster` once no longer needed as reference.

### 📋 Guardrails & Known Constraints
- Apple system frameworks only; ask before adding third-party dependencies.
- All target folders (`CaPowHr`, `Shared`, `CaPowHr Watch App`, `CaPowHr Watch AppTests`, `CaPowHr iOS UITests`, `CaPowHrComplications`) use `PBXFileSystemSynchronizedRootGroup` — add files on disk and avoid hand-editing `project.pbxproj`.
- Never commit `DEVELOPMENT_TEAM`, Strava credentials, or `Config/*.local.xcconfig`.
- Never weaken, delete, or skip failing tests to make them pass.
- Risk paths (see `AGENTS.md`): `Config/*.xcconfig`, `**/*.entitlements`, `**/Info.plist`, `CaPowHr.xcodeproj/`, `HealthKitManager.swift`, `WorkoutManager.swift`, `AppSettings.swift`, `BluetoothManager.swift`, `BLEHeartRateBroadcaster.swift`, `HeartRateBroadcastPolicy.swift`, `CompanionSession.swift`.
- `doudar/grupetto` is intentionally untouched; do not add a custom FTMS opcode unless explicitly requested.
- HealthKit Workout Mirroring does **not** work between paired simulators (`Remote device is unreachable`); mirroring and BLE `0x180D` advertising must be tested on real devices.

### 🛑 Blockers & Known Issues
- None known yet (pending first macOS Xcode build and real-device test with `doudar/grupetto`).
