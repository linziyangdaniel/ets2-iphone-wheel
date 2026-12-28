import Foundation

enum ActionKey: String, Codable, CaseIterable, Identifiable {
    case left = "左转", high = "远光", lights = "车灯", hazard = "双闪", wiper = "雨刷", camera = "视角", right = "右转"
    case shiftDown = "降挡", cruiseDown = "巡航减", cruise = "巡航", horn = "喇叭", park = "驻车", cruiseUp = "巡航加", shiftUp = "升挡"
    case engine = "点火", engineBrake = "机刹", retarderDown = "缓速减", retarderUp = "缓速加"
    case resume = "恢复巡航", beacon = "警示灯", airHorn = "气喇叭", attach = "挂接", differential = "差速锁"
    case liftAxle = "升降轴", navigation = "导航", map = "地图", mirrors = "后视镜", pause = "暂停游戏"
    case wiperDown = "雨刷减", windowDown = "降车窗", windowUp = "升车窗"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .lights: return "light.lowbeam.fill"
        case .high: return "light.highbeam.fill"
        case .hazard: return "exclamationmark.triangle.fill"
        case .wiper: return "windshield.front.and.wiper"
        case .camera: return "camera.rotate"
        case .shiftDown: return "minus"
        case .shiftUp: return "plus"
        case .cruiseDown: return "minus.circle"
        case .cruiseUp: return "plus.circle"
        case .cruise: return "speedometer"
        case .horn: return "speaker.wave.2.fill"
        case .park: return "parkingsign.circle"
        case .engine: return "power"
        case .engineBrake: return "engine.combustion"
        case .retarderDown: return "minus.square"
        case .retarderUp: return "plus.square"
        case .resume: return "goforward"
        case .beacon: return "light.beacon.max.fill"
        case .airHorn: return "megaphone.fill"
        case .attach: return "link"
        case .differential: return "lock.fill"
        case .liftAxle: return "arrow.up.and.down"
        case .navigation: return "location.fill"
        case .map: return "map"
        case .mirrors: return "rectangle.split.2x1"
        case .pause: return "pause.fill"
        case .wiperDown: return "drop"
        case .windowDown: return "arrow.down.square"
        case .windowUp: return "arrow.up.square"
        }
    }
    var lamp: UInt8 {
        switch self {
        case .left: return 1
        case .right: return 2
        case .hazard: return 4
        case .high: return 8
        case .park: return 16
        case .lights: return 32
        case .cruise: return 64
        default: return 0
        }
    }
}

struct Slot: Codable, Equatable, Identifiable {
    var key: ActionKey
    var number: Int
    var x: Double
    var y: Double
    var size: Double = 1
    var visible = true
    var customName: String?
    var id: ActionKey { key }
    var title: String {
        guard let name=customName?.trimmingCharacters(in:.whitespacesAndNewlines),!name.isEmpty else {return key.rawValue}
        return String(name.prefix(6))
    }
    static var originals: [Slot] {
        ActionKey.allCases.enumerated().map { i,key in
            if i < 14 {return Slot(key:key,number:i+1,x:Double(i%7)/6,y:i<7 ? 0 : 1)}
            let optional=i-14
            return Slot(key:key,number:i+1,x:0.22+Double(optional%5)*0.14,
                        y:0.255+Double(optional/5)*0.163,size:0.8,visible:false)
        }
    }
}

struct Options: Codable, Equatable {
    var slots = Slot.originals
    var lock = 95.0
    var deadZone = 1.8
    var smoothing = 0.035
    var invertWheel = false
    var invertY = false
    var invertX = false
    var autoCenter = false
    var sensitivity = 1.0
    var digital = false
    var disabled = Set<String>()
    var levels = [String:Double]()
    var preferredBluetooth = false

    static func restored(from data: Data?) -> Options {
        guard let data, var value = try? JSONDecoder().decode(Self.self,from:data),
              Set(value.slots.map(\.key)).count == value.slots.count,
              (35...360).contains(value.lock), (0...8).contains(value.deadZone),
              (0...0.16).contains(value.smoothing), (0.3...2.5).contains(value.sensitivity),
              value.slots.allSatisfy({ (1...31).contains($0.number) && (0...1).contains($0.x)
                    && (0...1).contains($0.y) && (0.65...1.8).contains($0.size) }) else {return Options()}
        // New optional keys must not invalidate an existing 14-button layout.
        let saved=Dictionary(uniqueKeysWithValues:value.slots.map {($0.key,$0)})
        value.slots = Slot.originals.map {saved[$0.key] ?? $0}
        value.levels = value.levels.mapValues {$0.clamped(0,1)}
        return value
    }
}

// A tap must outlive a few reports. Release never latches a continuous horn.
struct Buttons {
    private var down = Set<ActionKey>()
    private var until = [ActionKey:Double]()
    mutating func press(_ key:ActionKey, at now:Double) {
        down.insert(key)
        until[key] = now + (key == .horn || key == .airHorn ? 0.055 : 0.12)
    }
    mutating func release(_ key:ActionKey) { down.remove(key) }
    func contains(_ key:ActionKey, at now:Double) -> Bool {
        down.contains(key) || now < (until[key] ?? 0)
    }
    func mask(_ slots:[Slot], at now:Double) -> UInt32 {
        slots.reduce(0) { mask, s in
            guard s.visible, contains(s.key,at:now) else {return mask}
            return mask | (1 << (s.number-1))
        }
    }
}

enum Pedal {
    static func amount(_ fractionFromTop: Double, pressed: Bool, digital: Bool) -> Double {
        guard pressed else {return 0}
        return digital ? 1 : (1-fractionFromTop).clamped(0,1)
    }
}
