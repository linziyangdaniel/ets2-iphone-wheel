import Foundation

enum ActionKey: String, Codable, CaseIterable, Identifiable {
    case left = "左转", high = "远光", lights = "车灯", hazard = "双闪", wiper = "雨刷", camera = "视角", right = "右转"
    case shiftDown = "降挡", cruiseDown = "巡航减", cruise = "巡航", horn = "喇叭", park = "驻车", cruiseUp = "巡航加", shiftUp = "升挡"
    case engine = "点火", engineBrake = "机刹", retarderDown = "缓速减", retarderUp = "缓速加"
    case resume = "恢复巡航", beacon = "警示灯", airHorn = "气喇叭", attach = "挂接", differential = "差速锁"
    case liftAxle = "升降轴", navigation = "导航", map = "地图", mirrors = "后视镜", pause = "暂停游戏"
    case wiperDown = "雨刷减", windowDown = "降车窗", windowUp = "升车窗"
    case enter = "互动", cabPad = "舱内视角"
    case lookLeft = "向左看", lookAhead = "正前方", lookRight = "向右看"
    case lookLeftFront = "左前方", lookMiddle = "中间", lookRightFront = "右前方"
    var id: String { rawValue }
    var preset: CabView? { CabView.allCases.first { $0.key == self } }
    var isVJoy: Bool {
        switch self {
        case .enter,.cabPad,.lookLeft,.lookAhead,.lookRight,.lookLeftFront,.lookMiddle,.lookRightFront: return false
        default: return true
        }
    }
    var shortcut: String {
        if let preset { return "Num \(preset.number)" }
        return self == .enter ? "Enter" : "小键盘"
    }
    var symbol: String {
        switch self {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .lights: return "headlight.low.beam.fill"
        case .high: return "headlight.high.beam.fill"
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
        case .enter: return "return"
        case .cabPad: return "square.grid.3x2.fill"
        case .lookLeft: return "arrow.left"
        case .lookAhead: return "scope"
        case .lookRight: return "arrow.right"
        case .lookLeftFront: return "arrow.up.left"
        case .lookMiddle: return "arrow.up"
        case .lookRightFront: return "arrow.up.right"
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

enum CabView: UInt8, CaseIterable, Identifiable {
    case left = 1, ahead, right, leftFront, middle, rightFront
    var id: UInt8 { rawValue }
    var number: Int { Int(rawValue)+3 }
    var key: ActionKey {
        switch self {
        case .left: return .lookLeft
        case .ahead: return .lookAhead
        case .right: return .lookRight
        case .leftFront: return .lookLeftFront
        case .middle: return .lookMiddle
        case .rightFront: return .lookRightFront
        }
    }
    static let keypad: [[CabView]] = [[.leftFront,.middle,.rightFront],[.left,.ahead,.right]]
}

enum ShortcutRows: String, Codable, CaseIterable {
    case both = "上下两排", top = "仅上排", bottom = "仅下排", none = "全部收起"
    var topEnabled: Bool { self == .top || self == .both }
    var bottomEnabled: Bool { self == .bottom || self == .both }
    func shows(_ item:Slot) -> Bool {
        guard item.visible else {return false}
        if item.y <= 0.1 { return topEnabled }
        if item.y >= 0.9 { return bottomEnabled }
        return true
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
        guard let name=customName?.trimmingCharacters(in:.whitespacesAndNewlines),!name.isEmpty else {
            return key == .enter ? "Enter" : key.rawValue
        }
        return String(name.prefix(6))
    }
    var mapping: String { key.isVJoy ? "按钮 \(number)" : key.shortcut }
    static var originals: [Slot] {
        ActionKey.allCases.enumerated().map { i,key in
            if !key.isVJoy {
                if let preset=key.preset {
                    let x=0.5+Double((preset.number-4)%3-1)*0.155
                    return Slot(key:key,number:0,x:x,y:preset.number>=7 ? 0.32 : 0.68,size:0.88,visible:false)
                }
                return Slot(key:key,number:0,x:key == .enter ? 0.80 : 0.20,y:0.5,size:0.98)
            }
            if i < 14 {return Slot(key:key,number:i+1,x:Double(i%7)/6,y:i<7 ? 0 : 1)}
            let optional=i-14
            return Slot(key:key,number:i+1,x:0.22+Double(optional%5)*0.14,
                        y:0.255+Double(optional/5)*0.163,size:0.8,visible:false)
        }
    }
}

struct Options: Codable, Equatable {
    var slots = Slot.originals
    // Optional so an older saved layout can still be decoded without modification.
    private var savedRows: ShortcutRows?
    var rows: ShortcutRows {
        get {savedRows ?? .both}
        set {savedRows = newValue}
    }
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
              value.slots.allSatisfy({ ($0.key.isVJoy ? (1...31).contains($0.number) : $0.number == 0) && (0...1).contains($0.x)
                    && (0...1).contains($0.y) && (0.65...1.8).contains($0.size) }) else {return Options()}
        // Preserve old button positions, labels, mappings and individual visibility.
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
    private var latestView: CabView?
    mutating func press(_ key:ActionKey, at now:Double) {
        if let view=key.preset { latestView=view }
        down.insert(key)
        until[key] = now + (key == .horn || key == .airHorn ? 0.055 : 0.12)
    }
    mutating func release(_ key:ActionKey) { down.remove(key) }
    func contains(_ key:ActionKey, at now:Double) -> Bool {
        down.contains(key) || now < (until[key] ?? 0)
    }
    func view(at now:Double) -> CabView? {
        guard let latestView, contains(latestView.key,at:now) else {return nil}
        return latestView
    }
    func mask(_ slots:[Slot], at now:Double, rows:ShortcutRows = .both) -> UInt32 {
        slots.reduce(0) { mask, s in
            guard s.key.isVJoy, rows.shows(s), contains(s.key,at:now) else {return mask}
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
