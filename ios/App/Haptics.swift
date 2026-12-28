import CoreHaptics
import UIKit

enum Feeling: String, CaseIterable, Identifiable, Codable {
    case tap = "按键", center = "视角回正", connected = "连接成功", disconnected = "断开连接"
    case gear = "换挡", bump = "路面颠簸", impact = "车辆冲击"
    var id: String { rawValue }
    var level: Double {
        switch self {
        case .tap: return 0.35
        case .center, .connected: return 0.5
        case .gear: return 0.62
        case .disconnected, .impact: return 0.9
        case .bump: return 0.4
        }
    }
}

final class Feedback {
    private let queue=DispatchQueue(label:"wheel.feedback",qos:.userInitiated)
    private var engine: CHHapticEngine?
    private var last: [Feeling:TimeInterval] = [:]
    static var supported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }
    func play(_ type: Feeling, level: Double, scale: Double = 1) {
        guard Self.supported, level > 0, scale > 0 else {return}
        // Core Haptics may cold-start its server. Keep the 60 Hz control loop independent.
        queue.async { [weak self] in self?.perform(type,level:level,scale:scale) }
    }
    private func perform(_ type: Feeling, level: Double, scale: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now-(last[type] ?? 0) > (type == .bump ? 0.13 : 0.055) else {return}
        last[type] = now
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                e.playsHapticsOnly = true
                e.isAutoShutdownEnabled = true
                engine = e
            }
            guard let engine else {return}
            try engine.start()
            let strength = Float((level*scale).clamped(0,1))
            let sharpness: Float
            switch type {
            case .bump: sharpness = 0.14
            case .impact, .gear: sharpness = 0.45
            default: sharpness = 0.83
            }
            let count = type == .disconnected ? 3 : (type == .connected ? 2 : 1)
            let events = (0..<count).map { index in
                CHHapticEvent(eventType: .hapticTransient,parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity,value: strength),
                    CHHapticEventParameter(parameterID: .hapticSharpness,value: sharpness)
                ],relativeTime: Double(index)*0.105)
            }
            let pattern = try CHHapticPattern(events: events,parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch { self.engine = nil }
    }
    func quiet() {
        queue.async { [weak self] in
            self?.engine?.stop()
            self?.engine=nil
        }
    }
}
