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
    var centerHeight: Double { max(1,height-top-bottom) }
    var centerY: Double { top+centerHeight/2 }

    init(width:Double, height:Double, slots:[Slot], rows:ShortcutRows) {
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
        self.gap=gap
        self.keyWidth=min(94,max(38,(w-60)/7)); self.keyHeight=bh
        self.pedalWidth=(w*0.13).clamped(64,108)
        self.top=inset(true); self.bottom=inset(false)
    }
    func position(_ slot:Slot)->(x:Double,y:Double) {
        let ww=keyWidth*slot.size, hh=keyHeight*slot.size
        let y=slot.y==0.5 && (slot.key == .cabPad || slot.key == .enter)
            ? centerY : hh/2+slot.y*(height-hh)
        return (ww/2+slot.x*(width-ww),y)
    }
}
