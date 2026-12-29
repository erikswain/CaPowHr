# CaPowHr — Architecture (current state)

Describes the code on branch `feature/ios-companion-hr-broadcast` (upstream
`8c79e93` + clean slices from `anishp55/CaPowHr` `84f8c97` + iPhone BLE
`0x180D` HR broadcaster). Keep it accurate when structure changes.

## Targets
| Target | Platform | Role |
|---|---|---|
| `CaPowHr Watch App` | watchOS 11.5+ | Workout recorder and BLE central hub. Bundle `<prefix>.CaPowHr.watchkitapp` (`WKRunsIndependentlyOfCompanionApp`) |
| `CaPowHrComplicationsExtension` | watchOS | WidgetKit complication: "Start <last type>" deep link |
| `CaPowHr` | iOS 18.0+ | iPhone companion (`<prefix>.CaPowHr`): live ride via HealthKit Workout Mirroring, phone-started workouts, FTP/power-zone publisher, and rides-only BLE `0x180D` HR broadcaster (`BLEHeartRateBroadcaster`) |
| `CaPowHr Watch AppTests` | watchOS | Swift Testing unit tests (parsers, estimators, energy, speed, identity, companion, zones, BLE HR broadcast) |
| `CaPowHr Watch AppUITests` | watchOS | Xcode-template launch tests |
| `CaPowHr iOS UITests` | iOS | Companion UI tests driven by the DEBUG demo feed |

**Identity:** Project Debug/Release configurations use `Config/Identity.xcconfig`
(`DEVELOPMENT_TEAM`, `CAPOWHR_BUNDLE_PREFIX`, `CAPOWHR_APP_GROUP = group.<prefix>.CaPowHr`).
Personal overrides live in gitignored `Config/Identity.local.xcconfig`. Swift reads
the App Group through `AppIdentity`.

All target folders use folder-synced Xcode groups (`PBXFileSystemSynchronizedRootGroup`,
objectVersion 77) — adding files on disk joins their target automatically.
Swift 5 mode, Apple system frameworks only (no third-party dependencies).

## Directory conventions
- `CaPowHr Watch App/`: watch app code, flat. Views are `*View.swift`.
- `CaPowHr/`: iPhone companion (`CaPowHrPhoneApp`, `CompanionSession`, `BLEHeartRateBroadcaster`, `ZoneContextPublisher`, `PhoneViews`, `PhoneWorkoutKind`, `CompanionDemoFeed`).
- `Shared/`: cross-target pure types (`LiveRideSnapshot`, `CompanionRideState`, `CompanionFormatter`, `RideHistory`, `ZonePalette`, `PowerZonePlan`, `PowerZoneContext`, `BestTwentyMinutePower`, `HeartRateFrame`, `HeartRateBroadcastPolicy`, `SimulatorCompanionTransport`, `KeychainStore`, `StravaConfig`).
- `CaPowHrComplications/`: widget extension.
- `Config/`: `Identity.xcconfig`, tracked blank `Secrets.xcconfig`, gitignored `*.local.xcconfig`.
- `docs/`: `PRD.md`, this file, `decisions.md`, `specs/`.
- `scripts/`, `.githooks/`: verify tooling and git pre-commit hook.

## Data flow

### Watch recording
```
BLE equipment ─notify─► BluetoothManager ─parse─► *SensorParser / BLEDataReader
                               │ delegate (BluetoothManagerDelegate)
                               ▼
HealthKit ◄──samples── HealthKitManager ◄──── WorkoutManager (ObservableObject)
   │  HR/energy/zones          ▲                 │  + WorkoutTimer, WorkoutStatsTracker,
   └───────────────────────────┘                 │    DistanceEstimator, CSCDistanceEstimator,
                                                 │    EnergyOwnership, PowerEnergyAccumulator,
                                                 │    SpeedSampleKind
                                                 ▼
                                      SwiftUI views / StravaUploader / FITExporter
```
- Watch `AppDelegate` (`@WKApplicationDelegateAdaptor`) owns the single `WorkoutManager` so phone-started workouts (`handle(_ workoutConfiguration:)`) reach it even before a view appears.
- `BluetoothManager`: two-phase scan (broad with RSSI, then FTMS/CP/CSC after 5 s), subscribes to used characteristics only, writes FTMS Control Point (`0x00` Request Control → `0x07` Start/Resume), auto-reconnects trusted devices after drops.
- `HealthKitManager`: disables automatic collection of HR and distance (app writes its own samples); requests **read** access to `heartRate`, `activeEnergyBurned`, `basalEnergyBurned`, and `cyclingPower`.
- Calories (`calorie-fix`): when `CalorieSource` is Power (default on cycling), the first reading > 0 W takes ownership (`EnergyOwnership`) and `PowerEnergyAccumulator` books `watts * s / 1004` kcal in 5 s intervals, flushed on pause and stop.
- Speed (`cycling-speed`): `SpeedSampleKind` maps cycling → `cyclingSpeed`, run/walk → `runningSpeed`/`walkingSpeed`, row → none.
- Heart-rate provenance: `WorkoutManager.lastHeartRateIsFromWatch` tracks on the main queue whether the current `heartRate` came from Apple Watch HealthKit (`true`) or connected equipment (`false`).

### iPhone companion & BLE `0x180D` HR broadcast
```
iPhone ZoneContextPublisher ─Health reads─► FTP ─WCSession applicationContext─► watch ZoneContextReceiver
                                                                                └► AppSettings.powerZoneContext

watch WorkoutManager ─1 Hz LiveRideSnapshot (incl. hrIsFromWatch)─► HKWorkoutSession mirroring
                                                                                │
iPhone CompanionSession ◄───────────────────────────────────────────────────────┘
   ├──► CompanionRideState ─► PhoneViews (StartView / RideView + zone graphs)
   └──► HeartRateBroadcastPolicy.decide(enabled, phase)
           └──► BLEHeartRateBroadcaster (CBPeripheralManager: 0x180D / 0x2A37 / 0x2A38)
                   └──► Peloton / doudar/grupetto HR monitor menu
```
- **No idle advertising / no Live Activity:** `HeartRateBroadcastPolicy` returns `.stopped` when disabled, `.idle`, or `.ended`, `.waitingForWatchHR` when `.waiting`/`.stale`/non-watch HR, and `.broadcast(bpm:)` only for `.live` snapshots where `hrIsFromWatch == true` and BPM is in `20...250`.
- `BLEHeartRateBroadcaster` does not initialize `CBPeripheralManager` until a ride needs it (no Bluetooth prompt before the first ride), tracks subscribers by `UUID`, sends a 1 Hz keepalive only while subscribed with a valid value, and does not auto-resume advertising in `willRestoreState`.
- In DEBUG simulator builds only, `SimulatorCompanionTransport` substitutes WatchConnectivity for Workout Mirroring (paired simulators cannot mirror).

## Data model & persistence
| Store | Key / item | Owner | Format |
|---|---|---|---|
| UserDefaults (watch) | `heartRateSource` | `HeartRateSource` | `"auto"`, `"bike"` (Equipment, legacy raw value), `"watch"` |
| | `distanceUnit` | `AppSettings` | `"miles"` / `"kilometers"` |
| | `calorieSource` | `AppSettings` | `"power"` (default) / `"appleWatch"` / `"equipment"` |
| | `workoutSaveMode` | `AppSettings` | `"askEveryTime"` / `"autoSave"` |
| | `lastWorkoutType` | `AppSettings` | `"indoorCycle"` / `"indoorRun"` / `"indoorWalk"` / `"indoorRow"` |
| | `fitExportEnabled`, `stravaSyncEnabled` | `@AppStorage` | Bool |
| | `bikeMetricsLayout`, `treadmillMetricsLayout`, `rowerMetricsLayout` | `WorkoutMetricsLayout` | `[String]` (4 raw values) |
| | `trustedBLEDevices` | `TrustedDeviceStore` | JSON `[TrustedDevice]` |
| | `powerZoneContext` | `AppSettings.powerZoneContext` | JSON `PowerZoneContext` v1 |
| UserDefaults (iPhone) | `broadcastHeartRateEnabled` | `CompanionSession` | Bool (default `true`, rides only) |
| App Group `$(CAPOWHR_APP_GROUP)` | `lastWorkoutType` | `AppSettings` / complication | same raw values |
| Keychain `com.capowhr.strava` | Strava OAuth tokens & athlete ID | `StravaAuthManager` | strings |
| HealthKit (watch write) | workout, `heartRate`, `cyclingPower`, `cyclingCadence`, `activeEnergyBurned`, `distanceCycling`, `distanceWalkingRunning`, `cyclingSpeed`, `runningSpeed`, `walkingSpeed` | `HealthKitManager` | HK samples |
| WatchConnectivity | `powerZoneContext` | iPhone → watch | JSON `PowerZoneContext` |
| Workout Mirroring | `LiveRideSnapshot` v1 (`hrIsFromWatch` optional) | watch → iPhone, 1 Hz | JSON |
| Files | `Documents/BLELogs/ble-session-<ts>.jsonl`, `tmp/CaPowHr-<epoch>.fit` | `BluetoothLogManager`, `FITExporter` | JSONL / FIT |

## External APIs / protocols
- **BLE Central (watch):** FTMS `0x1826` (`0x2AD2`, `0x2ACD`, `0x2AD1`, `0x2AD9`, `0x2ADA`), Cycling Power `0x1818` (`0x2A63`), CSC `0x1816` (`0x2A5B`). Spec in `FTMS_v1.0.pdf`.
- **BLE Peripheral (iPhone):** Heart Rate Service `0x180D`, Measurement `0x2A37` (`.notify`, `.read`), Body Sensor Location `0x2A38` (`0x02` Wrist).
- **Strava (watch):** Optional OAuth (`capowhr://strava-callback`) and manual activity upload via `Secrets.local.xcconfig`.
- **Background modes:** Watch `bluetooth-central` + `workout-processing`; iPhone `bluetooth-peripheral`.

## Build / verify
- macOS: `scripts/verify.sh` (watch build + iOS build + unit tests; `VERIFY_UI=1` adds UI tests; override simulators with `VERIFY_DEST` / `VERIFY_IOS_DEST`).
- Linux: `swiftc -typecheck` on pure `Foundation`-only `Shared/` files, `swiftc -parse` on Apple-framework files, `xmllint --noout` on plists/entitlements, `bash -n scripts/verify.sh`.
- See `AGENTS.md` for standing rules and `STATE.md` for current branch status.
