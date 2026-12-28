import Foundation
import CryptoKit

// Every control report is also a complete state snapshot.
struct Controls: Equatable {
    var sequence: UInt16 = 0
    var session: UInt32 = 0
    var driving = false
    var steering: Double = 0
    var gas: Double = 0
    var brake: Double = 0
    var pan: Double = 0
    var tilt: Double = 0
    var buttons: UInt32 = 0
    var centerEvent: UInt8 = 0
    var armEvent: UInt8 = 0
    var enter = false
    var view: CabView?

    func encoded() -> Data {
        func axis(_ n: Double) -> UInt8 { UInt8(bitPattern: Int8((n.clamped(-1,1)*127).rounded())) }
        func pedal(_ n: Double) -> UInt8 { UInt8((n.clamped(0,1)*255).rounded()) }
        let mode:UInt8 = 1 | (enter ? 2 : 0) | ((view?.rawValue ?? 0) << 2)
        var d = Data([0x51, driving ? mode : 0])
        d.put(sequence)
        d.put(session)
        d.put(Int16((steering.clamped(-1,1)*32767).rounded()))
        d.append(contentsOf: [pedal(gas), pedal(brake), axis(pan), axis(tilt)])
        d.put(buttons)
        d.append(contentsOf: [centerEvent, armEvent])
        return d
    }
}

struct Dashboard: Equatable {
    let flags: UInt8
    let sequence: UInt16
    let session: UInt32
    let speed: Double
    let gear: Int
    let lamps: UInt8
    let bump: UInt8, impact: UInt8, bumpID: UInt8, impactID: UInt8
    let yaw: Double?, pitch: Double?

    var ready: Bool { flags & 1 != 0 }
    var live: Bool { flags & 2 != 0 }
    var driving: Bool { flags & 4 != 0 }
    var rearm: Bool { flags & 8 != 0 }
    var linked: Bool { flags & 16 != 0 }
    var supportsCabKeys: Bool { flags & 32 != 0 }
    var cabKeysBlocked: Bool { flags & 64 != 0 }

    init?(_ data: Data) {
        let b = [UInt8](data)
        guard b.count == 20, b[0] == 0x52 else { return nil }
        func u16(_ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i+1]) << 8 }
        func angle(_ i: Int) -> Double? {
            let n = Int16(bitPattern: u16(i))
            return n == .min ? nil : Double(n)/100
        }
        flags = b[1]
        sequence = u16(2)
        session = UInt32(u16(4)) | UInt32(u16(6)) << 16
        guard session != 0 else { return nil }
        speed = Double(u16(8))/10
        gear = Int(Int8(bitPattern: b[10]))
        lamps = b[11]
        bump = b[12]; impact = b[13]; bumpID = b[14]; impactID = b[15]
        let telemetryLive = (b[1] & 2) != 0
        yaw = telemetryLive ? angle(16) : nil
        pitch = telemetryLive ? angle(18) : nil
    }
}

extension Double {
    func clamped(_ lower: Double, _ upper: Double) -> Double {
        isFinite ? Swift.max(lower,Swift.min(upper,self)) : 0
    }
}

extension Data {
    mutating func put<T: FixedWidthInteger>(_ number: T) {
        var le = number.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
    init?(hex: String) {
        let s = Array(hex.utf8)
        guard !s.isEmpty, s.count.isMultiple(of: 2) else { return nil }
        self.init()
        for n in stride(from: 0, to: s.count, by: 2) {
            guard let byte = UInt8(String(decoding: s[n...n+1], as: UTF8.self), radix: 16) else { return nil }
            append(byte)
        }
    }
}

struct Pairing: Equatable {
    let address: String
    let key: Data
    static let port: UInt16 = 42730
    init?(address: String, code: String) {
        let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets.allSatisfy({ UInt8($0) != nil }),
              let key = Data(hex: code.filter { !$0.isWhitespace && $0 != "-" }), key.count == 16 else { return nil }
        self.address = host
        self.key = key
    }
    init?(qr: String) {
        let parts = qr.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "ETS2W1" else { return nil }
        self.init(address: String(parts[1]),code: String(parts[2]))
    }
    func signed(_ frame: Data) -> Data {
        frame + Data(HMAC<SHA256>.authenticationCode(for: frame,using: SymmetricKey(data: key)))
    }
    func verified(_ packet: Data) -> Data? {
        guard packet.count == 52 else { return nil }
        let body = packet.prefix(20)
        guard HMAC<SHA256>.isValidAuthenticationCode(packet.suffix(32), authenticating: body, using: SymmetricKey(data: key)) else { return nil }
        return Data(body)
    }
}
