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
        XCTAssertEqual(new.slots.filter{!$0.key.isVJoy && $0.visible}.map(\.key),[.enter,.cabPad])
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
        XCTAssertEqual(keys.mask(new.slots,at:4),0x7fffffff)
    }
    func testCabKeysRemainInsideOneBluetoothRecord() throws {
        XCTAssertEqual(CabView.keypad.map{$0.map(\.number)}, [[7,8,9],[4,5,6]])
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
                XCTAssertEqual(left.y,layout.centerY)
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
