import XCTest
@testable import WheelLogic

final class WheelLogicTests: XCTestCase {
    func testPedalAndShortButtonPress() {
        XCTAssertEqual(Pedal.amount(0.7,pressed:true,digital:true),1)
        XCTAssertEqual(Pedal.amount(0.7,pressed:true,digital:false),0.3,accuracy:0.0001)
        XCTAssertEqual(Pedal.amount(-1,pressed:false,digital:true),0)
        var button=Buttons()
        button.press(.right,at:10)
        button.release(.right)
        XCTAssertEqual(button.mask(Slot.originals,at:10.04),64)
        XCTAssertEqual(button.mask(Slot.originals,at:10.14),0)
        button.press(.horn,at:12)
        XCTAssertNotEqual(button.mask(Slot.originals,at:14),0)
        button.release(.horn)
        XCTAssertEqual(button.mask(Slot.originals,at:14.001),0)
    }
    func testLayoutAndFeedbackPersistence() throws {
        var o=Options()
        o.slots[2].x=0.4
        o.slots[1].number=31
        o.slots[5].visible=false
        o.disabled.insert("换挡")
        o.levels["路面颠簸"]=0.8
        XCTAssertEqual(Options.restored(from:try JSONEncoder().encode(o)),o)
        o.slots[0].number=32
        XCTAssertEqual(Options.restored(from:try JSONEncoder().encode(o)),Options())
    }
    func testAllVJoySlotsAndLegacyLayout() throws {
        var old=Options()
        old.slots=Array(old.slots.prefix(14))
        old.slots[0].y=0.25
        old.smoothing=0.075
        var new=Options.restored(from:try JSONEncoder().encode(old))
        let joy=new.slots.filter { $0.key.isVJoy }
        XCTAssertEqual(joy.map(\.number),Array(1...31))
        XCTAssertEqual(joy.filter(\.visible),old.slots)
        XCTAssertEqual(new.slots.filter{!$0.key.isVJoy && $0.visible}.map(\.key),[.enter,.sideShortcut])
        XCTAssertEqual(new.smoothing,0.075)
        var keys=Buttons()
        keys.press(.windowUp,at:1)
        XCTAssertEqual(keys.mask(new.slots,at:2),0)
        new.slots[30].visible=true
        new.slots[30].customName="抬桥"
        XCTAssertEqual(keys.mask(new.slots,at:2),UInt32(1)<<30)
        XCTAssertEqual(Options.restored(from:try JSONEncoder().encode(new)).slots[30].title,"抬桥")
        for i in new.slots.indices {
            keys.press(new.slots[i].key,at:3)
            new.slots[i].visible=true
        }
        XCTAssertEqual(keys.mask(new.slots,at:3.04),0x7fffffff)
        let held=new.slots.filter{$0.key.isVJoy && $0.action.followsTouch}.reduce(UInt32(0)) {
            $0 | (UInt32(1)<<($1.number-1))
        }
        XCTAssertEqual(keys.mask(new.slots,at:4),held)
    }
    func testEverySwitchPulsesTwiceEvenWithoutTouchUp() {
        var slots=Slot.originals
        for i in slots.indices {slots[i].visible=true}
        let switches=slots.filter{$0.key.isVJoy && !$0.action.followsTouch}
        for key in [ActionKey.left,.right,.high,.lights,.hazard,.park,.cruise,.wiper,.camera,.beacon,.map] {
            XCTAssertTrue(switches.contains{$0.key==key})
        }
        for slot in switches {
            var keys=Buttons()
            let bit=UInt32(1)<<(slot.number-1)
            // A lit glass face used to be able to lose its first touch-up.
            // The next tap several seconds later must produce another edge.
            for t in [1.0,5.0] {
                keys.press(slot.key,at:t,number:slot.number)
                var edgeCount=0
                var previous:UInt32=0
                for i in 0..<120 {
                    let now=t+Double(i)/60
                    let mask=keys.mask(slots,at:now)
                    var frame=Controls()
                    frame.driving=true
                    frame.buttons=mask
                    let encoded=frame.encoded()
                    let report=encoded[14..<18].enumerated().reduce(UInt32(0)) {
                        $0 | (UInt32($1.element)<<($1.offset*8))
                    }
                    XCTAssertEqual(report,mask)
                    if report & ~previous == bit {edgeCount+=1}
                    previous=report
                }
                XCTAssertEqual(edgeCount,1,slot.title)
                XCTAssertEqual(previous,0,slot.title)
            }
        }
    }
    func testFastRepeatHasNeutralReportsAndNoDuplicateEdges() {
        for period in [1.0/60,1.0/30,0.050] {
            for separation in [0.045,0.095,0.120,0.145,0.5,3] {
                var keys=Buttons()
                let slots=Slot.originals
                var previous=false, second=false, rises=0, falls=0
                keys.press(.left,at:0)
                keys.release(.left)
                for i in 0...Int((separation+0.5)/period) {
                    let time=Double(i)*period
                    if !second && time>=separation {
                        keys.press(.left,at:separation)
                        keys.release(.left)
                        second=true
                    }
                    let on=keys.mask(slots,at:time)&1 != 0
                    if on != previous {
                        if on {rises+=1} else {falls+=1}
                        previous=on
                    }
                }
                XCTAssertEqual(rises,2)
                XCTAssertEqual(falls,2)
            }
        }
    }
    func testSwitchAliasRespectsGapAndDoesNotBlockOtherButtons() {
        var opts=Options()
        opts.shortcutAction = .left
        var b=Buttons()
        b.press(.left,at:0,number:1)
        b.press(.sideShortcut,at:0.05,action:opts.shortcutAction,number:1)
        b.press(.right,at:0.09,number:7)
        XCTAssertEqual(b.mask(opts.slots,at:0.1),65)
        XCTAssertEqual(b.mask(opts.slots,at:0.14),64)
        XCTAssertEqual(b.mask(opts.slots,at:0.23),1)
        XCTAssertEqual(b.mask(opts.slots,at:0.32),0)
        b.press(.left,at:1,number:1)
        b.press(.left,at:1.06,number:1)
        b=Buttons()
        XCTAssertEqual(b.mask(opts.slots,at:1.18),0,"disarm drops any queued switch")
    }
    func testHeldFunctionsReleaseWithoutAnExtraTap() {
        var slots=Slot.originals
        for i in slots.indices {slots[i].visible=true}
        for key in [ActionKey.horn,.airHorn,.engineBrake,.windowUp,.windowDown,.enter,.attach,.engine,.cruiseDown,.cruiseUp] {
            var b=Buttons()
            b.press(key,at:1)
            XCTAssertTrue(b.contains(key,at:4),key.rawValue)
            b.release(key)
            XCTAssertFalse(b.contains(key,at:4.01),key.rawValue)
            XCTAssertEqual(b.mask(slots,at:4.01),0)
        }
    }
    func testCabKeysRemainInsideOneBluetoothRecord() throws {
        XCTAssertEqual(CabView.leftToRight.map(\.number),[4,7,5,8,9,6])
        XCTAssertEqual(CabView.leftToRight.map(\.shortTitle),["向左","左前","正前","中间","右前","向右"])
        XCTAssertEqual(Set(CabView.leftToRight),Set(CabView.allCases))
        var input=Controls()
        input.enter=true
        input.view = .rightFront
        XCTAssertEqual(input.encoded()[1],0)
        input.driving=true
        input.gas=1
        input.buttons=0x7fffffff
        for view in CabView.allCases {
            input.view=view
            let frame=input.encoded()
            XCTAssertEqual(frame.count,20)
            XCTAssertEqual(frame[1],3+view.rawValue*4)
            XCTAssertEqual(frame[10],255)
            XCTAssertEqual(frame[14],255)
            XCTAssertEqual(frame[17],127)
        }
        let flags=try XCTUnwrap(Dashboard(Data(hex:"52730500785634128403090300000000B80B50FB")!))
        XCTAssertTrue(flags.supportsCabKeys && flags.cabKeysBlocked)
        var keys=Buttons()
        keys.press(.lookRightFront,at:10)
        keys.release(.lookRightFront)
        XCTAssertEqual(keys.view(at:10.03),.rightFront)
        keys.press(.lookAhead,at:10.04)
        XCTAssertEqual(keys.view(at:10.05),.ahead)
        keys.release(.lookAhead)
        XCTAssertNil(keys.view(at:10.2))
        XCTAssertEqual(keys.mask(Slot.originals,at:10.05),0)
    }
    func testRowsPersistAndReclaimPedalSpace() throws {
        var o=Options()
        let slots=o.slots
        var pressed=Buttons()
        pressed.press(.left,at:2);pressed.press(.shiftDown,at:2)
        XCTAssertEqual(pressed.mask(slots,at:2.1,rows:.top),1)
        XCTAssertEqual(pressed.mask(slots,at:2.1,rows:.bottom),128)
        XCTAssertEqual(pressed.mask(slots,at:2.1,rows:.none),0)
        for mode in ShortcutRows.allCases {
            o.rows=mode
            XCTAssertEqual(Options.restored(from:try JSONEncoder().encode(o)).rows,mode)
            XCTAssertEqual(slots.filter(mode.shows).count,2+(mode.topEnabled ? 7:0)+(mode.bottomEnabled ? 7:0))
            for width in [588.0,647.0,813.0,904.0] {
                let layout=CockpitLayout(width:width,height:264,slots:slots,rows:mode)
                XCTAssertGreaterThanOrEqual(layout.centerHeight,140)
                if mode.topEnabled {XCTAssertGreaterThanOrEqual(layout.top-layout.keyHeight,14)}
                else {XCTAssertEqual(layout.top,6)}
                if mode.bottomEnabled {XCTAssertGreaterThanOrEqual(layout.bottom-layout.keyHeight,14)}
                else {XCTAssertEqual(layout.bottom,6)}
                let left=layout.position(slots[32])
                let right=layout.position(slots[31])
                XCTAssertGreaterThan(left.x-layout.keyWidth/2,layout.pedalWidth+10)
                XCTAssertLessThan(right.x+layout.keyWidth/2,width-layout.pedalWidth-10)
                XCTAssertEqual(left.y,layout.telemetryY)
                XCTAssertEqual(right.y,layout.telemetryY)
            }
        }
    }
    func testUpgradeReusesOldCabButtonAndPreservesLayout() throws {
        var saved=Options()
        saved.rows = .bottom
        saved.lock=125
        saved.slots[3].number=20
        saved.slots[3].customName="警告"
        saved.enterVisible=false
        let i=try XCTUnwrap(saved.slots.firstIndex{$0.key == .sideShortcut})
        saved.slots[i].x=0.17
        saved.slots[i].y=0.35
        saved.slots[i].size=1.2
        saved.slots[i].visible=false
        var json=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(saved)) as? [String:Any])
        var buttons=try XCTUnwrap(json["slots"] as? [[String:Any]])
        buttons[i]["key"]="舱内视角"
        buttons[i].removeValue(forKey:"linkedAction")
        json["slots"]=buttons
        json.removeValue(forKey:"savedViewStrip")
        let restored=Options.restored(from:try JSONSerialization.data(withJSONObject:json))
        XCTAssertEqual(restored,saved)
        XCTAssertEqual(restored.shortcutAction,.map)
        XCTAssertFalse(restored.enterVisible)
        XCTAssertFalse(restored.shortcutVisible)
        XCTAssertTrue(restored.viewStripVisible)
    }
    func testIndependentVisibilityAndReset() throws {
        var o=Options()
        o.lock=115
        o.shortcutAction = .attach
        for rows in ShortcutRows.allCases {
            o.rows=rows
            for mask in 0..<8 {
                o.viewStripVisible = mask & 1 != 0
                o.enterVisible = mask & 2 != 0
                o.shortcutVisible = mask & 4 != 0
                let stored=Options.restored(from:try JSONEncoder().encode(o))
                XCTAssertEqual(stored,o)
                XCTAssertEqual(stored.viewStripVisible,mask & 1 != 0)
                XCTAssertEqual(stored.shortcutAction,.attach)
                let visible=stored.slots.filter(rows.shows).map(\.key)
                XCTAssertEqual(visible.contains(.enter),mask & 2 != 0)
                XCTAssertEqual(visible.contains(.sideShortcut),mask & 4 != 0)
            }
        }
        o.viewStripVisible=false
        o.enterVisible=false
        o.shortcutVisible=false
        o.resetLayout()
        XCTAssertEqual(o.rows,.both)
        XCTAssertTrue(o.enterVisible && o.shortcutVisible && o.viewStripVisible)
        XCTAssertEqual(o.shortcutAction,.map)
        XCTAssertEqual(o.lock,115)
    }
    func testShortcutSharesMappingAndKeepsIndependentTouches() throws {
        var o=Options()
        var buttons=Buttons()
        let side=try XCTUnwrap(o.slots.firstIndex{$0.key == .sideShortcut})
        let map=try XCTUnwrap(o.slots.firstIndex{$0.key == .map})
        let horn=try XCTUnwrap(o.slots.firstIndex{$0.key == .horn})
        XCTAssertFalse(o.slots[map].visible)
        buttons.press(.sideShortcut,at:0,action:o.shortcutAction)
        buttons.release(.sideShortcut)
        XCTAssertEqual(buttons.mask(o.slots,at:0.09,rows:.none),UInt32(1)<<25)
        XCTAssertEqual(buttons.mask(o.slots,at:0.13,rows:.none),0)
        o.slots[side].customName="路线"
        o.shortcutAction = .horn
        o.slots[horn].number=31
        o.slots[horn].customName="鸣笛"
        XCTAssertEqual(o.slots[side].label(in:o.slots),"鸣笛")
        XCTAssertEqual(o.slots[side].mapping(in:o.slots),"按钮 31")
        buttons.press(.horn,at:1)
        buttons.press(.sideShortcut,at:1,action:o.shortcutAction)
        buttons.release(.sideShortcut)
        XCTAssertEqual(buttons.mask(o.slots,at:1.07,rows:.none),0)
        XCTAssertEqual(buttons.mask(o.slots,at:1.07),UInt32(1)<<30)
        buttons.press(.sideShortcut,at:2,action:o.shortcutAction)
        buttons.release(.horn)
        XCTAssertEqual(buttons.mask(o.slots,at:3,rows:.none),UInt32(1)<<30)
        o.shortcutVisible=false
        XCTAssertEqual(buttons.mask(o.slots,at:3),0)
        o.shortcutAction = .enter
        XCTAssertEqual(o.shortcutAction,.horn)
    }
    func testViewStripFitsBetweenPedalsBelowTelemetry() {
        let slots=Slot.originals
        let sizes:[(Double,Double)]=[(544,240),(588,264),(647,290),(730,316),(813,330),(904,358)]
        for rows in ShortcutRows.allCases {
            for (w,h) in sizes {
                let layout=CockpitLayout(width:w,height:h,slots:slots,rows:rows)
                let hidden=CockpitLayout(width:w,height:h,slots:slots,rows:rows,viewStripVisible:false)
                XCTAssertEqual(layout.viewWidth*6+5*6,layout.stripWidth,accuracy:0.001)
                XCTAssertGreaterThanOrEqual(layout.viewWidth,44)
                XCTAssertGreaterThanOrEqual(layout.stripHeight,38)
                XCTAssertGreaterThanOrEqual((w-layout.stripWidth)/2,layout.pedalWidth+15)
                XCTAssertGreaterThanOrEqual(layout.telemetryHeight,78)
                XCTAssertGreaterThanOrEqual(layout.stripTop-layout.top-layout.telemetryHeight,5.99)
                XCTAssertEqual(layout.stripTop+layout.stripHeight,h-layout.bottom,accuracy:0.001)
                XCTAssertEqual(hidden.telemetryY,hidden.centerY)
                XCTAssertEqual(hidden.stripHeight+hidden.stripGap,0)
                XCTAssertEqual(hidden.telemetryHeight,layout.centerHeight)
                XCTAssertGreaterThan(hidden.telemetryHeight,layout.telemetryHeight)
                for slot in slots where slot.isSideControl {
                    let p=layout.position(slot)
                    XCTAssertLessThan(p.y+slot.size*layout.keyHeight/2,layout.stripTop)
                    XCTAssertGreaterThan(abs(w/2-p.x)-slot.size*layout.keyWidth/2,layout.dialWidth(slots)/2)
                    XCTAssertEqual(hidden.position(slot).y,hidden.telemetryY)
                }
            }
        }
    }
    func testSharedWireFormat() throws {
        let packet = Controls(sequence: 65534,session: 0x12345678,driving: true,
            steering: -0.5,gas: 0.5,brake: 1,pan: 1,tilt: -1,buttons: 0x1234,centerEvent: 6,armEvent: 3)
        XCTAssertEqual(packet.encoded(),Data(hex:"5101FEFF7856341200C080FF7F81341200000603"))
        let d = try XCTUnwrap(Dashboard(Data(hex:"52130500785634128403090300000000B80B50FB")!))
        XCTAssertTrue(d.linked && d.ready && d.live && !d.driving)
        XCTAssertEqual(d.speed,90); XCTAssertEqual(d.gear,9)
        XCTAssertEqual(d.session,0x12345678)
        XCTAssertEqual(d.yaw,30); XCTAssertEqual(d.pitch,-12)
        XCTAssertNil(Dashboard(Data()))
    }
    func testPairing() throws {
        let p = try XCTUnwrap(Pairing(qr:"ETS2W1|192.168.1.2|00112233445566778899AABBCCDDEEFF"))
        let shared = try XCTUnwrap(Data(hex:"5101FEFF7856341200C080FF7F81341200000603"))
        XCTAssertEqual(p.signed(shared).suffix(32),Data(hex:"44491E45A299917B14D6698277FE089186AE1622AB748ABE79EE25AA340D2CF8"))
        XCTAssertNil(Pairing(qr:"ETS2W1|bad|0000"))
        var d = p.signed(Controls().encoded())
        XCTAssertEqual(p.verified(d),Controls().encoded())
        d[3] ^= 2
        XCTAssertNil(p.verified(d))
    }
    func testWheel() throws {
        var motion = WheelMotion()
        XCTAssertNil(WheelMotion.angle(x:0,y:0))
        let center = try XCTUnwrap(WheelMotion.angle(x:1,y:0))
        XCTAssertEqual(center,90,accuracy:0.001)
        motion.calibrate(178)
        XCTAssertEqual(motion.update(-179,lock:90,deadZone:3,smoothing:0,dt:0.02),0,accuracy:0.001)
        XCTAssertEqual(motion.update(-90,lock:90,deadZone:3,smoothing:0,dt:0.02),1)
        motion.calibrate(-90)
        XCTAssertEqual(motion.update(-135,lock:90,deadZone:0,smoothing:0,dt:0.02),-0.5)
    }
    func testLook() {
        var look = LookMotion()
        look.begin(at:0)
        look.drag(dx:25,dy:0,at:0.04,sensitivity:1)
        XCTAssertGreaterThan(look.x,0)
        look.finish(at:0.05,autoCenter:false)
        XCTAssertFalse(look.step(1,dashboard:nil))
        XCTAssertEqual(look.x,0)
        look.begin(at:2)
        look.drag(dx:20,dy:0,at:2.04,sensitivity:1)
        look.finish(at:2.05,autoCenter:true)
        XCTAssertFalse(look.step(2.16,dashboard:nil))
        XCTAssertLessThan(look.x,0)
        XCTAssertTrue(look.step(4,dashboard:nil))
        XCTAssertEqual(look.x,0)
        look.begin(at:5)
        look.finish(at:5.1,autoCenter:true)
        look.begin(at:5.2)
        XCTAssertFalse(look.step(8,dashboard:nil))
    }
    func testCameraFeedbackAndInterruptedReturn() throws {
        let dash=try XCTUnwrap(Dashboard(Data(hex:"52130500785634128403090300000000B80B50FB")!))
        var look=LookMotion()
        look.begin(at:0)
        look.drag(dx:-22,dy:12,at:0.05,sensitivity:1)
        look.finish(at:0.07,autoCenter:true)
        XCTAssertFalse(look.step(0.18,dashboard:dash))
        XCTAssertGreaterThan(look.x,0)
        XCTAssertLessThan(look.y,0)
        XCTAssertTrue(look.step(0.21,dashboard:nil))
        XCTAssertEqual(look.x,0)
        XCTAssertEqual(look.y,0)
        XCTAssertFalse(look.step(0.25,dashboard:dash))
    }
    func testDoubleTapDoesNotConfuseDragsOrDistantTaps() {
        var gesture=CenterGesture()
        XCTAssertFalse(gesture.released(x:3,y:50,at:1,tapped:true))
        XCTAssertFalse(gesture.released(x:90,y:40,at:1.1,tapped:true))
        XCTAssertFalse(gesture.released(x:94,y:44,at:1.2,tapped:false))
        XCTAssertFalse(gesture.released(x:93,y:55,at:1.3,tapped:true))
        XCTAssertFalse(gesture.released(x:93,y:55,at:2,tapped:true))
        XCTAssertTrue(gesture.released(x:100,y:48,at:2.18,tapped:true))
        XCTAssertFalse(gesture.released(x:101,y:48,at:2.29,tapped:true))
    }
}
