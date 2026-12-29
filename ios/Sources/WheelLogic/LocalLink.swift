import Foundation
import Network

protocol Link: AnyObject {
    func send(_ frame: Data)
    func stop()
}

// Use the same authenticated record on both local transports. The driver runs
// send() on the main queue, even while pairing, and supplies the retry clock.
final class LocalLink: Link {
    enum Lane: String { case udp = "UDP", tcp = "TCP" }

    let endpoint: Pairing
    private let port: NWEndpoint.Port
    private let received: (Dashboard,Lane) -> Void
    private let notice: (String) -> Void
    private let lost: () -> Void
    private var connection: NWConnection?
    private var stopped = false
    private var available = false
    private var waitingForPermission = false
    private var reading = false
    private var sending = false
    private var expectingReply = false
    private var lastReply: Double?
    private var openedAt = 0.0
    private var retryAt = 0.0
    private var attempt = 0
    private var lane: Lane = .udp
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ endpoint: Pairing, port: UInt16 = Pairing.port, received: @escaping (Dashboard,Lane)->Void,
         notice: @escaping (String)->Void, lost: @escaping ()->Void) {
        self.endpoint = endpoint
        self.port = NWEndpoint.Port(rawValue: port)!
        self.received = received
        self.notice = notice
        self.lost = lost
        open()
    }

    private func open() {
        lane = attempt.isMultiple(of: 2) ? .udp : .tcp
        let params: NWParameters
        if lane == .udp {
            params = .udp
        } else {
            let tcp = NWProtocolTCP.Options()
            tcp.noDelay = true
            params = NWParameters(tls: nil, tcp: tcp)
        }
        params.prohibitedInterfaceTypes = [.cellular]
        // Keep automatic routing for Ethernet and Personal Hotspot. On a
        // second pass prefer Wi-Fi explicitly when multiple paths exist.
        if attempt % 4 >= 2 && !endpoint.address.hasPrefix("127.") {
            params.requiredInterfaceType = .wifi
        }
        let socket = NWConnection(host: NWEndpoint.Host(endpoint.address),port: port,using: params)
        connection = socket
        openedAt = now
        lastReply = nil
        waitingForPermission = false
        reading = false
        available = false
        sending = false
        expectingReply = false
        if attempt == 0 {
            notice("正在连接 \(endpoint.address) · UDP")
        } else if attempt == 1 {
            notice("UDP 未收到回复，正在尝试 TCP · \(endpoint.address)")
        } else {
            notice("电脑未确认 · \(endpoint.address) · 重试 \(lane.rawValue)\n请核对电脑上的连接诊断，并确认两端网络互通。")
        }
        socket.stateUpdateHandler = { [weak self, weak socket] state in
            guard let self, let socket, self.connection === socket else { return }
            switch state {
            case .ready:
                self.waitingForPermission = false
                self.openedAt = self.now
                self.available = true
                if !self.reading {
                    self.reading = true
                    self.read(socket)
                }
            case .waiting:
                self.available = false
                if case .localNetworkDenied? = socket.currentPath?.unsatisfiedReason {
                    // NWConnection retries when the user grants permission.
                    self.waitingForPermission = true
                    self.notice("本地网络访问未获允许，请在 iPhone 设置中为「掌舵」打开本地网络。")
                } else {
                    self.waitingForPermission = false
                    self.notice("当前网络无法到达 \(self.endpoint.address)，请检查 Wi-Fi 连接。")
                }
            case .failed(let error):
                self.retry("连接失败 · " + error.localizedDescription)
            default: break
            }
        }
        socket.start(queue: .main)
    }

    private func read(_ socket: NWConnection) {
        let completion: @Sendable (Data?,NWConnection.ContentContext?,Bool,NWError?) -> Void =
            { [weak self, weak socket] bytes, _, complete, error in
                guard let self, let socket, self.connection === socket else { return }
                if let bytes, let record = self.endpoint.verified(bytes), let dash = Dashboard(record) {
                    self.lastReply = self.now
                    self.expectingReply = false
                    self.received(dash,self.lane)
                } else if bytes != nil {
                    if self.lane == .tcp {
                        self.retry("电脑回复校验失败，请重新扫描当前配对码。")
                        return
                    }
                    if self.lastReply == nil { self.notice("回复与配对码不匹配，请重新扫码。") }
                }
                guard self.connection === socket else { return }
                if error != nil || (self.lane == .tcp && complete) {
                    self.retry("连接已中断，正在重新连接。")
                } else {
                    self.read(socket)
                }
            }
        if lane == .udp {
            socket.receiveMessage(completion: completion)
        } else {
            // TCP can split one record across packets or combine several.
            socket.receive(minimumIncompleteLength: 52,maximumLength: 52,completion: completion)
        }
    }

    private func cancelSocket() {
        let old = connection
        connection = nil
        available = false
        old?.stateUpdateHandler = nil
        old?.cancel()
    }
    private func retry(_ reason: String) {
        guard !stopped, connection != nil else { return }
        cancelSocket()
        let hadSession = lastReply != nil
        attempt = hadSession ? 0 : attempt + 1
        retryAt = now + (attempt > 1 ? 0.65 : 0.08)
        if hadSession { lost() }
        notice(reason)
    }
    func send(_ frame: Data) {
        guard !stopped else { return }
        if connection == nil {
            if now >= retryAt { open() }
            return
        }
        if waitingForPermission { return }
        if let lastReply {
            if now - lastReply > 0.65 {
                retry("电脑回复超时，已暂停控制。")
                return
            }
        } else if now - openedAt > (lane == .udp ? 1.45 : 2.5) {
            retry("没有收到电脑回复，正在切换连接方式。")
            return
        }
        // At most one unacknowledged TCP report. Never queue old control
        // samples behind retransmissions. The next report uses current input.
        guard let socket = connection, available, !sending, !expectingReply else { return }
        sending = true
        expectingReply = lane == .tcp
        socket.send(content: endpoint.signed(frame),completion: .contentProcessed { [weak self,weak socket] error in
            guard let self, let socket, self.connection === socket else { return }
            self.sending = false
            if let error { self.retry("发送失败 · " + error.localizedDescription) }
        })
    }
    func stop() {
        stopped = true
        cancelSocket()
    }
}
