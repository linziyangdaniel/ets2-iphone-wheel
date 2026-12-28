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
}
