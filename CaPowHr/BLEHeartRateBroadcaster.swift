//
//  BLEHeartRateBroadcaster.swift
//  CaPowHr (iOS companion)
//
//  Advertises the iPhone as a standard Bluetooth LE Heart Rate Monitor
//  (0x180D / 0x2A37 / 0x2A38) using Apple Watch HR mirrored from CaPowHr
//  Watch App. Only runs during active rides when enabled — no idle
//  advertising and no Live Activity.
//
//  Adapted from HeartRateBroadcaster (MIT License, Copyright (c) 2026 M.P. / atsignhandle llc).
//

import CoreBluetooth
import Foundation

final class BLEHeartRateBroadcaster: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle
        case poweredOff
        case unauthorized
        case unsupported
        case advertising
        case connected(count: Int)
        case failed(String)

        var displayText: String {
            switch self {
            case .idle: return "Off"
            case .poweredOff: return "Bluetooth off"
            case .unauthorized: return "Bluetooth permission denied"
            case .unsupported: return "Bluetooth unavailable"
            case .advertising: return "Advertising"
            case .connected(let count):
                return count == 1 ? "Connected (1 device)" : "Connected (\(count) devices)"
            case .failed(let message): return "Error: \(message)"
            }
        }
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var isWaitingForWatchHR: Bool = false
    @Published private(set) var lastBroadcastBpm: Int?

    var subscriberCount: Int { subscribers.count }

    private var advertisedName: String
    private var manager: CBPeripheralManager?
    private var service: CBMutableService?
    private var measurement: CBMutableCharacteristic?
    private var serviceAdded = false
    private var isAdvertising = false
    private var wantsToAdvertise = false

    /// Tracked by central identifier so resubscribes (common on Android/Peloton
    /// reconnects) never drift the subscriber count.
    private var subscribers: Set<UUID> = []

    private var latestFrame: Data = HeartRateFrame.encode(bpm: 0)
    private var hasValue = false
    private var hasPendingFrame = false

    /// Standard HR straps notify at ~1 Hz even when BPM is unchanged; silent
    /// notify streams cause head units and tablets to show "--" or drop.
    private var keepalive: DispatchSourceTimer?
    private static let keepaliveInterval: TimeInterval = 1.0

    init(advertisedName: String = HeartRateBroadcastPolicy.defaultAdvertisedName) {
        self.advertisedName = HeartRateBroadcastPolicy.advertisedName(advertisedName)
        super.init()
    }

    deinit {
        stopKeepalive()
    }

    /// Drives the broadcaster from the pure `HeartRateBroadcastPolicy`.
    func apply(_ decision: HeartRateBroadcastDecision) {
        switch decision {
        case .stopped:
            isWaitingForWatchHR = false
            stop()
        case .waitingForWatchHR:
            isWaitingForWatchHR = true
            clearValue()
            start()
        case .broadcast(let bpm):
            isWaitingForWatchHR = false
            start()
            update(bpm: bpm)
        }
    }

    private func prepareIfNeeded() {
        guard manager == nil else { return }
        let restoreID = (Bundle.main.bundleIdentifier ?? "capowhr") + ".hr-broadcaster"
        manager = CBPeripheralManager(
            delegate: self,
            queue: nil,
            options: [CBPeripheralManagerOptionRestoreIdentifierKey: restoreID]
        )
    }

    private func start() {
        wantsToAdvertise = true
        prepareIfNeeded()
        guard let manager, manager.state == .poweredOn else { return }
        if serviceAdded {
            if !isAdvertising {
                restartAdvertising()
            }
        } else {
            addServiceIfNeeded()
        }
    }

    private func stop() {
        wantsToAdvertise = false
        hasValue = false
        hasPendingFrame = false
        lastBroadcastBpm = nil
        stopKeepalive()
        if isAdvertising {
            manager?.stopAdvertising()
            isAdvertising = false
        }
        subscribers.removeAll()
        if let manager, let mapped = mappedState(manager.state) {
            status = mapped
        } else {
            status = .idle
        }
    }

    private func update(bpm: Int) {
        latestFrame = HeartRateFrame.encode(bpm: bpm)
        hasValue = true
        lastBroadcastBpm = bpm
        sendLatest()
        startKeepaliveIfNeeded()
    }

    private func clearValue() {
        hasValue = false
        hasPendingFrame = false
        lastBroadcastBpm = nil
        stopKeepalive()
    }

    private func addServiceIfNeeded() {
        guard let manager, !serviceAdded else { return }
        let measurementChar = CBMutableCharacteristic(
            type: CBUUID(string: HeartRateFrame.UUIDString.measurement),
            properties: [.notify, .read],
            value: nil,
            permissions: [.readable]
        )
        let locationChar = CBMutableCharacteristic(
            type: CBUUID(string: HeartRateFrame.UUIDString.bodySensorLocation),
            properties: [.read],
            value: HeartRateFrame.bodySensorLocationWrist,
            permissions: [.readable]
        )
        let hrService = CBMutableService(
            type: CBUUID(string: HeartRateFrame.UUIDString.heartRateService),
            primary: true
        )
        hrService.characteristics = [measurementChar, locationChar]
        measurement = measurementChar
        service = hrService
        manager.add(hrService)
    }

    private func restartAdvertising() {
        guard let manager, manager.state == .poweredOn, serviceAdded else { return }
        manager.stopAdvertising()
        manager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: HeartRateFrame.UUIDString.heartRateService)],
            CBAdvertisementDataLocalNameKey: advertisedName
        ])
        isAdvertising = true
        status = subscribers.isEmpty ? .advertising : .connected(count: subscribers.count)
    }

    private func startKeepaliveIfNeeded() {
        guard keepalive == nil, !subscribers.isEmpty, hasValue else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + Self.keepaliveInterval,
            repeating: Self.keepaliveInterval,
            leeway: .milliseconds(100)
        )
        source.setEventHandler { [weak self] in
            self?.sendLatest()
        }
        keepalive = source
        source.resume()
    }

    private func stopKeepalive() {
        keepalive?.cancel()
        keepalive = nil
    }

    private func sendLatest() {
        guard let manager, let measurement, !subscribers.isEmpty, hasValue else { return }
        let sent = manager.updateValue(latestFrame, for: measurement, onSubscribedCentrals: nil)
        hasPendingFrame = !sent
    }

    private func mappedState(_ cbState: CBManagerState) -> Status? {
        switch cbState {
        case .poweredOff: return .poweredOff
        case .unauthorized: return .unauthorized
        case .unsupported: return .unsupported
        case .poweredOn: return nil
        default: return .idle
        }
    }
}

extension BLEHeartRateBroadcaster: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if let mapped = mappedState(peripheral.state) {
            isAdvertising = false
            serviceAdded = false
            subscribers.removeAll()
            stopKeepalive()
            status = mapped
            return
        }
        if wantsToAdvertise {
            serviceAdded ? restartAdvertising() : addServiceIfNeeded()
        } else {
            status = .idle
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            status = .failed(error.localizedDescription)
            return
        }
        serviceAdded = true
        if wantsToAdvertise {
            restartAdvertising()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        subscribers.insert(central.identifier)
        status = .connected(count: subscribers.count)
        sendLatest()
        startKeepaliveIfNeeded()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribers.remove(central.identifier)
        if subscribers.isEmpty {
            stopKeepalive()
        }
        status = subscribers.isEmpty
            ? (isAdvertising ? .advertising : .idle)
            : .connected(count: subscribers.count)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        let measurementUUID = CBUUID(string: HeartRateFrame.UUIDString.measurement)
        guard request.characteristic.uuid == measurementUUID, hasValue else {
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }
        request.value = latestFrame
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        if hasPendingFrame {
            sendLatest()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        guard let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] else { return }
        let measurementUUID = CBUUID(string: HeartRateFrame.UUIDString.measurement)
        for restored in services {
            guard let match = restored.characteristics?.first(where: { $0.uuid == measurementUUID }) as? CBMutableCharacteristic else {
                continue
            }
            service = restored
            measurement = match
            serviceAdded = true
            break
        }
        // Do not auto-resume advertising here; `CompanionSession` turns it on
        // only when an active ride is present and the toggle is enabled.
        if !wantsToAdvertise {
            peripheral.stopAdvertising()
            isAdvertising = false
        }
    }
}
