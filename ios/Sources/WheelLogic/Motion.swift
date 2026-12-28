import Foundation

struct WheelMotion {
    private var zero: Double?
    private var filtered = 0.0
    private var lastAngle = 0.0
    private var accumulated = 0.0

    static func angle(x: Double, y: Double) -> Double? {
        guard hypot(x,y) > 0.23, x.isFinite, y.isFinite else { return nil }
        // Projection of gravity on the screen. Clockwise rotation increases the angle.
        return atan2(x, -y) * 180 / .pi
    }

    mutating func calibrate(_ a: Double) {
        zero = a; lastAngle = a; filtered = 0; accumulated = 0
    }

    mutating func update(_ a: Double, lock: Double, deadZone: Double, smoothing: Double, dt: Double) -> Double {
        guard zero != nil else { return 0 }
        var delta = a - lastAngle
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        lastAngle = a
        accumulated = (accumulated + delta).clamped(-720,720)
        let magnitude = max(0,abs(accumulated)-deadZone) / max(1,lock-deadZone)
        let target = (accumulated < 0 ? -magnitude : magnitude).clamped(-1,1)
        let alpha = smoothing < 0.001 ? 1 : 1-exp(-dt.clamped(0.001,0.15)/smoothing)
        filtered += alpha*(target-filtered)
        return abs(filtered) < 0.001 ? 0 : filtered
    }
}

struct LookMotion {
    private(set) var x = 0.0, y = 0.0
    private var lastMove = 0.0
    private var returnAt: Double?
    private var travelX = 0.0, travelY = 0.0
    private var lastStep = 0.0
    private var hadHeadData = false
    private var horizontalPolarity = 1.0, verticalPolarity = 1.0
    private(set) var isDragging = false

    mutating func begin(at time: Double) {
        returnAt = nil; isDragging = true; lastMove = time; x = 0; y = 0
        hadHeadData = false
        horizontalPolarity = 1; verticalPolarity = 1
    }
    mutating func drag(dx: Double, dy: Double, at time: Double, sensitivity: Double) {
        guard isDragging else { return }
        let dt = (time - lastMove).clamped(1/120,0.07)
        x = (dx / dt * sensitivity / 410).clamped(-1,1)
        y = (dy / dt * sensitivity / 410).clamped(-1,1)
        travelX = (travelX+x*dt).clamped(-1.4,1.4)
        travelY = (travelY+y*dt).clamped(-0.6,0.6)
        lastMove = time
    }
    mutating func finish(at time: Double, autoCenter: Bool) {
        isDragging = false
        x = 0; y = 0
        returnAt = autoCenter ? time+0.09 : nil
        lastStep = time
    }
    // A final short preset pulse removes accumulated error from drift and game dead zones.
    mutating func step(_ time: Double, dashboard: Dashboard?) -> Bool {
        if isDragging && time-lastMove > 0.055 { x=0; y=0 }
        guard let start = returnAt, time >= start else { return false }
        let dt = (time-lastStep).clamped(0.001,0.045)
        lastStep = time
        var horizontal=travelX, vertical=travelY
        if let yaw=dashboard?.yaw, let pitch=dashboard?.pitch {
            if !hadHeadData {
                // The user may invert either camera axis in the game or on the phone.
                if abs(travelX)>0.015 && yaw*travelX<0 { horizontalPolarity = -1 }
                if abs(travelY)>0.015 && pitch*travelY<0 { verticalPolarity = -1 }
                hadHeadData=true
            }
            horizontal = yaw/120*horizontalPolarity
            vertical = pitch/120*verticalPolarity
        } else if hadHeadData {
            // Never continue driving the camera with a stale head orientation.
            self = LookMotion()
            return true
        }
        if time-start > 1.35 || (abs(horizontal)<0.025 && abs(vertical)<0.025) {
            self = LookMotion()
            return true
        }
        x = (-horizontal*5.0).clamped(-1,1)
        y = (-vertical*5.0).clamped(-1,1)
        travelX += x*dt; travelY += y*dt
        return false
    }
}

struct CenterGesture {
    private var lastTime = -1.0, lastX = 0.0, lastY = 0.0
    mutating func released(x:Double,y:Double,at now:Double,tapped:Bool) -> Bool {
        guard tapped else {lastTime = -1; return false}
        if lastTime >= 0, now >= lastTime, now-lastTime < 0.34, hypot(x-lastX,y-lastY)<50 {
            lastTime = -1
            return true
        }
        lastTime=now; lastX=x; lastY=y
        return false
    }
}
