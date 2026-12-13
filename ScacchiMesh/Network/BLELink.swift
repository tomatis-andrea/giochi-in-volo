import Foundation
import CoreBluetooth

// Terzo canale: Bluetooth Low Energy. È lento (decine di KB al secondo) ma, grazie ai permessi
// "bluetooth-central" e "bluetooth-peripheral" in UIBackgroundModes, resta attivo anche con
// l'app in background o lo schermo spento: è quello che porta chat e mosse quando non stai guardando.
// Ogni telefono fa sia da "periferica" (si fa trovare) sia da "centrale" (cerca e si collega).

// Spezza e ricompone i pacchetti: in BLE ogni scrittura porta al massimo poche centinaia di byte.
enum BLEFrame {
    static let headerSize = 8   // id del pacchetto (4) + indice del pezzo (2) + numero di pezzi (2)

    static func split(_ data: Data, id: UInt32, maxChunk: Int) -> [Data] {
        let payload = max(1, maxChunk - headerSize)
        let count = max(1, (data.count + payload - 1) / payload)
        guard count <= Int(UInt16.max) else { return [] }
        return (0..<count).map { i in
            var chunk = Data()
            var idBE = id.bigEndian, idx = UInt16(i).bigEndian, cnt = UInt16(count).bigEndian
            withUnsafeBytes(of: &idBE) { chunk.append(contentsOf: $0) }
            withUnsafeBytes(of: &idx) { chunk.append(contentsOf: $0) }
            withUnsafeBytes(of: &cnt) { chunk.append(contentsOf: $0) }
            let start = i * payload
            chunk.append(data.subdata(in: start..<min(data.count, start + payload)))
            return chunk
        }
    }

    static func parse(_ chunk: Data) -> (id: UInt32, index: Int, count: Int, payload: Data)? {
        guard chunk.count >= headerSize else { return nil }
        let b = [UInt8](chunk.prefix(headerSize))
        let id = UInt32(b[0]) << 24 | UInt32(b[1]) << 16 | UInt32(b[2]) << 8 | UInt32(b[3])
        let index = Int(UInt16(b[4]) << 8 | UInt16(b[5]))
        let count = Int(UInt16(b[6]) << 8 | UInt16(b[7]))
        guard count > 0, index < count else { return nil }
        return (id, index, count, chunk.subdata(in: chunk.startIndex + headerSize..<chunk.endIndex))
    }
}

final class BLEReassembler {
    private struct Pending { var parts: [Int: Data]; var count: Int; var started: Date }
    private var pending: [String: Pending] = [:]

    /// Restituisce il pacchetto intero quando arriva l'ultimo pezzo.
    func add(_ chunk: Data, link: String) -> Data? {
        guard let f = BLEFrame.parse(chunk) else { return nil }
        let key = "\(link)|\(f.id)"
        var p = pending[key] ?? Pending(parts: [:], count: f.count, started: Date())
        p.parts[f.index] = f.payload
        if p.parts.count == p.count {
            pending[key] = nil
            var out = Data()
            for i in 0..<p.count { out.append(p.parts[i] ?? Data()) }
            return out
        }
        pending[key] = p
        // Pezzi orfani (collegamento caduto a metà): via dopo un minuto.
        let now = Date()
        pending = pending.filter { now.timeIntervalSince($0.value.started) < 60 }
        return nil
    }
}

final class BLELink: NSObject {
    static let service = CBUUID(string: "6C1F2A80-3D2B-4E6A-9C55-1B7A0E9D4F10")
    static let inbox = CBUUID(string: "6C1F2A81-3D2B-4E6A-9C55-1B7A0E9D4F10")    // la centrale scrive qui
    static let outbox = CBUUID(string: "6C1F2A82-3D2B-4E6A-9C55-1B7A0E9D4F10")   // la periferica notifica da qui

    var onPacket: ((Data) -> Void)?
    var onLinkUp: (() -> Void)?
    var onLinksChanged: ((Int) -> Void)?

    private let queue = DispatchQueue(label: "scacchi.ble")
    private var central: CBCentralManager!
    private var peripheralManager: CBPeripheralManager!
    private var outChar: CBMutableCharacteristic?
    private var serviceAdded = false

    private var peripherals: [UUID: CBPeripheral] = [:]
    private var inboxChars: [UUID: CBCharacteristic] = [:]
    private var writeQueues: [UUID: [Data]] = [:]
    private var subscribers: [UUID: CBCentral] = [:]
    private var notifyQueue: [(Data, CBCentral)] = []
    private let reassembler = BLEReassembler()
    private var nextId: UInt32 = UInt32.random(in: 0..<UInt32.max / 2)
    private var started = false

    // Tra due telefoni ci sono due collegamenti (ognuno è centrale dell'altro). Appena collegati
    // si scambiano un "ciao" con un codice: così ogni pacchetto parte su un solo collegamento
    // per telefono e il Bluetooth, già lento, non porta tutto due volte.
    static let helloPrefix = Data("GIOCHI-CIAO:".utf8)
    private let token = String(UUID().uuidString.prefix(8))
    private var tokens: [String: String] = [:]   // collegamento → codice dell'altro telefono

    private var centralKeys: [String] { peripherals.keys.filter { inboxChars[$0] != nil }.map { "c-\($0)" } }
    private var peripheralKeys: [String] { subscribers.keys.map { "p-\($0)" } }

    /// Su quali collegamenti mandare: uno per telefono (se lo conosco), tutti quelli ancora sconosciuti.
    static func plan(central: [String], peripheral: [String], tokens: [String: String]) -> Set<String> {
        var chosen = Set<String>()
        var covered = Set<String>()
        for k in central.sorted() + peripheral.sorted() {
            if let t = tokens[k] {
                if covered.insert(t).inserted { chosen.insert(k) }
            } else {
                chosen.insert(k)
            }
        }
        return chosen
    }

    func start() {
        queue.async {
            guard !self.started else { return }
            self.started = true
            self.central = CBCentralManager(delegate: self, queue: self.queue, options: [
                CBCentralManagerOptionRestoreIdentifierKey: "giochi.central",
                CBCentralManagerOptionShowPowerAlertKey: false,
            ])
            self.peripheralManager = CBPeripheralManager(delegate: self, queue: self.queue, options: [
                CBPeripheralManagerOptionRestoreIdentifierKey: "giochi.peripheral",
            ])
        }
    }

    func stop() {
        queue.async {
            guard self.started else { return }
            self.started = false
            self.central?.stopScan()
            for p in self.peripherals.values { self.central?.cancelPeripheralConnection(p) }
            self.peripheralManager?.stopAdvertising()
            self.peripheralManager?.removeAllServices()
            self.central?.delegate = nil
            self.peripheralManager?.delegate = nil
            self.central = nil
            self.peripheralManager = nil
            self.peripherals = [:]
            self.inboxChars = [:]
            self.writeQueues = [:]
            self.subscribers = [:]
            self.tokens = [:]
            self.notifyQueue = []
            self.outChar = nil
            self.serviceAdded = false
            self.linksChanged()
        }
    }

    /// Numero di telefoni raggiungibili via Bluetooth.
    var linkCount: Int { BLELink.plan(central: centralKeys, peripheral: peripheralKeys, tokens: tokens).count }

    func send(_ data: Data) {
        queue.async { self.enqueue(data, only: nil) }
    }

    // only: un solo collegamento (per il "ciao"); nil = un collegamento per telefono.
    private func enqueue(_ data: Data, only: String?) {
        nextId &+= 1
        let id = nextId
        let targets = only.map { Set([$0]) } ?? BLELink.plan(central: centralKeys, peripheral: peripheralKeys, tokens: tokens)
        for (uuid, p) in peripherals where inboxChars[uuid] != nil && targets.contains("c-\(uuid)") {
            let size = p.maximumWriteValueLength(for: .withoutResponse)
            writeQueues[uuid, default: []].append(contentsOf: BLEFrame.split(data, id: id, maxChunk: max(20, size)))
            pumpWrites(uuid)
        }
        for (uuid, c) in subscribers where targets.contains("p-\(uuid)") {
            for chunk in BLEFrame.split(data, id: id, maxChunk: max(20, c.maximumUpdateValueLength)) {
                notifyQueue.append((chunk, c))
            }
        }
        pumpNotifications()
    }

    private func sayHello(on link: String) {
        enqueue(BLELink.helloPrefix + Data(token.utf8), only: link)
    }

    private func deliver(_ packet: Data, link: String) {
        if packet.starts(with: BLELink.helloPrefix) {
            tokens[link] = String(decoding: packet.dropFirst(BLELink.helloPrefix.count), as: UTF8.self)
            linksChanged()
            return
        }
        onPacket?(packet)
    }

    private func pumpWrites(_ uuid: UUID) {
        guard let p = peripherals[uuid], let ch = inboxChars[uuid] else { return }
        while var q = writeQueues[uuid], !q.isEmpty, p.canSendWriteWithoutResponse {
            let chunk = q.removeFirst()
            writeQueues[uuid] = q
            p.writeValue(chunk, for: ch, type: .withoutResponse)
        }
    }

    private func pumpNotifications() {
        guard let pm = peripheralManager, let ch = outChar else { return }
        while let item = notifyQueue.first {
            let (chunk, c) = item
            if subscribers[c.identifier] == nil { notifyQueue.removeFirst(); continue }
            if pm.updateValue(chunk, for: ch, onSubscribedCentrals: [c]) {
                notifyQueue.removeFirst()
            } else {
                return   // coda piena: riprende in peripheralManagerIsReady
            }
        }
    }

    private func linksChanged() {
        let n = linkCount
        onLinksChanged?(n)
    }

    private func startAdvertising() {
        guard let pm = peripheralManager, pm.state == .poweredOn else { return }
        if !serviceAdded {
            let inbox = CBMutableCharacteristic(type: BLELink.inbox, properties: [.writeWithoutResponse, .write], value: nil, permissions: [.writeable])
            let outbox = CBMutableCharacteristic(type: BLELink.outbox, properties: [.notify], value: nil, permissions: [.readable])
            let svc = CBMutableService(type: BLELink.service, primary: true)
            svc.characteristics = [inbox, outbox]
            outChar = outbox
            pm.add(svc)
            serviceAdded = true
        }
        if !pm.isAdvertising {
            pm.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [BLELink.service]])
        }
    }

    private func startScanning() {
        guard central?.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [BLELink.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }
}

extension BLELink: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        // iOS ha riaperto l'app in background per un evento Bluetooth: si riprendono i collegamenti.
        if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
            for p in restored {
                peripherals[p.identifier] = p
                p.delegate = self
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        startScanning()
        for p in peripherals.values {
            if p.state == .connected { p.discoverServices([BLELink.service]) } else { central.connect(p) }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard peripherals[peripheral.identifier] == nil else { return }
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([BLELink.service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        peripherals[peripheral.identifier] = nil
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        inboxChars[peripheral.identifier] = nil
        writeQueues[peripheral.identifier] = nil
        tokens["c-\(peripheral.identifier)"] = nil
        linksChanged()
        // Richiesta di ricollegamento: iOS la tiene in sospeso finché il telefono torna vicino, anche in background.
        central.connect(peripheral)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == BLELink.service }) else { return }
        peripheral.discoverCharacteristics([BLELink.inbox, BLELink.outbox], for: svc)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for ch in service.characteristics ?? [] {
            if ch.uuid == BLELink.inbox { inboxChars[peripheral.identifier] = ch }
            if ch.uuid == BLELink.outbox { peripheral.setNotifyValue(true, for: ch) }
        }
        if inboxChars[peripheral.identifier] != nil {
            sayHello(on: "c-\(peripheral.identifier)")
            linksChanged()
            onLinkUp?()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BLELink.outbox, let v = characteristic.value else { return }
        let link = "c-\(peripheral.identifier)"
        if let packet = reassembler.add(v, link: link) { deliver(packet, link: link) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        pumpWrites(peripheral.identifier)
    }
}

extension BLELink: CBPeripheralManagerDelegate {
    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        if let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService],
           let svc = services.first(where: { $0.uuid == BLELink.service }) {
            serviceAdded = true
            outChar = svc.characteristics?.first(where: { $0.uuid == BLELink.outbox }) as? CBMutableCharacteristic
        }
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state == .poweredOn { startAdvertising() }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        var needsResponse = false
        for r in requests {
            guard r.characteristic.uuid == BLELink.inbox, let v = r.value else { continue }
            let link = "p-\(r.central.identifier)"
            if let packet = reassembler.add(v, link: link) { deliver(packet, link: link) }
            needsResponse = true
        }
        // Le scritture "con risposta" vogliono una risposta; quelle senza la ignorano.
        if needsResponse, let first = requests.first { peripheral.respond(to: first, withResult: .success) }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        subscribers[central.identifier] = central
        sayHello(on: "p-\(central.identifier)")
        linksChanged()
        onLinkUp?()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribers[central.identifier] = nil
        tokens["p-\(central.identifier)"] = nil
        linksChanged()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        pumpNotifications()
    }
}
