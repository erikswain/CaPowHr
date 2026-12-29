# CaPowHr — Product Requirements (fork)

Personal fork (`erikswain/CaPowHr`) of `lmmulcahy/CaPowHr`, combining clean app
slices from `anishp55/CaPowHr` with an iPhone BLE Heart Rate broadcaster so Apple
Watch heart rate syncs back to Peloton / `doudar/grupetto` without modifying
Grupetto.

## Problem
Indoor workouts on Bluetooth gym equipment (Peloton via `doudar/grupetto`, smart
bikes, treadmills, rowers) produce accurate power, cadence, speed, and distance
that don't reach Apple Health on their own. Conversely, Peloton / Grupetto can't
directly read an Apple Watch's heart rate over BLE because watchOS doesn't
support `CBPeripheralManager`.

## Goals
1. **Record accurate indoor workouts on Apple Watch** (`CaPowHr Watch App`, watchOS 11.5+) directly from BLE equipment (FTMS `0x1826`, Cycling Power `0x1818`, CSC `0x1816`) into Apple Health — including HR, power, cadence, speed (`cyclingSpeed` / `runningSpeed` / `walkingSpeed`), distance, and active energy.
2. **Power owns cycling calories by default** (`calorie-fix`, `1004 J/kcal`), with Apple Watch estimate (requiring Active/Basal Energy read access) and Equipment counter as user-selectable options.
3. **Provide an iPhone companion app** (`CaPowHr`, iOS 18.0+) using HealthKit Workout Mirroring (`1 Hz` `LiveRideSnapshot`) to show live metrics, HR/power zone graphs (watchOS 27+), and allow starting workouts on the watch.
4. **Broadcast Apple Watch HR over standard BLE `0x180D`** (`BLEHeartRateBroadcaster`, `0x2A37`, `0x2A38` Wrist) from the iPhone companion during active rides, so Peloton / `doudar/grupetto` (and other BLE HR consumers) receive live HR like a normal chest strap:
   - Rides-only: no idle advertising, no Bluetooth prompt before the first ride, and **no Live Activity**.
   - Echo-loop safe: only forwards HR explicitly tagged `hrIsFromWatch == true`, never FTMS (`0x2AD2`) equipment HR.
5. **Preserve watch-only resilience:** rides started without the iPhone nearby still record and save normally.
6. **Keep daily-use extras:** Ride/Run/Walk/Row, trusted-device auto-reconnect, pause/resume, manual laps, customizable 4-metric watch layouts, opt-in FIT export, optional on-watch Strava upload, complication quick-start, and share-sheet BLE log capture.

## Non-goals
- Modifying `doudar/grupetto` or adding custom FTMS opcodes.
- ANT+ support (no ANT+ radio on Apple devices; no extra bridge hardware).
- DirCon or a live time-series database for heart rate transport.
- A persistent/idle Live Activity or always-on background BLE advertising.
- Replacing CaPowHr with an app that omits cycling power/cadence/speed/distance in Apple Health.
- Accounts, analytics, telemetry, ads, or third-party dependencies.
- App Store submission packaging (this is a personal fork signed via `Config/Identity.local.xcconfig`).

## Success criteria
- `scripts/verify.sh` builds both watchOS and iOS targets and passes all unit tests on macOS.
- On real hardware (Apple Watch + iPhone + Peloton / `doudar/grupetto`):
  - No BLE advertising, Bluetooth prompt, or Live Activity before a ride starts.
  - Pairing `CaPowHr` from the Peloton / Grupetto HR monitor menu streams live BPM cleanly and stops cleanly when the ride ends.
  - With `Heart Rate Source = Auto`, Watch HR updates continuously without an echo-loop freeze.
  - Saved indoor rides include realistic Move-ring active energy (`calorie-fix`) and `cyclingSpeed` samples in Apple Health.
