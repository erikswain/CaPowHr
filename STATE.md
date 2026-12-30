# CaPowHr
**Last Updated:** 2026-12-28
**Branch:** `feature/ios-companion-hr-broadcast` (cut from `main` at `8c79e93`)
**Status:** active (macOS Xcode build + 110/110 unit tests passing; awaiting UI tests & real-device test)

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
  - `CaPowHr/Info.plist` — `UIBackgroundModes: [bluetooth-peripheral]` (`NSBluetoothAlwaysUsageDescription` moved to `INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription` in `project.pbxproj`)
  - `CaPowHr/CompanionSession.swift` & `CaPowHr/PhoneViews.swift` — persisted `broadcastHeartRateEnabled` (defaults `true`, rides only) + `Broadcast HR (BLE)` toggle and live status on `StartView` and `RideView`
  - `CaPowHr Watch AppTests/HeartRateBroadcastTests.swift` — 12 unit tests for frame encoding, policy gating, echo-loop guard, and v1 JSON compatibility
  - `scripts/verify.sh` — updated so `scripts/sim-pair.env` is optional
- **Verified on macOS (Xcode 27.3, 2026-12-28):**
  - `scripts/setup.sh` installed git hooks (`core.hooksPath = .githooks`); `jq`, `xcodebuild`, and `xcrun` available.
  - Local gitignored `Config/Identity.local.xcconfig` created for Personal Team signing and `com.SwainSoftware` bundle prefix (no team IDs or overrides in `project.pbxproj`).
  - `scripts/verify.sh` **PASS** (fingerprint `434522fe92d5ab949869063c5a12e351eea65013`):
    - `build+typecheck` (watchOS): PASS (35s)
    - `ios build`: PASS (28s)
    - `unit tests`: PASS (141s) — **110 passed, 0 failed** (`AppIdentityTests`: 4, `CalorieFixTests`: 18, `CaPowHr_Watch_AppTests`: 23, `CyclingSpeedTests`: 8, `HeartRateBroadcastTests`: 12, `IOSCompanionChartTests`: 12, `IOSCompanionTests`: 33)
  - 2 pre-existing watchOS warnings noted: `StartView.swift:75` (deprecated `onChange(of:perform:)`) and `StravaUploader.swift:24` (unused `timeString`).
  - Uncommitted cleanup in working tree: Xcode 27.3 recommended settings (`LastUpgradeCheck = 2730`, `DEAD_CODE_STRIPPING`, `STRING_CATALOG_GENERATE_SYMBOLS`, `Embed Foundation Extensions`), `INFOPLIST_KEY_NSBluetoothAlwaysUsageDescription` moved from `Info.plist` to `project.pbxproj`, and `bluetooth-central` removed from `CaPowHr/Info.plist`.

### 🚀 Next Steps
1. **Run on simulator (current step):** Verify `CaPowHr` launches cleanly on `iPhone 17` simulator (note: BLE `0x180D` and Workout Mirroring do not function in simulators).
2. **Run UI tests (optional):**
   ```sh
   VERIFY_UI=1 scripts/verify.sh
   ```
   Verify `CompanionUITests` pass with the added `Broadcast HR (BLE)` card (`broadcast.toggle`, `broadcast.status`).
3. **Commit working-tree changes:** Check `git status` so `skills/` (untracked tool folder) and `Config/*.local.xcconfig` are **not** staged.
4. **Test on real hardware (Apple Watch + iPhone + Peloton running `doudar/grupetto`):**
   - Enable Developer Mode on both iPhone and Watch; connect iPhone via USB and run both `CaPowHr` and `CaPowHr Watch App` from Xcode so the Personal Team provisioning profile is generated (free accounts expire every 7 days).
   - Confirm `StartView` before a ride does **not** advertise `0x180D`, prompt for Bluetooth, or show a Live Activity.
   - Start an Indoor Cycle ride and pair `CaPowHr` from the Peloton / Grupetto **HR monitor menu** (do **not** pair in Android OS Classic Bluetooth settings, which causes GATT `status=133` failures).
   - Confirm `RideView` shows `Connected (1 device) · <bpm> bpm` and HR arrives on the bike/Grupetto.
   - With `Heart Rate Source = Auto`, confirm Watch HR keeps updating continuously (no echo-loop freeze).
   - Pause/lock the iPhone mid-ride to confirm `bluetooth-peripheral` keeps notifications flowing, then end the ride and verify advertising stops cleanly.
   - Confirm `calorie-fix` saves realistic active calories and `cycling-speed` samples land in Apple Health.
   - Note: `BLEHeartRateBroadcaster`, `CompanionSession` wiring, and `WorkoutManager.lastHeartRateIsFromWatch` are not covered by unit tests and rely on this hardware check.
5. **Docs:** Update `docs/ARCHITECTURE.md` if any structural tweaks come out of hardware testing.

### 📋 Guardrails & Known Constraints
- Apple system frameworks only; ask before adding third-party dependencies.
- All target folders (`CaPowHr`, `Shared`, `CaPowHr Watch App`, `CaPowHr Watch AppTests`, `CaPowHr iOS UITests`, `CaPowHrComplications`) use `PBXFileSystemSynchronizedRootGroup` — add files on disk and avoid hand-editing `project.pbxproj`.
- Never commit `DEVELOPMENT_TEAM`, Strava credentials, or `Config/*.local.xcconfig`.
- Never weaken, delete, or skip failing tests to make them pass.
- Risk paths (see `AGENTS.md`): `Config/*.xcconfig`, `**/*.entitlements`, `**/Info.plist`, `CaPowHr.xcodeproj/`, `HealthKitManager.swift`, `WorkoutManager.swift`, `AppSettings.swift`, `BluetoothManager.swift`, `BLEHeartRateBroadcaster.swift`, `HeartRateBroadcastPolicy.swift`, `CompanionSession.swift`.
- `doudar/grupetto` is intentionally untouched; do not add a custom FTMS opcode unless explicitly requested.
- HealthKit Workout Mirroring does **not** work between paired simulators (`Remote device is unreachable`); mirroring and BLE `0x180D` advertising must be tested on real devices.

### 🛑 Blockers & Known Issues
- None known (first macOS Xcode build and all 110 unit tests passed; pending UI tests and real-device check with `doudar/grupetto`).
- Free Personal Team provisioning profiles expire after 7 days (rebuild/reinstall from Xcode to renew).
