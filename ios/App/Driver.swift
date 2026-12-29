import SwiftUI
import CoreMotion
import UIKit

enum Panel: String, Identifiable {
    case pairing, settings, layout, library
    var id: String {rawValue}
}

// All driver state and radio callbacks are serialized on the main queue.
final class Driver: ObservableObject {
    @Published var settings: Options {
        didSet {
            if oldValue.digital != settings.digital { state.gas = 0; state.brake = 0 }
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data,forKey:"driver.v1") }
        }
    }
    @Published var panel: Panel?
    @Published private(set) var dash: Dashboard?
    @Published private(set) var active = false
    @Published private(set) var arming = false
    @Published private(set) var motionOK = false
    @Published var state = Controls()
    @Published var editing = false
    @Published var selected = 0
    @Published private(set) var keyNotice = ""
    private var keyNoticeUntil = 0.0
    @Published var message = "请选择连接方式"
    @Published var detail = ""
    @Published var searching = false
    @Published var transport = ""
    private let defaults = UserDefaults.standard
    private let motion = CMMotionManager()
    private let haptics = Feedback()
    private var link: Link?
    private var timer: Timer?
    private var wheel = WheelMotion()
    private var look = LookMotion()
    private var buttons = Buttons()
#if targetEnvironment(simulator)
    // A simulator has neither the wheel nor the truck. Feed the production
    // button reports back as lamp changes so XCUITest can exercise touch-up
    // during a real SwiftUI redraw. Excluded from the device executable.
    private let testInputs=CommandLine.arguments.contains("-WheelButtonTest")
    private var testEdges=0
    private func sampleTestInput(_ now:Double) {
        let previous=state.buttons
        sampleButtons(now)
        guard previous != state.buttons || dash == nil else {return}
        let packet=state.encoded()
        let mask=packet[14..<18].enumerated().reduce(UInt32(0)) {
            $0 | (UInt32($1.element)<<($1.offset*8))
        }
        let rising=mask & ~previous
        testEdges+=rising.nonzeroBitCount
        var reply=Data(repeating:0,count:20)
        reply[0]=0x52
        reply[1]=0x37
        reply[4]=1
        reply[11]=liveLamps ^ UInt8(rising & 1)
        dash=Dashboard(reply)
        keyNotice="\(testEdges)/\(mask)/\(liveLamps)"
    }
#endif
    private var angle: Double?
    private var latestMotion = 0.0, lastTick = 0.0, lastAck = 0.0, lastSend = 0.0, armAt = 0.0
    private var centerGesture = CenterGesture()
    private var time: Double { ProcessInfo.processInfo.systemUptime }
    var connected: Bool { dash?.linked == true }
    var live: Bool { connected && dash?.live == true }
    var ready: Bool { connected && dash?.ready == true && motionOK }
    var liveLamps: UInt8 { live ? dash?.lamps ?? 0 : 0 }
    var canControl: Bool { active && !arming && !editing && panel == nil }
    var status: String {
        if editing {return "编辑布局"}
        if arming {return "正在校准"}
        if active {return transport + (live ? " · 驾驶中" : " · 无遥测")}
        if !connected {return searching ? "连接中" : "未连接"}
        if dash?.ready != true {return "请启用 vJoy"}
        if !motionOK {return "请竖起手机"}
        return transport+" · 已就绪"
    }

    init() {
        settings = Options.restored(from:UserDefaults.standard.data(forKey:"driver.v1"))
    }
    func start() {
        guard timer == nil else {return}
#if targetEnvironment(simulator)
        if testInputs {
            state.driving=true
            active=true
            sampleTestInput(time)
        }
#endif
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0/60
            motion.startDeviceMotionUpdates()
        } else {detail = "设备不支持体感转向"}
        let clock = Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in self?.tick() }
        timer = clock
        RunLoop.main.add(clock,forMode:.common)
    }
    func standBy() {
        disarm()
        motion.stopDeviceMotionUpdates()
        timer?.invalidate(); timer = nil
        haptics.quiet(); motionOK=false; angle=nil; lastTick=0
    }
    func background() {
        standBy()
        disconnect()
        detail = "已暂停，请重新连接"
    }
    func connect(_ pair:Pairing) {
        disconnect()
        transport = "Wi-Fi"
        settings.preferredBluetooth = false
        searching = true
        message = "正在连接 " + pair.address
        link = LocalLink(pair,received: { [weak self] dash,lane in
            guard let self else {return}
            let name="Wi-Fi · \(lane.rawValue)"
            if self.transport != name {self.transport=name}
            self.receive(dash)
        },notice: { [weak self] in self?.message = $0 },lost:{ [weak self] in self?.lost() })
    }
    func bluetooth() {
        disconnect()
        settings.preferredBluetooth = true
        transport = "蓝牙"
        searching = true
        message = "准备蓝牙服务"
        link = BluetoothLink(received:{ [weak self] in self?.receive($0) },
            notice:{ [weak self] in self?.message = $0 },lost:{ [weak self] in self?.lost() })
    }
    func disconnect() {
        disarm()
        link?.stop()
        link = nil
        if connected { buzz(.disconnected) }
        dash = nil; state = Controls(); lastAck = 0; transport = ""; searching = false; message = "请选择连接方式"
    }
    private func lost() {
        let notify = connected
        disarm()
        dash = nil; state.session = 0; lastAck = 0
        searching = link != nil
        message = "连接中断，请检查电脑端"
        if notify { buzz(.disconnected) }
    }
    func buzz(_ feeling:Feeling, scale:Double=1) {
        let key = feeling.rawValue
        guard !settings.disabled.contains(key) else {return}
        haptics.play(feeling,level:settings.levels[key] ?? feeling.level,scale:scale)
    }

    private func receive(_ d:Dashboard) {
        let old = dash
        if let old, old.session == d.session {
            let diff = d.sequence &- old.sequence
            if diff >= 32768 && old.linked && d.linked { return }
        }
        if state.session != d.session {
            if active || arming { disarm(); detail = "请重新校准" }
            state.session = d.session
        }
        lastAck = time
        dash = d
        if active && d.cabKeysBlocked {
            showKeyNotice("请切回欧卡窗口并检查键盘输入")
        }
        if d.linked && old?.linked != true {
            buzz(.connected)
            searching = false
            message = transport + " 已连接"
            detail = ""
        }
        if (active || arming) && (d.rearm || !d.ready || !d.linked) {
            disarm(); detail = "控制已暂停，请重新校准"
        }
        if arming && d.driving { arming=false; active=true }
        if active && !d.driving && !arming { disarm() }
        guard let old, d.session == old.session, old.live, d.live, active else {return}
        if d.gear != old.gear && d.gear != 0 { buzz(.gear) }
        if d.impactID != old.impactID {buzz(.impact,scale:Double(d.impact)/255)}
        else if d.bumpID != old.bumpID {buzz(.bump,scale:Double(d.bump)/255)}
    }
    func open(_ destination:Panel) { disarm(); panel=destination }
    func arm() {
        guard ready, let angle else {
            if !connected {open(.pairing)} else { detail = "启用 vJoy 并横握手机，屏幕朝向自己" }
            return
        }
        guard panel == nil, !editing else {return}
        clearInputs()
        wheel.calibrate(angle)
        armAt = time; arming = true; active=false
        state.armEvent &+= 1
        state.driving = true
        detail = ""
        Orientation.lock()
        UIApplication.shared.isIdleTimerDisabled = true
        send()
    }
    private func clearInputs() {
        state.steering=0; state.brake=0; state.gas=0; state.pan=0; state.tilt=0; state.buttons=0
        state.enter=false; state.view=nil; keyNotice=""
        look=LookMotion(); buttons=Buttons(); centerGesture=CenterGesture()
    }
    func disarm() {
        let wasDriving = active || arming
        active=false; arming=false; state.driving=false
        clearInputs()
        if wasDriving {send(); Orientation.unlock()}
        UIApplication.shared.isIdleTimerDisabled = false
    }
    private func send() {
        guard let link else {return}
        state.sequence &+= 1
        link.send(state.encoded())
        lastSend=time
    }
    private func sampleButtons(_ now:Double) {
        let mask=buttons.mask(settings.slots,at:now,rows:settings.rows)
        let supported=dash?.supportsCabKeys == true
        let enter=supported && settings.enterVisible && buttons.contains(.enter,at:now)
        let view=supported ? buttons.view(at:now) : nil
        if state.buttons != mask {state.buttons=mask}
        if state.enter != enter {state.enter=enter}
        if state.view != view {state.view=view}
    }
    private func tick() {
        let now=time, dt=lastTick>0 ? now-lastTick : 1/60
        lastTick=now
#if targetEnvironment(simulator)
        if testInputs {
            if active {sampleTestInput(now)}
            return
        }
#endif
        if !keyNotice.isEmpty && now>=keyNoticeUntil {keyNotice=""}
        if let data=motion.deviceMotion {
            if let current=WheelMotion.angle(x:data.gravity.x,y:data.gravity.y),now-data.timestamp<0.25 {
                angle=current; latestMotion=data.timestamp
            }
        }
        let usable=angle != nil && now-latestMotion<0.23
        if motionOK != usable { motionOK = usable }
        guard link != nil else {return}
        if lastAck>0 && now-lastAck>0.65 { lost() }
        if (active || arming) && (!motionOK || dt>0.25 || (arming && now-armAt>1.2)) {
            disarm()
            detail = "控制已暂停，请竖起屏幕并重新校准"
        }
        if active, let angle {
            state.steering=wheel.update(angle,lock:settings.lock,deadZone:settings.deadZone,smoothing:settings.smoothing,dt:dt) * (settings.invertWheel ? -1 : 1)
            if look.step(now,dashboard:dash) {centerView()}
            state.pan=look.x * (settings.invertX ? -1 : 1)
            state.tilt=look.y * (settings.invertY ? -1 : 1)
            sampleButtons(now)
        }
        if active || arming || now-lastSend >= (connected ? 0.065 : 0.105) { send() }
    }
    func pedal(gas:Bool,at position:Double,pressed:Bool) {
        guard canControl else {return}
        let amount=Pedal.amount(position,pressed:pressed,digital:settings.digital)
        if gas {state.gas=amount} else {state.brake=amount}
    }
    func press(_ action:ActionKey,down:Bool) {
        if !down {buttons.release(action);return}
        guard canControl else { return }
        let slot=settings.slots.first{$0.key==action}
        let target=slot?.action ?? action
        if !target.isVJoy && dash?.supportsCabKeys != true {
            showKeyNotice("请更新电脑端以使用键盘快捷键")
            return
        }
        if action.preset != nil { stopLook() }
        let now=time
        buttons.press(action,at:now,action:target,number:slot?.vJoyNumber(in:settings.slots))
#if targetEnvironment(simulator)
        if testInputs {sampleTestInput(now)}
#endif
        buzz(.tap)
    }
    private func showKeyNotice(_ text:String) {
        if keyNotice != text {keyNotice=text}
        keyNoticeUntil=time+2.0
    }
    private func stopLook() {
        look=LookMotion(); centerGesture=CenterGesture()
        state.pan=0; state.tilt=0
    }
    func choose(_ view:CabView) {
        guard settings.viewStripVisible && !editing else {return}
        guard canControl else {showKeyNotice("校准并开始后可切换视角");return}
        press(view.key,down:true)
        press(view.key,down:false)
    }
    func lookStart() {
        if canControl {look.begin(at:time)}
    }
    func glance(_ dx:Double,_ dy:Double) {
        if canControl {look.drag(dx:dx,dy:dy,at:time,sensitivity:settings.sensitivity)}
    }
    func lookEnd(_ position:CGPoint, tapped:Bool) {
        guard canControl else {return}
        look.finish(at:time,autoCenter:settings.autoCenter && !tapped)
        if centerGesture.released(x:Double(position.x),y:Double(position.y),at:time,tapped:tapped) {
            centerView()
        }
    }
    private func centerView() {
        look = LookMotion()
        state.centerEvent &+= 1
        buzz(.center)
    }
}
