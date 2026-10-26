// ShinaiSensorManager.swift
// DojoGo - Bluetooth connection to an external IMU on the shinai
//
// Scans for DojoGo Sensor Protocol v1 devices (and the legacy KendoIMU test
// sketch), connects, subscribes to the data stream, and turns packets into
// canonical IMUSamples via SensorPacketDecoder → IMUPreprocessor.
// Conforms to IMUSource, so a session can record from it exactly like the
// phone's own sensors. Remembers the last sensor and reconnects to it.
//
// All CoreBluetooth callbacks arrive on the main queue.

import Foundation
import CoreBluetooth
import Combine

final class ShinaiSensorManager: NSObject, ObservableObject, IMUSource {
    static let shared = ShinaiSensorManager()

    // MARK: - UUIDs (docs/SHINAI_SENSOR_PLAN.md §5)

    static let v1Service = CBUUID(string: "B73A0001-AC3E-4731-A8D2-1C823A687F0B")
    static let v1Data = CBUUID(string: "B73A0002-AC3E-4731-A8D2-1C823A687F0B")
    static let v1Info = CBUUID(string: "B73A0003-AC3E-4731-A8D2-1C823A687F0B")
    static let v1Control = CBUUID(string: "B73A0004-AC3E-4731-A8D2-1C823A687F0B")
    static let legacyService = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    static let legacyData = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")

    // MARK: - Published state

    enum Connection: Equatable {
        case idle, scanning, connecting(String), connected(String), disconnected(String)
    }

    struct Discovered: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
        let format: SensorWireFormat
    }

    struct SensorInfo: Equatable {
        let protocolVersion: Int
        let sensorModel: String
        let sampleHz: Int
        let samplesPerPacket: Int
        let imuFound: Bool
        let accelRangeG: Int
        let gyroRangeDps: Int
        let firmware: String
    }

    struct Stats: Equatable {
        var samplesPerSec = 0
        var packetsPerSec = 0
        var droppedPackets = 0
        var truncatedPackets = 0
        var maxPacketBytes = 0
    }

    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var connection: Connection = .idle
    @Published private(set) var discovered: [Discovered] = []
    @Published private(set) var format: SensorWireFormat?
    @Published private(set) var info: SensorInfo?
    @Published private(set) var stats = Stats()
    /// Latest sample and recent |ω| (rad/s), published ~15×/s for the debug screen.
    @Published private(set) var latest: IMUSample?
    @Published private(set) var recentOmega: [Double] = []

    var isConnected: Bool {
        if case .connected = connection { return true }
        return false
    }

    var connectedName: String? {
        if case .connected(let name) = connection { return name }
        return nil
    }

    // MARK: - IMUSource

    @Published private(set) var isRecording = false
    private(set) var samples: [IMUSample] = []
    var onSample: ((IMUSample) -> Void)?

    func startRecording() {
        samples.removeAll()
        isRecording = true
    }

    func stopRecording() {
        isRecording = false
    }

    // MARK: - Private

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var decoder: SensorPacketDecoder?
    private let preprocessor = IMUPreprocessor()
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var wantsConnection = false
    private var pendingScan = false
    private var uiTimer: Timer?
    private var samplesThisSecond = 0
    private var packetsThisSecond = 0
    private var uiTicks = 0
    private var omegaBuffer: [Double] = []
    private var latestSample: IMUSample?
    private var maxPacketBytes = 0

    private static let rememberedKey = "shinai_sensor_peripheral_id"
    private static let omegaHistory = 400   // 2 s at 200 Hz

    private override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Commands

    func startScan() {
        discovered = []
        guard central.state == .poweredOn else {
            pendingScan = true
            return
        }
        connection = .scanning
        central.scanForPeripherals(withServices: [Self.v1Service, Self.legacyService],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        pendingScan = false
        if central.isScanning { central.stopScan() }
        if connection == .scanning { connection = .idle }
    }

    func connect(_ device: Discovered) {
        guard let p = peripheralsById[device.id] else { return }
        stopScan()
        connect(p)
    }

    /// Reconnect to the last sensor used, if any. Safe to call repeatedly.
    func connectRemembered() {
        guard peripheral == nil, central.state == .poweredOn,
              let idString = UserDefaults.standard.string(forKey: Self.rememberedKey),
              let id = UUID(uuidString: idString),
              let p = central.retrievePeripherals(withIdentifiers: [id]).first else { return }
        connect(p)
    }

    func disconnect(forget: Bool = false) {
        wantsConnection = false
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        if forget { UserDefaults.standard.removeObject(forKey: Self.rememberedKey) }
    }

    private func connect(_ p: CBPeripheral) {
        wantsConnection = true
        peripheral = p
        p.delegate = self
        connection = .connecting(p.name ?? "Sensor")
        central.connect(p, options: nil)
    }

    // MARK: - Stats / UI updates (decoupled from the 200 Hz stream)

    private func startUITimer() {
        uiTimer?.invalidate()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            self?.publishUI()
        }
    }

    private func publishUI() {
        recentOmega = omegaBuffer
        latest = latestSample
        uiTicks += 1
        guard uiTicks % 15 == 0 else { return }
        stats.samplesPerSec = samplesThisSecond
        stats.packetsPerSec = packetsThisSecond
        stats.droppedPackets = decoder?.droppedPackets ?? 0
        stats.truncatedPackets = decoder?.truncatedPackets ?? 0
        stats.maxPacketBytes = maxPacketBytes
        samplesThisSecond = 0
        packetsThisSecond = 0
    }

    private func handlePacket(_ data: Data) {
        guard let decoder else { return }
        let arrivalNs = Int64(Date().timeIntervalSince1970 * 1_000_000_000)
        let decoded = decoder.decode(data)
        packetsThisSecond += 1
        maxPacketBytes = max(maxPacketBytes, data.count)

        for sample in preprocessor.process(decoded, arrivalNs: arrivalNs) {
            if isRecording { samples.append(sample) }
            onSample?(sample)
            samplesThisSecond += 1
            let omega = Double((sample.gx * sample.gx + sample.gy * sample.gy + sample.gz * sample.gz).squareRoot())
            omegaBuffer.append(omega)
            latestSample = sample
        }
        if omegaBuffer.count > Self.omegaHistory {
            omegaBuffer.removeFirst(omegaBuffer.count - Self.omegaHistory)
        }
    }

    private func parseInfo(_ d: Data) {
        guard d.count >= 12 else { return }
        let b = [UInt8](d)
        let accelCounts = Double(UInt16(b[6]) | UInt16(b[7]) << 8)
        let gyroCountsX10 = Double(UInt16(b[8]) | UInt16(b[9]) << 8)
        if accelCounts > 0, gyroCountsX10 > 0 {
            decoder?.scale = SensorScale(accelCountsPerG: accelCounts, gyroCountsPerDps: gyroCountsX10 / 10)
        }
        info = SensorInfo(
            protocolVersion: Int(b[0]),
            sensorModel: b[1] == 1 ? "BMI160" : "Unknown (\(b[1]))",
            sampleHz: Int(UInt16(b[2]) | UInt16(b[3]) << 8),
            samplesPerPacket: Int(b[4]),
            imuFound: b[5] & 1 != 0,
            accelRangeG: accelCounts > 0 ? Int((32768 / accelCounts).rounded()) : 0,
            gyroRangeDps: gyroCountsX10 > 0 ? Int((327680 / gyroCountsX10).rounded()) : 0,
            firmware: "\(b[10]).\(b[11])"
        )
    }

    /// Short description for the session record (Session.deviceModel).
    var deviceDescription: String {
        switch format {
        case .dojogoV1: return "DojoGo Sensor \(info?.sensorModel ?? "") fw\(info?.firmware ?? "?")"
        case .legacy: return "KendoIMU legacy BMI160"
        case nil: return "External sensor"
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension ShinaiSensorManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        guard central.state == .poweredOn else { return }
        if pendingScan {
            pendingScan = false
            startScan()
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let format: SensorWireFormat = services.contains(Self.legacyService) ? .legacy : .dojogoV1
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Sensor"
        peripheralsById[peripheral.identifier] = peripheral
        let entry = Discovered(id: peripheral.identifier, name: name, rssi: RSSI.intValue, format: format)
        if let i = discovered.firstIndex(where: { $0.id == entry.id }) {
            discovered[i] = entry
        } else {
            discovered.append(entry)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.rememberedKey)
        peripheral.discoverServices([Self.v1Service, Self.legacyService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connection = .disconnected(peripheral.name ?? "Sensor")
        self.peripheral = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        uiTimer?.invalidate()
        connection = .disconnected(peripheral.name ?? "Sensor")
        if wantsConnection {
            // Dropped (out of range, power): CoreBluetooth reconnects when it reappears
            connection = .connecting(peripheral.name ?? "Sensor")
            central.connect(peripheral, options: nil)
        } else {
            self.peripheral = nil
            format = nil
            info = nil
            decoder = nil
        }
    }
}

// MARK: - CBPeripheralDelegate

extension ShinaiSensorManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            if service.uuid == Self.v1Service {
                peripheral.discoverCharacteristics([Self.v1Data, Self.v1Info, Self.v1Control], for: service)
            } else if service.uuid == Self.legacyService {
                peripheral.discoverCharacteristics([Self.legacyData], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let format: SensorWireFormat = service.uuid == Self.legacyService ? .legacy : .dojogoV1
        self.format = format
        decoder = SensorPacketDecoder(format: format)
        preprocessor.reset()
        stats = Stats()
        maxPacketBytes = 0
        omegaBuffer.removeAll()

        for c in service.characteristics ?? [] {
            switch c.uuid {
            case Self.v1Info:
                peripheral.readValue(for: c)
            case Self.v1Control:
                // Fit the batch to the negotiated MTU (header 8 + 14 per sample)
                let payload = peripheral.maximumWriteValueLength(for: .withoutResponse)
                let batch = UInt8(max(1, min(8, (payload - 8) / 14)))
                if batch < 8 {
                    peripheral.writeValue(Data([0x01, batch]), for: c, type: .withResponse)
                }
            case Self.v1Data, Self.legacyData:
                peripheral.setNotifyValue(true, for: c)
            default:
                break
            }
        }
        connection = .connected(peripheral.name ?? "Sensor")
        startUITimer()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value else { return }
        switch characteristic.uuid {
        case Self.v1Data, Self.legacyData: handlePacket(data)
        case Self.v1Info: parseInfo(data)
        default: break
        }
    }
}
