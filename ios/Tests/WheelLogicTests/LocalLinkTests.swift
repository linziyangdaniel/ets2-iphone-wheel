import Foundation
import Network
import XCTest
@testable import WheelLogic

// A real loopback peer with the same 52-byte wire format as the Windows relay.
// All socket callbacks and the simulated driver's tick run on the main queue.
private final class LocalPeer {
    let listener: NWListener
    private var clients: [NWConnection] = []
    let pair: Pairing
    let tcp: Bool
    var silent: Bool
    var reports = 0
    var invalid = 0
    var port: UInt16?
    var error: NWError?
    init(pair: Pairing,tcp: Bool,port: UInt16 = 0,silent: Bool = false) throws {
        self.pair = pair
        self.tcp = tcp
        self.silent = silent
        let parameters: NWParameters = tcp ? .tcp : .udp
        let bindPort: NWEndpoint.Port = port == 0 ? .any : NWEndpoint.Port(rawValue:port)!
        parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:bindPort)
        listener = try NWListener(using:parameters,on:bindPort)
        listener.stateUpdateHandler = { [weak self] state in
            guard let self else {return}
            if case .ready = state { self.port = self.listener.port?.rawValue }
            if case .failed(let error) = state { self.error = error }
        }
        listener.newConnectionHandler = { [weak self] client in
            guard let self else {client.cancel();return}
            self.clients.append(client)
            client.start(queue:.main)
            self.read(client)
        }
        listener.start(queue:.main)
    }
    func read(_ client:NWConnection) {
        let consume: @Sendable (Data?,NWConnection.ContentContext?,Bool,NWError?) -> Void =
            { [weak self, weak client] data,_,_,err in
                guard let self, let client, let data, err == nil else {return}
                guard let frame = self.pair.verified(data),frame[0] == 0x51 else {self.invalid += 1;return}
                self.reports += 1
                if !self.silent {
                    var reply = Data(repeating:0,count:20)
                    reply[0] = 0x52
                    reply[1] = frame[4] == 77 ? 0x30 : 0x20
                    reply[2] = frame[2]; reply[3] = frame[3]; reply[4] = 77
                    let bytes = self.pair.signed(reply)
                    if self.tcp {
                        client.send(content:bytes.prefix(11),completion:.contentProcessed { [weak client] _ in
                            client?.send(content:Data(bytes.dropFirst(11)),completion:.idempotent)
                        })
                    } else {
                        client.send(content:bytes,completion:.idempotent)
                    }
                }
                self.read(client)
            }
        if tcp { client.receive(minimumIncompleteLength:52,maximumLength:52,completion:consume) }
        else {client.receiveMessage(completion:consume)}
    }
    func stop() {
        listener.cancel()
        clients.forEach { $0.cancel() }
    }
}

final class LocalLinkTests: XCTestCase {
    @MainActor private func ready(_ peer:LocalPeer) async throws -> UInt16 {
        for _ in 0..<200 {
            if let port = peer.port, port != 0 {return port}
            if let error = peer.error {throw error}
            try await Task.sleep(nanoseconds:20_000_000)
        }
        throw PeerFailure.listenerTimedOut
    }
    private enum PeerFailure: Error {case listenerTimedOut}

    @MainActor private func handshake(fallback:Bool) async throws {
        let pair = Pairing(address:"127.0.0.1",code:String(repeating:"12",count:16))!
        let udp = try LocalPeer(pair:pair,tcp:false,silent:fallback)
        defer {udp.stop()}
        let port = try await ready(udp)
        let tcp = try LocalPeer(pair:pair,tcp:true,port:port)
        defer {tcp.stop()}
        let streamPort = try await ready(tcp)
        XCTAssertEqual(streamPort,port)
        var controls = Controls()
        var linked:LocalLink.Lane?
        var losses = 0
        var messages:[String] = []
        let link = LocalLink(pair,port:port,received:{ dash,lane in
            controls.session = dash.session
            if dash.linked {linked = lane}
        },notice:{messages.append($0)},lost:{losses += 1})
        defer {link.stop()}
        for _ in 0..<240 {
            controls.sequence &+= 1
            link.send(controls.encoded())
            try await Task.sleep(nanoseconds:25_000_000)
            if linked != nil {break}
        }
        XCTAssertEqual(linked,fallback ? .tcp : .udp,messages.joined(separator:" / "))
        XCTAssertEqual(controls.session,77)
        XCTAssertEqual(losses,0)
        XCTAssertGreaterThan(udp.reports,0)
        XCTAssertEqual(udp.invalid+tcp.invalid,0)
        if fallback {
            XCTAssertGreaterThanOrEqual(tcp.reports,2)
            tcp.silent = true
            let acknowledged = tcp.reports
            for _ in 0..<50 {
                controls.sequence &+= 1
                link.send(controls.encoded())
                try await Task.sleep(nanoseconds:20_000_000)
                if losses != 0 {break}
            }
            XCTAssertEqual(tcp.reports,acknowledged+1,"Old inputs must not queue while waiting for an ack")
            XCTAssertEqual(losses,1,"A dead transport must disarm the driver")
        } else {
            XCTAssertEqual(tcp.reports,0)
        }
    }
    @MainActor func testUDPRemainsPreferred() async throws {try await handshake(fallback:false)}
    @MainActor func testSilentUDPFallsBackToFramedTCP() async throws {try await handshake(fallback:true)}
}
