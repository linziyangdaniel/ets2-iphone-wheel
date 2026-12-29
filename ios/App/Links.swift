import Foundation
import CoreBluetooth

final class BluetoothLink: NSObject, Link, CBPeripheralManagerDelegate {
    private let service = CBUUID(string:"691E4200-7C83-4999-9090-18D137E11001")
    private let controls = CBUUID(string:"691E4201-7C83-4999-9090-18D137E11001")
    private let dashboard = CBUUID(string:"691E4202-7C83-4999-9090-18D137E11001")
    private var manager: CBPeripheralManager?
    private var input: CBMutableCharacteristic?
    private var peer: CBCentral?
    private var congested = false
    private let received: (Dashboard) -> Void
    private let notice: (String) -> Void
    private let lost: () -> Void

    init(received: @escaping (Dashboard)->Void, notice: @escaping (String)->Void, lost: @escaping ()->Void) {
        self.received = received; self.notice = notice; self.lost = lost
        super.init()
        manager = CBPeripheralManager(delegate: self,queue: .main)
    }
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        peer = nil; input = nil; congested = false
        guard peripheral.state == .poweredOn else {
            lost()
            switch peripheral.state {
            case .unauthorized: notice("请在设置中允许掌舵使用蓝牙")
            case .unsupported: notice("此机型不支持低功耗蓝牙")
            case .poweredOff: notice("请打开 iPhone 蓝牙")
            default: notice("等待蓝牙就绪")
            }
            return
        }
        peripheral.removeAllServices()
        let tx = CBMutableCharacteristic(type: controls,properties: [.notify,.notifyEncryptionRequired],
                                         value: nil,permissions: [])
        let rx = CBMutableCharacteristic(type: dashboard,properties: [.write],
                                         value: nil,permissions: [.writeEncryptionRequired])
        input = tx
        let group = CBMutableService(type: service,primary: true)
        group.characteristics = [tx,rx]
        peripheral.add(group)
    }
    private func advertise(_ peripheral: CBPeripheralManager) {
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey:[service],
                                     CBAdvertisementDataLocalNameKey:"Wheel"])
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error { notice(error.localizedDescription); return }
        advertise(peripheral)
    }
    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        notice(error?.localizedDescription ?? "正在广播 · 请在电脑端搜索并连接 Wheel")
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        guard characteristic.uuid == controls, peer == nil || peer?.identifier == central.identifier else {return}
        peripheral.stopAdvertising()
        peer = central
        congested = false
        peripheral.setDesiredConnectionLatency(.low, for: central)
        notice("已订阅 · 等待电脑回应")
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard peer?.identifier == central.identifier else {return}
        peer = nil; congested = false; lost()
        if peripheral.state == .poweredOn { advertise(peripheral) }
    }
    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let request = requests.first else { return }
        guard requests.count == 1, request.characteristic.uuid == dashboard, request.offset == 0,
              request.central.identifier == peer?.identifier, let data = request.value, let dash = Dashboard(data) else {
            peripheral.respond(to: request,withResult: .requestNotSupported)
            return
        }
        peripheral.respond(to: request,withResult: .success)
        received(dash)
    }
    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) { congested = false }
    func send(_ frame: Data) {
        guard !congested, let input, let peer, let manager, manager.state == .poweredOn else {return}
        congested = !manager.updateValue(frame,for: input,onSubscribedCentrals:[peer])
    }
    func stop() {
        manager?.delegate = nil
        if manager?.state == .poweredOn {
            manager?.stopAdvertising()
            manager?.removeAllServices()
        }
        manager = nil; peer = nil; input = nil
    }
}
