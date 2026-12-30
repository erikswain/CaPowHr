# Tach (fork of CaPowHr)
**Last Updated:** 2026-12-29
**Branch:** `feature/ios-companion-hr-broadcast` (cut from `main` at `8c79e93`)
**Status:** active (rebranded to Tach; macOS builds + 110/110 unit tests + 2/2 iOS UI tests passing; awaiting real-device test)

### 🎯 Current Phase
Ported clean app slices from `anishp55/CaPowHr` (`dev` at `84f8c97`), added an
iPhone BLE `0x180D` Heart Rate broadcaster (`BLEHeartRateBroadcaster`) so Apple
Watch HR syncs back to Peloton / `doudar/grupetto` without modifying Grupetto,
without ANT+ hardware, without idle advertising, and without a Live Activity,
and rebranded the fork to **Tach** (name, icon, URL scheme, BLE name) so it
runs cleanly alongside the official App Store CaPowHr.

### ✅ What's on This Branch
- **Ported from `anishp55/CaPowHr` (`dev` at `84f8c97`):**
  - `app-identity` (`Config/Identity.xcconfig`, `CaPowHr Watch App/AppIdentity.swift`, updated entitlements/complication plist)
  - `calorie-fix` (`PowerEnergyAccumulator.swift`, `EnergyOwnership.swift`, `VirtualBike.swift`, Active/Basal Energy read access; `CalorieSource` stays toggleable in Watch Settings between `Power`, `Equipment`, and `Apple Watch`)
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
- **Rebranded to Tach (2026-12-29):**
  - Display name (`INFOPLIST_KEY_CFBundleDisplayName = Tach`) across iOS, watchOS, and complication targets (`CaPowHr.xcodeproj/project.pbxproj`), `CaPowHr/PhoneViews.swift`, `CaPowHrComplications/CaPowHrComplicationsBundle.swift`, Health/Bluetooth permission prompts, `WorkoutManager.swift`, `FITExporter.swift`, `StravaUploader.swift`, and `BLELogCaptureView.swift`.
  - Custom `1024×1024` opaque minimalist black & red bicycle icon (`TachNoAlpha.png`) in `CaPowHr/Assets.xcassets/AppIcon.appiconset`, `CaPowHr Watch App/Assets.xcassets/AppIcon.appiconset`, and `AppIcon iOS.appiconset`.
  - BLE advertised name set to `"Tach"` (`Shared/HeartRateBroadcastPolicy.swift`, verified in `HeartRateBroadcastTests.swift`).
  - URL scheme changed from `capowhr://` to `tach://` (`CaPowHr Watch App/Info.plist`, `CaPowHrApp.swift`, `CaPowHrComplicationsBundle.swift`, `Shared/StravaConfig.swift` + `com.tach.strava` keychain service) so complications launch Tach instead of official CaPowHr.
- **Verified on macOS (Xcode 27.3, 2026-12-29):**
  - `scripts/setup.sh` installed git hooks (`core.hooksPath = .githooks`); `jq`, `xcodebuild`, and `xcrun` available.
  - Local gitignored `Config/Identity.local.xcconfig` created for Personal Team signing and `com.SwainSoftware` bundle prefix (no team IDs or overrides in `project.pbxproj`).
  - `scripts/verify.sh` **PASS** (fingerprint `000cad92cb47c5b0ccc609df3b01b0adbdc2f57c`):
    - `build+typecheck` (watchOS): PASS (4s)
    - `ios build`: PASS (2s)
    - `unit tests`: PASS (123s) — **110 passed, 0 failed** (`AppIdentityTests`: 4, `CalorieFixTests`: 18, `CaPowHr_Watch_AppTests`: 23, `CyclingSpeedTests`: 8, `HeartRateBroadcastTests`: 12, `IOSCompanionChartTests`: 12, `IOSCompanionTests`: 33)
  - `CaPowHr iOS UITests` (`CompanionUITests` via Xcode): **PASS** — **2 passed, 0 failed** (`testAC22_startScreenOffersFourWorkouts`, `testAC31_demoRideScreens`).
  - Note: `VERIFY_UI=1 scripts/verify.sh` timed out in Xcode's boilerplate `CaPowHr_Watch_AppUITests.testLaunchPerformance()` on cloned watchOS simulator.
  - 2 pre-existing watchOS warnings noted: `StartView.swift:75` (deprecated `onChange(of:perform:)`) and `StravaUploader.swift:24` (unused `timeString`).

### 🚀 Next Steps
1. **Commit working-tree changes:** Confirm `git status` does not include `Config/*.local.xcconfig` (gitignored). Note `xcode-select` must point to `/Applications/Xcode.app/Contents/Developer` (**Xcode → Settings → Locations → Command Line Tools**) for the pre-commit hook to run cleanly.
2. **Test on real hardware (Apple Watch + iPhone + Peloton running `doudar/grupetto`):**
   - Enable Developer Mode on both iPhone and Watch; connect iPhone via USB and run both `CaPowHr` and `CaPowHr Watch App` from Xcode so the Personal Team provisioning profile is generated (free accounts expire every 7 days).
   - Confirm `StartView` before a ride does **not** advertise `0x180D`, prompt for Bluetooth, or show a Live Activity.
   - Start an Indoor Cycle ride and pair `Tach` from the Peloton / Grupetto **HR monitor menu** (do **not** pair in Android OS Classic Bluetooth settings, which causes GATT `status=133` failures).
   - Confirm `RideView` shows `Connected (1 device) · <bpm> bpm` and HR arrives on the bike/Grupetto.
   - With `Heart Rate Source = Auto`, confirm Watch HR keeps updating continuously (no echo-loop freeze).
   - Pause/lock the iPhone mid-ride to confirm `bluetooth-peripheral` keeps notifications flowing, then end the ride and verify advertising stops cleanly.
   - Test Watch **Settings → Calories → Equipment** vs **Power** with Grupetto to see if Grupetto sends FTMS `0x2AD2` Expended Energy (`totalEnergyKcal`) accurately, and confirm `cycling-speed` samples land in Apple Health.
   - Note: `BLEHeartRateBroadcaster`, `CompanionSession` wiring, and `WorkoutManager.lastHeartRateIsFromWatch` are not covered by unit tests and rely on this hardware check.
3. **Docs:** Update `docs/ARCHITECTURE.md` if any structural tweaks come out of hardware testing.

### 📋 Guardrails & Known Constraints
- Apple system frameworks only; ask before adding third-party dependencies.
- All target folders (`CaPowHr`, `Shared`, `CaPowHr Watch App`, `CaPowHr Watch AppTests`, `CaPowHr iOS UITests`, `CaPowHrComplications`) use `PBXFileSystemSynchronizedRootGroup` — add files on disk and avoid hand-editing `project.pbxproj`.
- Never commit `DEVELOPMENT_TEAM`, Strava credentials, or `Config/*.local.xcconfig`.
- Never weaken, delete, or skip failing tests to make them pass.
- Risk paths (see `AGENTS.md`): `Config/*.xcconfig`, `**/*.entitlements`, `**/Info.plist`, `CaPowHr.xcodeproj/`, `HealthKitManager.swift`, `WorkoutManager.swift`, `AppSettings.swift`, `BluetoothManager.swift`, `BLEHeartRateBroadcaster.swift`, `HeartRateBroadcastPolicy.swift`, `CompanionSession.swift`.
- `doudar/grupetto` is intentionally untouched; do not add a custom FTMS opcode unless explicitly requested.
- HealthKit Workout Mirroring does **not** work between paired simulators (`Remote device is unreachable`); mirroring and BLE `0x180D` advertising must be tested on real devices.

### 🛑 Blockers & Known Issues
- None known for app functionality (builds, 110/110 unit tests, and 2/2 iOS UI tests pass; pending real-device check with `doudar/grupetto`).
- Free Personal Team provisioning profiles expire after 7 days (rebuild/reinstall from Xcode to renew).
