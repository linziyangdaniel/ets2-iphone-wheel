import Foundation

/// Landscape geometry in points, shared with the small-screen layout tests.
struct CockpitLayout {
    let width: Double
    let height: Double
    let keyWidth: Double
    let keyHeight: Double
    let pedalWidth: Double
    let top: Double
    let bottom: Double
    let gap: Double
    let viewStripVisible: Bool
    var centerHeight: Double { max(1,height-top-bottom) }
    var centerY: Double { top+centerHeight/2 }
    var stripGap: Double { viewStripVisible ? (centerHeight*0.045).clamped(6,10) : 0 }
    var stripHeight: Double { viewStripVisible ? (centerHeight-94).clamped(38,44) : 0 }
    var stripWidth: Double { min(562,max(1,width-2*pedalWidth-32)) }
    var stripTop: Double { height-bottom-stripHeight }
    var telemetryHeight: Double { max(1,centerHeight-stripHeight-stripGap) }
    var telemetryY: Double { top+telemetryHeight/2 }
    var viewWidth: Double { (stripWidth-5*6)/6 }

    init(width:Double, height:Double, slots:[Slot], rows:ShortcutRows, viewStripVisible:Bool = true) {
        let w=max(1,width), h=max(1,height)
        let bh=min(55,max(44,h*0.165))
        let gap=(h*0.055).clamped(14,22)
        let shown=slots.filter { rows.shows($0) }
        func inset(_ upper:Bool)->Double {
            let edge=shown.filter { upper ? $0.y<=0.1 : $0.y>=0.9 }
            let extent=edge.map { item -> Double in
                let hh=bh*item.size
                let offset=upper ? item.y : 1-item.y
                return hh+(h-hh)*offset
            }.max()
            return extent.map { min($0+gap,max(50,(h-106)/2)) } ?? 6
        }
        self.width=w; self.height=h
        self.viewStripVisible=viewStripVisible
        self.gap=gap
        self.keyWidth=min(94,max(38,(w-60)/7)); self.keyHeight=bh
        self.pedalWidth=(w*0.13).clamped(64,108)
        self.top=inset(true); self.bottom=inset(false)
    }
    func position(_ slot:Slot)->(x:Double,y:Double) {
        let ww=keyWidth*slot.size, hh=keyHeight*slot.size
        let x=ww/2+slot.x*(width-ww)
        var y=slot.y==0.5 && slot.isSideControl ? telemetryY : hh/2+slot.y*(height-hh)
        // Keep manually enabled central controls clear of the permanent view
        // strip. Retain their stored coordinates when the strip is hidden.
        if viewStripVisible,slot.y>0.1,slot.y<0.9,abs(x-width/2)<(stripWidth+ww)/2 {
            y=min(y,stripTop-hh/2-5)
        }
        return (x,y)
    }
    func dialWidth(_ slots:[Slot])->Double {
        let full=max(1,width-2*pedalWidth-32)
        let clear=slots.filter{$0.isSideControl && $0.visible && $0.y==0.5}.map{
            2*abs(position($0).x-width/2)-$0.size*keyWidth-16
        }.min() ?? full
        return min(full,max(160,clear))
    }
}
