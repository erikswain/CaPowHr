//
//  BuildInfo.swift
//  Shared between the iOS companion, watch app, and watch test target.
//
//  Build stamp displayed on both iPhone and Apple Watch so you can tell at a
//  glance which commit is installed on each device.
//

import Foundation

enum BuildInfo {
    /// Marketing version from the app's Info.plist (`CFBundleShortVersionString`).
    static let marketingVersion: String = {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.0"
    }()

    /// Monotonic build number matching the commit count on this branch.
    static let buildNumber: Int = 116

    /// Short commit/build label shown in the UI footer on iPhone and Watch.
    static var displayString: String {
        "v\(marketingVersion) (b\(buildNumber))"
    }
}
