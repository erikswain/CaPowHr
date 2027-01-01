//
//  HeartRateFrame.swift
//  Shared between the iOS companion and the watch test target.
//
//  Encoder for the Bluetooth SIG Heart Rate Measurement characteristic (0x2A37)
//  inside the Heart Rate Service (0x180D).
//
//  Adapted from HeartRateBroadcaster (MIT License, Copyright (c) 2026 M.P. / atsignhandle llc).
//

import Foundation

enum HeartRateFrame {
    /// Standard 16-bit Bluetooth SIG UUIDs (`CBUUID(string:)` accepts these).
    enum UUIDString {
        static let heartRateService = "180D"
        static let measurement = "2A37"
        static let bodySensorLocation = "2A38"
        /// Grupetto's built-in inbound BLE HR service (not advertised in the primary packet;
        /// discovered on the existing FTMS/CP connection).
        static let grupettoHeartRateService = "7A4C0001-8C3D-4E5B-9F12-3A6B7C8D9E0F"
        static let grupettoHeartRateWrite = "7A4C0002-8C3D-4E5B-9F12-3A6B7C8D9E0F"
    }

    /// Valid BPM range enforced by Grupetto's `HeartRateInputService`.
    static let grupettoValidRange = 25...250

    /// `0x2A38` Body Sensor Location: `0x02` = Wrist.
    /// Some head-unit and tablet firmware expects this characteristic to exist.
    static let bodySensorLocationWrist = Data([0x02])

    /// Encodes BPM using the minimal Heart Rate Measurement payload:
    /// - flags `0x00` + `UInt8` for 0...255
    /// - flags `0x01` + `UInt16` little-endian for 256...65535
    static func encode(bpm: Int) -> Data {
        let clamped = max(0, min(bpm, 65535))
        if clamped <= 255 {
            return Data([0x00, UInt8(clamped)])
        }
        return Data([0x01, UInt8(clamped & 0xFF), UInt8((clamped >> 8) & 0xFF)])
    }

    /// Encodes a Watch BPM for Grupetto's `7A4C0002` characteristic, returning
    /// `nil` if the value is non-finite or outside `grupettoValidRange`.
    static func encodeGrupetto(bpm: Double) -> Data? {
        guard bpm.isFinite else { return nil }
        let rounded = Int(bpm.rounded())
        guard grupettoValidRange.contains(rounded) else { return nil }
        return encode(bpm: rounded)
    }
}
