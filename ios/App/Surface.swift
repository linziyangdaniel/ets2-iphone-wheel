import SwiftUI
import UIKit

// Each view owns one UITouch. Crossing a boundary can't start a different control.
struct FingerSurface: UIViewRepresentable {
    var label: String
    var identifier: String? = nil
    var start: (CGPoint,CGSize)->Void = {_,_ in}
    var moved: (CGPoint,CGSize,CGPoint)->Void = {_,_,_ in}
    var end: (CGPoint,Bool)->Void = {_,_ in}

    func makeUIView(context:Context) -> Pad {
        let view = Pad()
        view.isMultipleTouchEnabled = false
        view.isExclusiveTouch = false
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityLabel = label
        view.accessibilityIdentifier = identifier
        view.accessibilityTraits = .allowsDirectInteraction
        view.surface = self
        return view
    }
    func updateUIView(_ uiView:Pad,context:Context) {
        uiView.surface = self
        uiView.accessibilityLabel=label
        uiView.accessibilityIdentifier=identifier
    }
    static func dismantleUIView(_ uiView:Pad,coordinator:()) {
        uiView.cancelActiveTouch()
        uiView.surface = nil
    }
    final class Pad: UIView {
        var surface: FingerSurface?
        private var held: UITouch?
        private var owner: FingerSurface?
        private var origin = CGPoint.zero
        private var last = CGPoint.zero
        private var began = 0.0
        private var isTap = false
        override func touchesBegan(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard held == nil, let touch=touches.first else {return}
            held = touch
            owner = surface
            origin = touch.location(in:self); last=origin; began=touch.timestamp; isTap=true
            owner?.start(origin,bounds.size)
        }
        override func touchesMoved(_ touches:Set<UITouch>, with event:UIEvent?) {
            guard let touch=held,touches.contains(touch) else {return}
            let p=touch.location(in:self)
            if hypot(p.x-origin.x,p.y-origin.y)>8 {isTap=false}
            owner?.moved(p,bounds.size,CGPoint(x:p.x-last.x,y:p.y-last.y))
            last=p
        }
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
            guard let touch=held,touches.contains(touch) else {return}
            finish(at:touch.location(in:self),tapped:isTap && touch.timestamp-began<0.28)
        }
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) {
            cancelActiveTouch()
        }
        override func willMove(toWindow newWindow:UIWindow?) {
            if newWindow == nil {cancelActiveTouch()}
            super.willMove(toWindow:newWindow)
        }
        func cancelActiveTouch() {finish(at:last,tapped:false)}
        private func finish(at point:CGPoint,tapped:Bool) {
            guard held != nil else {return}
            let original=owner
            held=nil
            owner=nil
            original?.end(point,tapped)
        }
    }
}

struct PedalStrip: View {
    @EnvironmentObject var driver: Driver
    let gas: Bool
    var level: Double {gas ? driver.state.gas : driver.state.brake}
    var accent: Color {gas ? .sea : .coral}
    var body: some View {
        GeometryReader { geo in
            let radius = min(26,geo.size.width * 0.32)
            let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
            ZStack {
                shape.fill(.white.opacity(0.055))
                VStack(spacing:0) {
                    Spacer(minLength:0)
                    LinearGradient(colors:[accent.opacity(0.86),accent.opacity(0.35)],startPoint:.top,endPoint:.bottom)
                        .frame(height:geo.size.height*CGFloat(level))
                }.clipShape(shape)
                HStack {
                    VStack(spacing:0) {
                        ForEach(0..<11,id:\.self) { i in
                            Rectangle().fill(.white.opacity(i%5==0 ? 0.56:0.2)).frame(width:i%5==0 ? 10:5,height:1)
                            if i<10 { Spacer(minLength:0) }
                        }
                    }.padding(.vertical,16)
                    Spacer()
                }.padding(.leading,6)
                VStack(spacing:4) {
                    VStack(spacing:-4) {
                        ForEach(0..<2,id:\.self) { _ in
                            Image(systemName:gas ? "chevron.up":"chevron.down")
                                .font(.system(size:14,weight:.bold))
                        }
                    }.foregroundStyle(level>0.7 ? .white : accent).accessibilityHidden(true)
                    Text(gas ? "油门" : "刹车").font(.system(size:14,weight:.semibold))
                    Text("\(Int((level*100).rounded()))%").font(.system(size:15,weight:.bold,design:.rounded)).monospacedDigit()
                }
                shape.stroke(accent.opacity(level>0 ? 0.8:0.3),lineWidth:1)
                FingerSurface(label:gas ? "油门":"刹车",start:{p,s in
                    driver.pedal(gas:gas,at:Double(p.y/max(s.height,1)),pressed:true)
                },moved:{p,s,_ in
                    driver.pedal(gas:gas,at:Double(p.y/max(s.height,1)),pressed:true)
                },end:{_,_ in driver.pedal(gas:gas,at:0,pressed:false)})
            }
            .accessibilityIdentifier(gas ? "gas-pedal":"brake-pedal")
        }
    }
}
