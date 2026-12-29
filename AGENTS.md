# AGENTS.md — CaPowHr

Standing instructions for coding agents working in this fork (`erikswain/CaPowHr`).
For current branch status and next steps, read `STATE.md`.

## What this repo is
A fork of `lmmulcahy/CaPowHr` extended with clean app slices from `anishp55/CaPowHr` plus an iPhone BLE Heart Rate broadcaster:
- **Apple Watch (`CaPowHr Watch App`, watchOS 11.5+):** Workout recorder and BLE central hub (FTMS `0x1826`, Cycling Power `0x1818`, CSC `0x1816`). Writes HR, power, cadence, speed (`cyclingSpeed` / `runningSpeed` / `walkingSpeed`), distance, and active energy to HealthKit. Optional FIT export and on-watch Strava upload.
- **iPhone companion (`CaPowHr`, iOS 18.0+):** Live ride display via HealthKit Workout Mirroring (`1 Hz` `LiveRideSnapshot`), phone-started workouts, FTP/power-zone publishing over `WatchConnectivity`, and a rides-only BLE `0x180D` Heart Rate peripheral (`BLEHeartRateBroadcaster`) so Apple Watch HR syncs back to Peloton / `doudar/grupetto` **without modifying Grupetto**.
- **Shared (`Shared/`):** Pure, unit-tested types compiled into both apps and tested in `CaPowHr Watch AppTests`.

### Docs map
- `AGENTS.md` — standing rules, architecture, commands (this file).
- `STATE.md` — live snapshot, current branch, and next steps.
- `docs/specs/` — feature specs (e.g. `docs/specs/ble-hr-broadcast.md`).
- `docs/decisions.md` — append-only decision log.
- `docs/ARCHITECTURE.md` — deeper architecture notes.

## Commands

### macOS (full build & tests)
- **Full gate (watch build + iOS build + unit tests):** `scripts/verify.sh`
- **Include UI tests (watch + iOS companion):** `VERIFY_UI=1 scripts/verify.sh`
- **Override simulators by UDID** (names can be ambiguous across runtimes):
  ```sh
  VERIFY_DEST="id=<watch-sim-udid>" VERIFY_IOS_DEST="id=<iphone-sim-udid>" scripts/verify.sh
  ```
- **Install git hooks on a new clone/worktree:** `scripts/setup.sh`
- **Source fingerprint (used by pre-commit hook):** `scripts/verify.sh --fingerprint`

### Linux (no Xcode / no Apple SDKs)
- Syntax/typecheck pure `Foundation`-only files:
  `swiftc -typecheck Shared/HeartRateFrame.swift Shared/HeartRateBroadcastPolicy.swift Shared/LiveRideSnapshot.swift Shared/CompanionRideState.swift Shared/RideHistory.swift`
- Parse Apple-framework files: `swiftc -parse <files>`
- Validate plists/entitlements: `xmllint --noout **/*.plist **/*.entitlements`
- Validate shell scripts: `bash -n scripts/verify.sh`
- Always state clearly in summaries what was checked on Linux vs. what still needs Xcode/real hardware.

## Identity & secrets
- `Config/Identity.xcconfig` holds default build settings (`DEVELOPMENT_TEAM`, `CAPOWHR_BUNDLE_PREFIX`, `CAPOWHR_APP_GROUP`).
- Put your personal `DEVELOPMENT_TEAM` and `CAPOWHR_BUNDLE_PREFIX` in gitignored **`Config/Identity.local.xcconfig`** (matched by `Config/*.local.xcconfig`).
- **Do not** set the team in Xcode's Signing tab — that writes a per-target `DEVELOPMENT_TEAM` into `project.pbxproj` and overrides `Config/Identity.xcconfig`.
- Put optional Strava keys in gitignored `Config/Secrets.local.xcconfig`.
- Never commit team IDs, credentials, or `.local.xcconfig` files.

## Architecture boundaries
- Use Apple system frameworks only (`SwiftUI`, `HealthKit`, `CoreBluetooth`, `WatchConnectivity`, `WidgetKit`, `AuthenticationServices`). **Ask before adding any third-party dependency.**
- All targets (`CaPowHr`, `Shared`, `CaPowHr Watch App`, `CaPowHr Watch AppTests`, `CaPowHr iOS UITests`, `CaPowHrComplications`) use folder-synced Xcode groups (`PBXFileSystemSynchronizedRootGroup`) — add files on disk and avoid hand-editing `project.pbxproj`.
- `WorkoutManager` is the watch-side coordinator; views don't talk to `BluetoothManager` or `HealthKitManager` directly.
- `CompanionSession` is the iPhone-side coordinator for Workout Mirroring and `BLEHeartRateBroadcaster`.
- Keep testable logic in pure types (`Shared/` or standalone helpers like `EnergyOwnership`, `PowerEnergyAccumulator`, `DistanceEstimator`, `SpeedSampleKind`, `*SensorParser`, `BLEDataReader`, `HeartRateFrame`, `HeartRateBroadcastPolicy`).
- **BLE HR broadcast rules:**
  - Only advertise during active rides when enabled — no idle advertising, no Live Activity, and no Bluetooth prompt before the first ride.
  - Only broadcast snapshots explicitly tagged `hrIsFromWatch == true` to prevent an echo loop with FTMS (`0x2AD2`) equipment HR.
  - Keep `doudar/grupetto` unmodified unless explicitly asked.

## Risk paths (flag clearly in PRs / summaries)
- **Signing & config:** `Config/*.xcconfig`, `**/*.entitlements`, `**/Info.plist`, `**/PrivacyInfo.xcprivacy`, `CaPowHr.xcodeproj/`
- **Auth / credentials:** `Shared/KeychainStore.swift`, `Shared/StravaConfig.swift`, `CaPowHr Watch App/StravaAuthManager.swift`
- **Persistence formats:** `AppSettings.swift`, `TrustedDeviceStore.swift`, `WorkoutMetricsLayout.swift`, `WorkoutManager.swift` (`HeartRateSource` raw values), `LiveRideSnapshot.swift`, `CaPowHrComplications/`
- **HealthKit & exports:** `HealthKitManager.swift`, `PowerEnergyAccumulator.swift`, `FITExporter.swift`, `BluetoothLogManager.swift`
- **Deletes user data:** `HealthKitManager.discardWorkout`, `WorkoutManager.discardCurrentWorkout`, `StravaAuthManager.logout`, `TrustedDeviceStore.forget`, `KeychainStore.delete`
- **Network / BLE contracts:** `StravaClient.swift`, `StravaUploader.swift`, `BluetoothManager.swift` (incl. FTMS Control Point writes), `*SensorParser.swift`, `BLEDataReader.swift`, `CSCDistanceEstimator.swift`, `BLEHeartRateBroadcaster.swift`, `HeartRateBroadcastPolicy.swift`, `CompanionSession.swift`
- **Tooling / hooks:** `scripts/`, `.githooks/`

## Testing & git hygiene
- Unit tests live in `CaPowHr Watch AppTests/` (Swift Testing). Tests for `Shared/` run in the watch test target.
- **Never weaken, delete, or skip a failing assertion** just to get green.
- If using pre-commit hooks, never bypass them with `--no-verify`.
- Stage only files you intentionally changed; work on feature branches rather than committing straight to `main`.
- Update `STATE.md` when milestones shift, `docs/decisions.md` for real architectural decisions, and `docs/ARCHITECTURE.md` if structure changes.

## Key lessons
- `HeartRateSource.bike` raw value `"bike"` is persisted on watches — changing display labels is fine, raw values are not.
- Complication reads `lastWorkoutType` from the App Group; always write it via `AppSettings.lastWorkoutType`.
- FTMS fields are optional per flags bit; missing fields must not shift later offsets.
- Power owns cycling calories by default (`calorie-fix`, `1004 J/kcal`); HealthKit requires **read** access to Active/Basal Energy or Apple's live estimate collects `0 kcal`.
- HealthKit Workout Mirroring does **not** work between paired simulators (`Remote device is unreachable`); mirroring and BLE `0x180D` broadcast must be verified on real devices.
- When pairing the iPhone `0x180D` broadcaster to a Peloton tablet running Grupetto, pair inside the **HR monitor menu**, not Android OS Classic Bluetooth settings (which causes GATT `status=133` disconnects).
- Reproduce BLE bugs on a real device log before guessing a fix.
