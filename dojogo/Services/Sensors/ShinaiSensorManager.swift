// ShinaiSensorManager.swift
// DojoGo - Bluetooth connection to the IMUs on the shinai (up to two)
//
// Scans for DojoGo Sensor Protocol v1 devices and the KendoIMU test sketch,
// connects, and turns each sensor's packets into canonical IMUSamples via its
// own SensorPacketDecoder → IMUPreprocessor (each controller has its own clock).
//
// Two sensors, each with a ROLE taken from its advertised name:
//   any name containing "tsuka" → tsuka; anything else (KendoIMU_tsuba_3F2A,
//   or the older plain "KendoIMU") → tsuba. See firmware/kendoIMU.
// The KendoIMU sketch doesn't say its accel range, so the app measures it:
// gravity reads 16384 counts at ±2 g, 2048 at ±16 g. The first ~0.3 s after
// connecting is used for that (the median, snapped to ±2/4/8/16 g); samples
// are only processed once the range is known. A name containing "16g" skips it.
//
// TSUBA is the MAIN sensor: a sensor session needs it, and swing/strike
// detection runs on it. TSUKA is OPTIONAL, for better trajectory
// reconstruction: if it's connected when a session starts, the session is a
// two-sensor session (`sessionRoles`); if it drops mid-session, the session
// carries on with the tsuba alone. Both raw streams go to a SensorRawRecorder file.
// Aligning the two clocks (gyro matching, docs/SHINAI_SENSOR_PLAN.md) is not
// built yet: each sensor is only mapped onto the phone clock by arrival time.
//
// Conforms to IMUSource, so a session can record from it like the phone.
// Remembers each role's sensor and reconnects. CoreBluetooth calls arrive on main.

import Foundation
import CoreBluetooth
import Combine
import QuartzCore

enum SensorRole: String, CaseIterable, Identifiable {
    case tsuba, tsuka
    var id: String { rawValue }
    var label: String { rawValue.uppercased() }

    static func from(name: String) -> SensorRole {
        name.lowercased().contains("tsuka") ? .tsuka : .tsuba
    }
}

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

    struct Discovered: Identifiable, Equatable {
        let id: UUID
        let name: String
        let rssi: Int
        let format: SensorWireFormat
        var role: SensorRole { SensorRole.from(name: name) }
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
        /// Samples received per phone second.
        var samplesPerSec = 0
        var packetsPerSec = 0
        /// Rate by the sensor's own clock: what it actually sampled.
        var deviceHz = 0.0
        /// Longest wait between two packets in the last second (BLE bunching).
        var maxGapMs = 0.0
        var droppedPackets = 0
        var missingSamples = 0
        var truncatedPackets = 0
        var clippedSamples = 0
        var maxPacketBytes = 0
        /// Samples per packet (0 = the older one-sample sketch).
        var batchSize = 0
    }

    enum LinkState: Equatable { case connecting, connected, reconnecting }

    /// What the UI shows for one sensor.
    struct LinkStatus: Equatable {
        var id: UUID
        var name: String
        var state: LinkState
        var format: SensorWireFormat?
        var info: SensorInfo?
        /// nil while the app is still measuring it.
        var accelRangeG: Int?
        var stats = Stats()
        var latest: IMUSample?
        /// Recent |ω| (rad/s), last 2 s.
        var recentOmega: [Double] = []
    }

    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var isScanning = false
    @Published private(set) var discovered: [Discovered] = []
    @Published private(set) var status: [SensorRole: LinkStatus] = [:]
    @Published private(set) var isRawRecording = false
    @Published private(set) var rawSampleCount = 0
    @Published private(set) var recordings: [URL] = SensorRawRecorder.recordings()

    /// Ready for a session: the main (tsuba) sensor is connected. The tsuka is optional.
    var isConnected: Bool { isConnected(.tsuba) }

    /// Any sensor connected (the test screen shows traces for either).
    var anyConnected: Bool { status.values.contains { $0.state == .connected } }

    func isConnected(_ role: SensorRole) -> Bool { status[role]?.state == .connected }

    /// Only the tsuka is connected: it can be tested, but sessions need the tsuba.
    var onlyOptionalConnected: Bool { isConnected(.tsuka) && !isConnected(.tsuba) }

    /// Sensors in the current session, fixed at its start: [.tsuba] or [.tsuba, .tsuka].
    private(set) var sessionRoles: [SensorRole] = []

    var connectedName: String? {
        let names = SensorRole.allCases.compactMap { r in isConnected(r) ? status[r]?.name : nil }
        return names.isEmpty ? nil : names.joined(separator: " + ")
    }

    /// e.g. "TSUBA 198 Hz · TSUKA 197 Hz"
    var summary: String {
        SensorRole.allCases.compactMap { r in
            isConnected(r) ? "\(r.label) \(status[r]?.stats.samplesPerSec ?? 0) Hz" : nil
        }.joined(separator: " · ")
    }

    // MARK: - IMUSource (primary sensor)

    @Published private(set) var isRecording = false
    private(set) var samples: [IMUSample] = []
    var onSample: ((IMUSample) -> Void)?

    func startRecording() {
        samples.removeAll()
        sessionRoles = SensorRole.allCases.filter { isConnected($0) }
        isRecording = true
        startRawRecording(label: "session")
    }

    func stopRecording() {
        isRecording = false
        stopRawRecording()
    }

    // MARK: - Raw recording (both sensors)

    func startRawRecording(label: String = "test") {
        recorder.start(label: label)
        for link in links.values where link.decoder != nil && link.rangeKnown { describe(link) }
        isRawRecording = recorder.isRecording
        rawSampleCount = 0
    }

    func stopRawRecording() {
        guard recorder.isRecording else { return }
        recorder.stop()
        isRawRecording = false
        recordings = SensorRawRecorder.recordings()
    }

    func deleteRecording(_ url: URL) {
        SensorRawRecorder.delete(url)
        recordings = SensorRawRecorder.recordings()
    }

    var rawRecordingStartedAt: Date? { recorder.isRecording ? recorder.startedAt : nil }

    // MARK: - Private

    /// One connected (or connecting) sensor.
    private final class Link {
        let peripheral: CBPeripheral
        let name: String
        let role: SensorRole
        var state: LinkState = .connecting
        var wantsConnection = true
        var format: SensorWireFormat?
        var decoder: SensorPacketDecoder?
        let preprocessor = IMUPreprocessor()
        var info: SensorInfo?

        var stats = Stats()
        var samplesThisSecond = 0
        var packetsThisSecond = 0
        var clipped = 0
        var maxPacketBytes = 0
        var lastArrival: CFTimeInterval?
        var maxGapThisSecond = 0.0
        var firstDeviceUsThisSecond: UInt64?
        var lastDeviceUsThisSecond: UInt64?
        var omega: [Double] = []
        var latest: IMUSample?

        init(peripheral: CBPeripheral, name: String, role: SensorRole) {
            self.peripheral = peripheral
            self.name = name
            self.role = role
        }

        /// Measured from gravity at rest (KendoIMU sketch). Kept across reconnects.
        var detectedRangeG: Int?
        var rangeProbe: [Double] = []

        var rangeKnown: Bool {
            info != nil || format == .dojogoV1 || name.lowercased().contains("16g") || detectedRangeG != nil
        }

        var accelRangeG: Int {
            if let info { return info.accelRangeG }
            if format == .dojogoV1 || name.lowercased().contains("16g") { return 16 }
            return detectedRangeG ?? 2
        }

        /// Median |accel| in counts over the first samples ≈ 1 g → the range, snapped to 2/4/8/16 g.
        func probeRange(_ samples: [DecodedSample]) -> Bool {
            for d in samples {
                let a = d.rawCounts[3...5].map { Double($0) }
                rangeProbe.append((a[0] * a[0] + a[1] * a[1] + a[2] * a[2]).squareRoot())
            }
            guard rangeProbe.count >= 60 else { return false }
            let median = rangeProbe.sorted()[rangeProbe.count / 2]
            let measured = 32768 / max(median, 1)
            detectedRangeG = [2, 4, 8, 16].min { abs(log2(Double($0) / measured)) < abs(log2(Double($1) / measured)) }
            rangeProbe.removeAll()
            return true
        }

        var scale: SensorScale {
            SensorScale(accelCountsPerG: 32768 / Double(accelRangeG), gyroCountsPerDps: 16.4)
        }
    }

    private var central: CBCentralManager!
    private var links: [UUID: Link] = [:]
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var pendingScan = false
    private var uiTimer: Timer?
    private var uiTicks = 0
    private let recorder = SensorRawRecorder()

    private static let rememberedKey = "shinai_sensor_peripherals_v2"   // [role: [id, name]]
    private static let omegaHistory = 400   // 2 s at 200 Hz

    private override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    private func link(for role: SensorRole) -> Link? {
        links.values.first { $0.role == role }
    }

    // MARK: - Commands

    func startScan() {
        guard central.state == .poweredOn else {
            pendingScan = true
            return
        }
        isScanning = true
        central.scanForPeripherals(withServices: [Self.v1Service, Self.legacyService],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func stopScan() {
        pendingScan = false
        if central.isScanning { central.stopScan() }
        isScanning = false
    }

    /// Connects a found sensor into its role, replacing whichever sensor had that role.
    func connect(_ device: Discovered) {
        guard let p = peripheralsById[device.id], links[p.identifier] == nil else { return }
        if let old = link(for: device.role) { drop(old, forget: true) }
        connect(p, name: device.name, role: device.role)
    }

    /// Reconnect each role's last sensor, if any. Safe to call repeatedly.
    func connectRemembered() {
        guard central.state == .poweredOn else { return }
        let remembered = UserDefaults.standard.dictionary(forKey: Self.rememberedKey) as? [String: [String]] ?? [:]
        for (roleName, entry) in remembered {
            guard let role = SensorRole(rawValue: roleName), link(for: role) == nil,
                  entry.count == 2, let id = UUID(uuidString: entry[0]),
                  let p = central.retrievePeripherals(withIdentifiers: [id]).first else { continue }
            connect(p, name: entry[1], role: role)
        }
    }

    func disconnect(_ role: SensorRole, forget: Bool = true) {
        if let l = link(for: role) { drop(l, forget: forget) }
    }

    func disconnectAll(forget: Bool = false) {
        for l in Array(links.values) { drop(l, forget: forget) }
    }

    private func connect(_ p: CBPeripheral, name: String, role: SensorRole) {
        let l = Link(peripheral: p, name: name, role: role)
        links[p.identifier] = l
        p.delegate = self
        central.connect(p, options: nil)
        startUITimer()
        publishStatus()
    }

    private func drop(_ l: Link, forget: Bool) {
        l.wantsConnection = false
        links[l.peripheral.identifier] = nil
        central.cancelPeripheralConnection(l.peripheral)
        if forget { remember(nil, for: l.role) }
        publishStatus()
    }

    private func remember(_ l: Link?, for role: SensorRole) {
        var remembered = UserDefaults.standard.dictionary(forKey: Self.rememberedKey) as? [String: [String]] ?? [:]
        remembered[role.rawValue] = l.map { [$0.peripheral.identifier.uuidString, $0.name] }
        UserDefaults.standard.set(remembered, forKey: Self.rememberedKey)
    }

    private func describe(_ l: Link) {
        recorder.describe(role: l.role.rawValue, name: l.name, format: (l.format ?? .legacy).rawValue,
                          scale: l.scale, periodUs: SensorPacketDecoder.legacyPeriodUs)
    }

    // MARK: - Stats / UI updates (decoupled from the 200 Hz streams)

    private func startUITimer() {
        guard uiTimer == nil else { return }
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        uiTicks += 1
        if uiTicks % 15 == 0 {
            for l in links.values { rollSecond(l) }
            recorder.flush()
        }
        rawSampleCount = recorder.sampleCount
        publishStatus()
        if links.isEmpty {
            uiTimer?.invalidate()
            uiTimer = nil
        }
    }

    private func rollSecond(_ l: Link) {
        l.stats.samplesPerSec = l.samplesThisSecond
        l.stats.packetsPerSec = l.packetsThisSecond
        if let a = l.firstDeviceUsThisSecond, let b = l.lastDeviceUsThisSecond, b > a, l.samplesThisSecond > 1 {
            l.stats.deviceHz = Double(l.samplesThisSecond - 1) / (Double(b - a) / 1e6)
        }
        l.stats.maxGapMs = l.maxGapThisSecond * 1000
        l.stats.droppedPackets = l.decoder?.droppedPackets ?? 0
        l.stats.missingSamples = l.decoder?.missingSamples ?? 0
        l.stats.truncatedPackets = l.decoder?.truncatedPackets ?? 0
        l.stats.batchSize = l.decoder?.batchSize ?? 0
        l.stats.clippedSamples = l.clipped
        l.stats.maxPacketBytes = l.maxPacketBytes
        l.samplesThisSecond = 0
        l.packetsThisSecond = 0
        l.maxGapThisSecond = 0
        l.firstDeviceUsThisSecond = nil
        l.lastDeviceUsThisSecond = nil
    }

    private func publishStatus() {
        var next: [SensorRole: LinkStatus] = [:]
        for l in links.values {
            next[l.role] = LinkStatus(id: l.peripheral.identifier, name: l.name, state: l.state, format: l.format, info: l.info,
                                      accelRangeG: l.rangeKnown ? l.accelRangeG : nil, stats: l.stats, latest: l.latest,
                                      recentOmega: l.omega)
        }
        if next != status { status = next }
    }

    private func handlePacket(_ data: Data, from l: Link) {
        guard let decoder = l.decoder else { return }
        let arrivalNs = SensorRawRecorder.nowNs()
        let now = CACurrentMediaTime()
        if let last = l.lastArrival { l.maxGapThisSecond = max(l.maxGapThisSecond, now - last) }
        l.lastArrival = now

        let decoded = decoder.decode(data)
        l.packetsThisSecond += 1
        l.maxPacketBytes = max(l.maxPacketBytes, data.count)

        for d in decoded {
            recorder.append(role: l.role.rawValue, sample: d, arrivalNs: arrivalNs)
            if d.isClipped { l.clipped += 1 }
            if l.firstDeviceUsThisSecond == nil { l.firstDeviceUsThisSecond = d.deviceTimeUs }
            l.lastDeviceUsThisSecond = d.deviceTimeUs
        }

        // Unknown range: measure it first, then start processing with the right scale
        if !l.rangeKnown {
            guard l.probeRange(decoded) else { return }
            decoder.scale = l.scale
            l.preprocessor.reset()
            describe(l)
            publishStatus()
            return
        }

        let isPrimary = l.role == .tsuba
        for sample in l.preprocessor.process(decoded, arrivalNs: arrivalNs) {
            if isPrimary {
                if isRecording { samples.append(sample) }
                onSample?(sample)
            }
            l.samplesThisSecond += 1
            l.omega.append(Double((sample.gx * sample.gx + sample.gy * sample.gy + sample.gz * sample.gz).squareRoot()))
            l.latest = sample
        }
        if l.omega.count > Self.omegaHistory {
            l.omega.removeFirst(l.omega.count - Self.omegaHistory)
        }
    }

    private func parseInfo(_ d: Data, for l: Link) {
        guard d.count >= 12 else { return }
        let b = [UInt8](d)
        let accelCounts = Double(UInt16(b[6]) | UInt16(b[7]) << 8)
        let gyroCountsX10 = Double(UInt16(b[8]) | UInt16(b[9]) << 8)
        if accelCounts > 0, gyroCountsX10 > 0 {
            l.decoder?.scale = SensorScale(accelCountsPerG: accelCounts, gyroCountsPerDps: gyroCountsX10 / 10)
        }
        l.info = SensorInfo(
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
        let roles = sessionRoles.isEmpty ? SensorRole.allCases.filter { isConnected($0) } : sessionRoles
        let parts = roles.compactMap { r -> String? in
            guard let l = link(for: r) else { return nil }
            let kind = l.format == .dojogoV1 ? "DojoGo v1 fw\(l.info?.firmware ?? "?")" : "KendoIMU legacy"
            return "\(r.rawValue): \(kind) BMI160 ±\(l.accelRangeG)g"
        }
        return parts.isEmpty ? "External sensor" : parts.joined(separator: "; ")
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
        // The advertised name is current; peripheral.name can be iOS's cached old name
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? "Sensor"
        peripheralsById[peripheral.identifier] = peripheral
        let entry = Discovered(id: peripheral.identifier, name: name, rssi: RSSI.intValue, format: format)
        if let i = discovered.firstIndex(where: { $0.id == entry.id }) {
            if discovered[i] != entry { discovered[i] = entry }
        } else {
            discovered.append(entry)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard let l = links[peripheral.identifier] else { return }
        remember(l, for: l.role)
        peripheral.discoverServices([Self.v1Service, Self.legacyService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        links[peripheral.identifier] = nil
        publishStatus()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard let l = links[peripheral.identifier] else { return }
        if l.wantsConnection {
            // Dropped (out of range, power): CoreBluetooth reconnects when it reappears
            l.state = .reconnecting
            central.connect(peripheral, options: nil)
        } else {
            links[peripheral.identifier] = nil
        }
        publishStatus()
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
        guard let l = links[peripheral.identifier] else { return }
        let format: SensorWireFormat = service.uuid == Self.legacyService ? .legacy : .dojogoV1
        l.format = format
        let decoder = SensorPacketDecoder(format: format)
        decoder.scale = l.scale
        l.decoder = decoder
        l.preprocessor.reset()
        l.stats = Stats()
        l.clipped = 0
        l.maxPacketBytes = 0
        l.lastArrival = nil
        l.omega.removeAll()
        l.rangeProbe.removeAll()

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
        l.state = .connected
        if l.rangeKnown { describe(l) }
        publishStatus()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let l = links[peripheral.identifier], let data = characteristic.value else { return }
        switch characteristic.uuid {
        case Self.v1Data, Self.legacyData: handlePacket(data, from: l)
        case Self.v1Info: parseInfo(data, for: l)
        default: break
        }
    }
}
