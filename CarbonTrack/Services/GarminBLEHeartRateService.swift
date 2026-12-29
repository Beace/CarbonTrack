@preconcurrency import CoreBluetooth
import Foundation
import Observation
import os

/// Real-time 1Hz Bluetooth Low Energy Heart Rate Receiver (`Heart Rate Service 0x180D` / `Measurement 0x2A37`)
/// for Garmin Forerunner 255 (`心率推送` / Broadcast Heart Rate).
@Observable
final class GarminBLEHeartRateService: NSObject {
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.beace.carbontrack", category: "GarminBLEHR")

    static let heartRateServiceUUID = CBUUID(string: "180D")
    static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    static let deviceInfoServiceUUID = CBUUID(string: "180A")
    static let batteryServiceUUID = CBUUID(string: "180F")
    nonisolated private static let savedPeripheralKey = "carbontrack.ble_hr_peripheral_uuid"

    // MARK: - Observable Live Telemetry State

    var liveBPM: Int? = nil
    var latestRRIntervalMs: Int? = nil
    var connectedDeviceName: String? = nil
    var isScanningOrConnecting: Bool = false
    var isBluetoothUnauthorized: Bool = false
    var liveRecentSeries: [Double] = []
    var lastPacketTimestamp: Date? = nil

    var isStreamingLive: Bool {
        guard let bpm = liveBPM, bpm > 25, let last = lastPacketTimestamp else { return false }
        return Date().timeIntervalSince(last) <= 14.0
    }

    var statusSummaryText: String {
        if isBluetoothUnauthorized {
            return tr("请在系统设置中开启 CarbonTrack 蓝牙权限", "Enable Bluetooth access for CarbonTrack in Settings")
        }
        if isStreamingLive, let bpm = liveBPM {
            let name = shortDeviceLabel(connectedDeviceName)
            if let rr = latestRRIntervalMs {
                return tr("\(name) 蓝牙实时 · \(bpm) bpm (RR \(rr)ms)", "\(name) BLE Live · \(bpm) bpm (RR \(rr)ms)")
            }
            return tr("\(name) 蓝牙实时 · \(bpm) bpm", "\(name) BLE Live · \(bpm) bpm")
        }
        if let name = connectedDeviceName {
            return tr("已发现 \(shortDeviceLabel(name))，等待心率推送信号...", "Found \(shortDeviceLabel(name)), awaiting HR broadcast...")
        }
        if isScanningOrConnecting {
            return tr("正在监听手表「心率推送」(BLE 180D)...", "Listening for watch HR Broadcast (BLE 180D)...")
        }
        return tr("待机中（手表开启「心率推送」后自动秒连）", "Standby (auto-connects when watch broadcasts HR)")
    }

    // MARK: - Private CoreBluetooth Handles

    private var centralManager: CBCentralManager?
    private var activePeripheral: CBPeripheral?
    private var candidatePeripherals: [UUID: CBPeripheral] = [:]
    private var watchdogTask: Task<Void, Never>?
    private var isListeningRequested: Bool = false

    // MARK: - Public Lifecycle

    func startListening() {
        isListeningRequested = true
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: .main)
        } else if centralManager?.state == .poweredOn {
            beginDiscoveryCycle()
        }
        startWatchdogIfNeeded()
    }

    func stopListening() {
        isListeningRequested = false
        watchdogTask?.cancel()
        watchdogTask = nil
        centralManager?.stopScan()
        isScanningOrConnecting = false
    }

    func shortDeviceLabel(_ rawName: String?) -> String {
        guard let raw = rawName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return "FR255"
        }
        if raw.localizedCaseInsensitiveContains("Forerunner 255") {
            return "FR255"
        }
        if raw.localizedCaseInsensitiveContains("Forerunner ") {
            let num = raw.replacingOccurrences(of: "Forerunner ", with: "", options: .caseInsensitive)
                .split(separator: " ").first.map(String.init) ?? ""
            return num.isEmpty ? "Garmin" : "FR\(num)"
        }
        return String(raw.prefix(14))
    }

    // MARK: - 3-Tier Garmin BLE Discovery (Known UUID -> Connected 180D -> Advertising Scan + Bonded Garmin Probe)

    private func beginDiscoveryCycle() {
        guard isListeningRequested, let central = centralManager, central.state == .poweredOn else { return }

        // If already actively streaming within last 8s, nothing to re-scan
        if isStreamingLive, activePeripheral?.state == .connected {
            return
        }

        isScanningOrConnecting = true

        // Tier 1A: Check peripherals already connected at iOS system level exposing Heart Rate Service `0x180D`
        let connectedHR = central.retrieveConnectedPeripherals(withServices: [Self.heartRateServiceUUID])
        if let first = connectedHR.first {
            logger.info("Found system-connected BLE HR peripheral: \(first.name ?? "Garmin", privacy: .public)")
            connectToCandidate(first)
        }

        // Tier 1B: Check previously paired HR peripheral UUID
        if activePeripheral == nil,
           let uuidStr = UserDefaults.standard.string(forKey: Self.savedPeripheralKey),
           let savedUUID = UUID(uuidString: uuidStr)
        {
            let known = central.retrievePeripherals(withIdentifiers: [savedUUID])
            if let first = known.first {
                connectToCandidate(first)
            }
        }

        // Tier 2: Scan over-the-air for `0x180D` Heart Rate Broadcast advertisements
        central.scanForPeripherals(
            withServices: [Self.heartRateServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )

        // Tier 3: Also probe system-bonded Garmin watches (via `0x180A` / `0x180F`) in case iOS holds an existing ANCS BLE link
        if activePeripheral == nil {
            let bondedDevices = central.retrieveConnectedPeripherals(
                withServices: [Self.deviceInfoServiceUUID, Self.batteryServiceUUID]
            )
            for dev in bondedDevices where Self.looksLikeGarminWatch(dev.name) {
                logger.info("Probing bonded Garmin watch for 0x180D GATT service: \(dev.name ?? "Garmin", privacy: .public)")
                connectToCandidate(dev)
            }
        }
    }

    private static func looksLikeGarminWatch(_ name: String?) -> Bool {
        guard let lower = name?.lowercased() else { return false }
        let keywords = ["forerunner", "fr255", "garmin", "fenix", "fēnix", "venu", "epix", "instinct", "enduro", "marq"]
        return keywords.contains { lower.contains($0) }
    }

    private func connectToCandidate(_ peripheral: CBPeripheral) {
        candidatePeripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        if activePeripheral == nil || activePeripheral?.state == .disconnected {
            activePeripheral = peripheral
            connectedDeviceName = peripheral.name ?? connectedDeviceName
        }
        if peripheral.state == .connected {
            peripheral.discoverServices([Self.heartRateServiceUUID])
        } else if peripheral.state != .connecting {
            centralManager?.connect(peripheral, options: nil)
        }
    }

    private func startWatchdogIfNeeded() {
        guard watchdogTask == nil else { return }
        watchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, !Task.isCancelled, self.isListeningRequested else { break }

                // Expire stale live BPM if watch stopped broadcasting `0x2A37` (>12s silence)
                if let last = self.lastPacketTimestamp, Date().timeIntervalSince(last) > 12.5 {
                    self.liveBPM = nil
                    self.latestRRIntervalMs = nil
                }

                // Re-probe if not currently receiving live packets
                if !self.isStreamingLive, self.centralManager?.state == .poweredOn {
                    if let active = self.activePeripheral, active.state == .connected {
                        active.discoverServices([Self.heartRateServiceUUID])
                    }
                    self.beginDiscoveryCycle()
                }
            }
        }
    }

    // MARK: - Bluetooth SIG `0x2A37` Heart Rate Measurement Binary Parser

    struct ParsedHeartRatePacket: Equatable, Sendable {
        let bpm: Int
        let sensorContactDetected: Bool?
        let latestRRIntervalMs: Int?
    }

    nonisolated static func parseHeartRateMeasurement(_ data: Data) -> ParsedHeartRatePacket? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }

        let flags = bytes[0]
        let is16Bit = (flags & 0x01) != 0
        let contactBits = (flags >> 1) & 0x03
        let hasEnergyExpended = (flags & 0x08) != 0
        let hasRRIntervals = (flags & 0x10) != 0

        let sensorContact: Bool? = switch contactBits {
        case 0x02: false    // Sensor contact supported, NOT detected (off-wrist)
        case 0x03: true     // Sensor contact supported and detected
        default: nil        // Not reported by peripheral
        }

        var offset = 1
        let bpm: Int
        if is16Bit {
            guard bytes.count >= offset + 2 else { return nil }
            bpm = Int(UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8))
            offset += 2
        } else {
            bpm = Int(bytes[offset])
            offset += 1
        }

        if hasEnergyExpended {
            guard bytes.count >= offset + 2 else {
                return (25...250).contains(bpm)
                    ? ParsedHeartRatePacket(bpm: bpm, sensorContactDetected: sensorContact, latestRRIntervalMs: nil)
                    : nil
            }
            offset += 2
        }

        var latestRRMs: Int? = nil
        if hasRRIntervals {
            while bytes.count >= offset + 2 {
                let rawRR = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
                offset += 2
                if rawRR > 200 && rawRR < 2500 {
                    // Bluetooth SIG RR-Interval resolution is 1/1024 second
                    latestRRMs = Int((Double(rawRR) * 1000.0 / 1024.0).rounded())
                }
            }
        }

        guard (25...250).contains(bpm) else { return nil }
        return ParsedHeartRatePacket(
            bpm: bpm,
            sensorContactDetected: sensorContact,
            latestRRIntervalMs: latestRRMs
        )
    }

    private func handleIncomingMeasurementData(_ data: Data, from peripheral: CBPeripheral) {
        guard let parsed = Self.parseHeartRateMeasurement(data) else { return }

        if parsed.sensorContactDetected == false {
            liveBPM = nil
            latestRRIntervalMs = nil
            return
        }

        activePeripheral = peripheral
        connectedDeviceName = peripheral.name ?? connectedDeviceName ?? "FR255"
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedPeripheralKey)

        lastPacketTimestamp = Date()
        liveBPM = parsed.bpm
        if let rr = parsed.latestRRIntervalMs {
            latestRRIntervalMs = rr
        }

        liveRecentSeries.append(Double(parsed.bpm))
        if liveRecentSeries.count > 36 {
            liveRecentSeries.removeFirst(liveRecentSeries.count - 36)
        }
    }
}

// MARK: - CBCentralManagerDelegate & CBPeripheralDelegate (`queue: .main` -> MainActor)

extension GarminBLEHeartRateService: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            isBluetoothUnauthorized = false
            beginDiscoveryCycle()
        case .unauthorized:
            isBluetoothUnauthorized = true
            liveBPM = nil
            isScanningOrConnecting = false
        case .poweredOff, .resetting, .unsupported, .unknown:
            liveBPM = nil
            isScanningOrConnecting = false
        @unknown default:
            break
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        if connectedDeviceName == nil {
            connectedDeviceName = peripheral.name ?? advName
        }
        logger.info("Discovered BLE 0x180D HR broadcast from \(peripheral.name ?? advName ?? "Watch", privacy: .public)")
        connectToCandidate(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        logger.info("Connected BLE peripheral \(peripheral.name ?? "Garmin", privacy: .public)")
        connectedDeviceName = peripheral.name ?? connectedDeviceName
        peripheral.delegate = self
        peripheral.discoverServices([Self.heartRateServiceUUID])
    }

    func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        if activePeripheral?.identifier == peripheral.identifier {
            liveBPM = nil
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        logger.info("BLE peripheral disconnected: \(peripheral.name ?? "Garmin", privacy: .public)")
        if activePeripheral?.identifier == peripheral.identifier {
            liveBPM = nil
            latestRRIntervalMs = nil
        }
        if isListeningRequested, central.state == .poweredOn {
            central.connect(peripheral, options: nil)
            beginDiscoveryCycle()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let services = peripheral.services else { return }
        for service in services where service.uuid == Self.heartRateServiceUUID {
            centralManager?.stopScan()
            peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        if invalidatedServices.contains(where: { $0.uuid == Self.heartRateServiceUUID }) {
            liveBPM = nil
            latestRRIntervalMs = nil
        }
        peripheral.discoverServices([Self.heartRateServiceUUID])
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: (any Error)?
    ) {
        guard let chars = service.characteristics else { return }
        for ch in chars where ch.uuid == Self.heartRateMeasurementUUID {
            logger.info("Subscribed to live 1Hz BLE Heart Rate notifications (0x2A37)!")
            peripheral.setNotifyValue(true, for: ch)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard error == nil,
              characteristic.uuid == Self.heartRateMeasurementUUID,
              let data = characteristic.value
        else { return }
        handleIncomingMeasurementData(data, from: peripheral)
    }
}
