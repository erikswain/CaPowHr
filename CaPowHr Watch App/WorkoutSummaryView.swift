import SwiftUI

struct WorkoutControlsView: View {
    @ObservedObject var workoutManager: WorkoutManager
    var onStop: () -> Void

    /// Stop ends the HKWorkoutSession, which cannot be resumed, so a mis-tap on a
    /// small screen loses the ride. Confirm first. Recording continues while the
    /// dialog is up, so cancelling costs nothing.
    @State private var isConfirmingStop = false

    var body: some View {
        VStack(spacing: 6) {
            if workoutManager.isConnectingDuringWorkout {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.8)
                    Text("Connecting sensors…")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 6) {
                Button(workoutManager.isWorkoutPaused ? "Resume" : "Pause") {
                    if workoutManager.isWorkoutPaused {
                        workoutManager.resumeWorkout()
                    } else {
                        workoutManager.pauseWorkout()
                    }
                }
                .font(.caption)
                .foregroundColor(.yellow)

                Button("Lap") {
                    workoutManager.recordLap()
                }
                .font(.caption)
                .foregroundColor(.blue)

                Button("Stop") {
                    isConfirmingStop = true
                }
                .font(.caption)
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.red)
                .cornerRadius(8)
            }
        }
        // An alert rather than a confirmationDialog: on watchOS a dialog's .cancel
        // button is swallowed by the sheet's own Close affordance, leaving "End
        // Workout" as the only labelled choice - the opposite of what this is for.
        .alert("End Workout?", isPresented: $isConfirmingStop) {
            Button("Keep Going", role: .cancel) {}
            Button("End Workout", role: .destructive) { onStop() }
        } message: {
            Text("Recording will stop and cannot be resumed.")
        }
    }

}

struct WorkoutSummaryView: View {
    let summary: WorkoutSummaryData
    @ObservedObject var stravaUploader: StravaUploader
    var onSave: () -> Void
    var onDiscard: () -> Void
    @AppStorage(AppSettings.fitExportEnabledKey) private var fitExportEnabled: Bool = false
    @State private var fitExportURL: URL?
    @State private var exportError: String?

    private var statColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text("Summary")
                    .font(.headline)
                    .fontWeight(.bold)

                LazyVGrid(columns: statColumns, spacing: 6) {
                    summaryCard("Duration", DurationFormatter.hoursMinutesSeconds(summary.durationSeconds))
                    summaryCard("Distance", formattedDistance)
                    if let hr = summary.averageHeartRate, hr > 0 {
                        summaryCard("Avg HR", "\(Int(hr)) bpm")
                    }
                    if let power = summary.averagePower, power > 0 {
                        summaryCard("Avg Power", "\(Int(power)) W")
                    }
                    if let cadence = summary.averageCadence, cadence > 0 {
                        summaryCard("Cadence", "\(Int(cadence)) rpm")
                    }
                    if !summary.laps.isEmpty {
                        summaryCard("Laps", "\(summary.laps.count)")
                    }
                }

                if summary.isDisplayOnlyMode {
                    Text("Display-only — not saved to Health.")
                        .font(.caption2)
                        .foregroundColor(.orange)
                        .multilineTextAlignment(.center)
                }

                if fitExportEnabled {
                    if let exportError {
                        Text(exportError)
                            .font(.caption2)
                            .foregroundColor(.red)
                    }

                    HStack(spacing: 6) {
                        Button("Export FIT") {
                            exportFIT()
                        }
                        .font(.caption2)
                        .buttonStyle(.bordered)

                        if let fitExportURL {
                            ShareLink(item: fitExportURL) {
                                Text("Share")
                                    .font(.caption2)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    Button(role: .destructive) {
                        onDiscard()
                    } label: {
                        Text("Discard")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        onSave()
                    } label: {
                        Text("Save")
                            .font(.footnote.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var formattedDistance: String {
        let formatted = DistanceFormatter.formatDistance(summary.distanceMeters)
        return "\(formatted.value) \(formatted.unit)"
    }

    private func summaryCard(_ title: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .padding(.horizontal, 4)
        .background(Color.gray.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
    }

    private func exportFIT() {
        do {
            fitExportURL = try FITExporter.exportWorkout(summary)
            exportError = nil
        } catch {
            exportError = error.localizedDescription
        }
    }
}

#if DEBUG
#Preview {
    WorkoutSummaryView(
        summary: WorkoutSummaryData(
            workoutType: .indoorCycle,
            durationSeconds: 1800,
            distanceMeters: 15000,
            averageHeartRate: 142,
            averagePower: 210,
            averageCadence: 88,
            laps: [],
            isDisplayOnlyMode: false,
            startDate: Date().addingTimeInterval(-1800)
        ),
        stravaUploader: StravaUploader(authManager: StravaAuthManager()),
        onSave: {},
        onDiscard: {}
    )
}
#endif
