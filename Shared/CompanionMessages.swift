//
//  CompanionMessages.swift
//  Shared between the iOS companion and the watch app.
//
//  WatchConnectivity message keys shared by both targets.
//

import Foundation

enum CompanionMessages {
    /// Sent by the Watch when the user dismisses the pending FTMS sensor picker
    /// without starting a companion-initiated workout.
    static let startCancelledKey = "startCancelled"
}
