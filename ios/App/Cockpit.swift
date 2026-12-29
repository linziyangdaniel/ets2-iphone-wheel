import SwiftUI

struct Cockpit: View {
    @EnvironmentObject var driver: Driver

    var body: some View {
        ZStack {
            LinearGradient(colors:[.oceanLight,.ocean,Color(red:0.035,green:0.11,blue:0.17)],
                           startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            RadialGradient(colors:[Color.sea.opacity(0.08),.clear],center:.center,startRadius:5,endRadius:360)
                .ignoresSafeArea()
            VStack(spacing:7) {
                if driver.editing { EditorBar() } else { TopRail() }
                DrivingArea()
            }.padding(.horizontal,12).padding(.vertical,6)
        }
        .foregroundStyle(.white)
        .sheet(item:$driver.panel) { panel in
            Group {
                switch panel {
                case .settings: SettingsPanel()
                case .layout: SlotPanel(detail:true)
                case .library: SlotPanel(detail:false)
                case .pairing: PairPanel()
                }
            }.environmentObject(driver).preferredColorScheme(.dark)
        }
    }
}

private struct TopRail: View {
    @EnvironmentObject var driver: Driver
    var body: some View {
        HStack(spacing:9) {
            Button { driver.open(.pairing) } label: {
                HStack(spacing:7) {
                    Circle().fill(driver.connected ? Color.sea:Color.amber).frame(width:7,height:7)
                    Text(driver.status).font(.system(size:13,weight:.semibold)).lineLimit(1)
                    Image(systemName:"chevron.down").font(.caption2)
                }.padding(.vertical,3)
            }.glassButton().accessibilityLabel("连接方式，"+driver.status)
            Spacer(minLength:0)
            if driver.active || driver.arming {
                Button(role:.destructive) {driver.disarm()} label: {
                    Label("暂停",systemImage:"pause.fill").font(.subheadline.bold()).padding(.horizontal,7)
                }.glassButton().tint(.coral)
            } else {
                Button {
                    if driver.connected { driver.arm() } else {driver.open(.pairing)}
                } label: {
                    Label(driver.connected ? "校准并开始":"连接电脑", systemImage:driver.connected ? "steeringwheel":"link")
                        .lineLimit(1).font(.subheadline.bold()).padding(.horizontal,4)
                }.glassButton().tint(.sea).accessibilityIdentifier("connect-or-start")
            }
            Spacer(minLength:0)
            Button {
                driver.disarm()
                driver.editing=true
            } label: {Image(systemName:"square.grid.2x2").frame(width:22,height:23)}
                .glassButton().accessibilityLabel("编辑按键布局")
            Button {driver.open(.settings)} label: {Image(systemName:"slider.horizontal.3").frame(width:22,height:23)}
                .glassButton().accessibilityLabel("驾驶设置")
        }
        .frame(height:40)
    }
}

private struct DrivingArea: View {
    @EnvironmentObject var driver: Driver
    var body: some View {
        GeometryReader { geo in
            let layout = CockpitLayout(width:Double(geo.size.width),height:Double(geo.size.height),
                                       slots:driver.settings.slots,rows:driver.settings.rows,
                                       viewStripVisible:driver.settings.viewStripVisible)
            let pw = CGFloat(layout.pedalWidth)
            ZStack {
                HStack(spacing:16) {
                    PedalStrip(gas:false).frame(width:pw).allowsHitTesting(driver.canControl)
                    VStack(spacing:CGFloat(layout.stripGap)) {
                        Cluster(dialWidth:CGFloat(layout.dialWidth(driver.settings.slots)))
                            .frame(height:CGFloat(layout.telemetryHeight))
                            .allowsHitTesting(driver.canControl)
                        if layout.viewStripVisible {
                            CabViewStrip(layout:layout)
                                .frame(width:CGFloat(layout.stripWidth),height:CGFloat(layout.stripHeight))
                                .allowsHitTesting(!driver.editing)
                        }
                    }.frame(maxWidth:.infinity)
                    PedalStrip(gas:true).frame(width:pw).allowsHitTesting(driver.canControl)
                }
                .padding(.top,CGFloat(layout.top)).padding(.bottom,CGFloat(layout.bottom))
                if driver.editing {
                    RoundedRectangle(cornerRadius:19)
                        .stroke(.white.opacity(0.26),style:StrokeStyle(lineWidth:1,dash:[4,6]))
                        .padding(.horizontal,pw+12)
                        .padding(.top,CGFloat(layout.top)).padding(.bottom,CGFloat(layout.bottom))
                        .allowsHitTesting(false)
                }
                ForEach(driver.settings.slots.indices,id:\.self) { i in
                    let item = driver.settings.slots[i]
                    if driver.settings.rows.shows(item) {
                        let point=layout.position(item)
                        KeyView(slot:item,index:i,area:geo.size,width:CGFloat(layout.keyWidth*item.size),
                                height:CGFloat(layout.keyHeight*item.size),center:CGPoint(x:point.x,y:point.y))
                            .position(x:CGFloat(point.x),y:CGFloat(point.y))
                            .zIndex(driver.editing && i==driver.selected ? 2 : 1)
                    }
                }
            }.frame(width:geo.size.width,height:geo.size.height)
        }
    }
}

private struct KeyView: View {
    @EnvironmentObject var driver: Driver
    var slot: Slot
    var index: Int
    var area: CGSize
    var width: CGFloat
    var height: CGFloat
    var center: CGPoint
    @State private var origin:CGPoint?
    private var title:String { slot.label(in:driver.settings.slots) }
    private var lit:Bool { driver.liveLamps & slot.action.lamp != 0 }
    // Feedback follows the actual report. A game lamp can remain lit (or
    // blink) after the physical button has returned to its resting size.
    private var pressed:Bool {
        guard driver.canControl else {return false}
        if let number=slot.vJoyNumber(in:driver.settings.slots), (1...31).contains(number) {
            return driver.state.buttons & (UInt32(1) << (number-1)) != 0
        }
        if slot.key == .enter {return driver.state.enter}
        if let view=slot.key.preset {return driver.state.view == view}
        return false
    }
    private var selected:Bool { driver.editing && index==driver.selected }
    private var color:Color {
        switch slot.action {
        case .hazard,.park: return .coral
        case .high: return .cyan
        default: return .sea
        }
    }
    var body: some View {
        ZStack {
            VStack(spacing:1) {
                ControlGlyph(key:slot.action,size:min(22,height*0.39))
                Text(title).font(.system(size:min(13,height*0.24),weight:.medium)).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth:max(1,width*0.83))
                    .accessibilityIdentifier("drive-\(slot.key.rawValue)")
            }
            .foregroundStyle(lit || pressed ? color:Color.white)
            .frame(width:width,height:height)
            .controlGlass(tint:pressed || lit ? color : nil)
            .overlay {
                if selected { Capsule().stroke(Color.amber,lineWidth:2.2) }
            }
            .scaleEffect(pressed ? 0.95 : 1)
            .allowsHitTesting(false)

            // Keep UIKit's touch owner at a stable position and size. Glass
            // tint, telemetry and press animation only change its sibling.
            if driver.editing {
                Capsule().fill(Color.white.opacity(0.002)).contentShape(Capsule())
                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.global)
                        .onChanged { value in
                            if origin == nil {
                                origin = CGPoint(x:(center.x-width/2)/max(1,area.width-width),
                                                 y:(center.y-height/2)/max(1,area.height-height))
                                driver.selected=index
                            }
                            guard let origin else { return }
                            guard hypot(value.translation.width,value.translation.height)>4 else {return}
                            let x=origin.x+value.translation.width/max(1,area.width-width)
                            let y=origin.y+value.translation.height/max(1,area.height-height)
                            driver.settings.slots[index].x = Double(x).clamped(0,1)
                            driver.settings.slots[index].y = Double(y).clamped(0,1)
                        }
                        .onEnded { value in
                            origin=nil
                            if hypot(value.translation.width,value.translation.height)<=4 {
                                driver.selected=index
                                driver.panel = .layout
                            }
                        })
            } else if driver.canControl {
                FingerSurface(label:title,identifier:"input-\(slot.key.rawValue)",start:{_,_ in
                    driver.press(slot.key,down:true)
                },end:{_,_ in
                    driver.press(slot.key,down:false)
                })
                .frame(width:width,height:height)
            }
        }
        .frame(width:width,height:height)
    }
}

private struct CabViewStrip:View {
    @EnvironmentObject var driver:Driver
    let layout:CockpitLayout
    var body:some View {
        HStack(spacing:6) {
            ForEach(CabView.leftToRight) { view in
                let small=layout.viewWidth<59
                Button {driver.choose(view)} label:{
                    HStack(spacing:small ? 2:5) {
                        ControlGlyph(key:view.key,size:small ? 13:16)
                            .foregroundStyle(view == .ahead ? Color.sea:Color.white.opacity(0.88))
                        Text(view.shortTitle)
                            .font(.system(size:small ? 11:12,weight:.semibold))
                            .lineLimit(1).minimumScaleFactor(0.72)
                    }
                    .frame(width:CGFloat(layout.viewWidth),height:CGFloat(layout.stripHeight))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .controlGlass(tint:view == .ahead ? .sea:nil)
                .accessibilityLabel("\(view.key.rawValue)，小键盘 \(view.number)")
                .accessibilityIdentifier("view-\(view.number)")
            }
        }
    }
}

private struct Cluster: View {
    @EnvironmentObject var driver: Driver
    let dialWidth:CGFloat
    var gear:String {
        guard let d=driver.dash,driver.live else {return "—"}
        if d.gear == 0 {return "N"}
        return d.gear<0 ? "R\(-d.gear)" : "D\(d.gear)"
    }
    var speed:String {
        guard let d=driver.dash,driver.live else {return "—"}
        return String(Int(d.speed.rounded()))
    }
    var hint:String {
        if driver.editing {return "拖动移位 · 轻点编辑"}
        if !driver.keyNotice.isEmpty {return driver.keyNotice}
        if !driver.connected {return driver.searching ? driver.message:"选择 Wi-Fi 或蓝牙连接电脑"}
        if !driver.active {return driver.detail.isEmpty ? "横握手机，轻点校准并开始":driver.detail}
        return driver.settings.autoCenter ? "滑动环视  ·  松手回正":"滑动环视  ·  双击回正"
    }
    private func lamp(_ key:ActionKey,_ color:Color,_ size:CGFloat) -> some View {
        ControlGlyph(key:key,size:size)
            .foregroundStyle(driver.liveLamps & key.lamp != 0 ? color:Color.white.opacity(0.28))
    }
    private func instruments(_ h:CGFloat) -> some View {
        let tiny=h<94
        let compact=h<148
        return VStack(spacing:0) {
            if !tiny {
                HStack(spacing:18) {
                    lamp(.left,.sea,compact ? 13:17)
                    lamp(.high,.cyan,compact ? 16:21)
                    lamp(.park,.coral,compact ? 13:17)
                    lamp(.right,.sea,compact ? 13:17)
                }
                Spacer(minLength:1)
            }
            HStack(spacing:tiny ? 6:14) {
                if tiny {
                    VStack(spacing:3) {lamp(.left,.sea,11);lamp(.high,.cyan,12)}
                }
                Text(speed).font(.system(size:min(82,max(23,h*0.38)),weight:.semibold,design:.rounded))
                    .monospacedDigit().minimumScaleFactor(0.62).lineLimit(1)
                VStack(alignment:.leading,spacing:0) {
                    Text(gear).font(.system(size:tiny ? 12:compact ? 15:20,weight:.semibold,design:.rounded))
                        .foregroundStyle(Color.amber).lineLimit(1)
                    Text("km/h").font(.system(size:tiny ? 9:compact ? 11:13,weight:.medium)).foregroundStyle(.secondary)
                }
                if tiny {
                    VStack(spacing:3) {lamp(.right,.sea,11);lamp(.park,.coral,12)}
                }
            }
            Spacer(minLength:1)
            SteeringGauge(value:driver.state.steering)
                .frame(maxWidth:263).frame(height:tiny ? 10:compact ? 12:19)
            Spacer(minLength:1)
            Text(hint).font(.system(size:compact ? 11:13))
                .foregroundStyle(.white.opacity(0.68)).lineLimit(1).minimumScaleFactor(0.72)
                .accessibilityIdentifier("driving-hint")
        }
        .padding(.vertical,tiny ? 1:compact ? 2:9)
        .frame(width:dialWidth)
        .allowsHitTesting(false)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                instruments(geo.size.height)
                FingerSurface(label:"视角触控板",start:{_,_ in driver.lookStart()},
                    moved:{_,_,d in driver.glance(Double(d.x),Double(d.y))}, end:{p,tapped in driver.lookEnd(p,tapped:tapped)})
            }
        }
    }
}

private struct SteeringGauge: View {
    let value:Double
    var body: some View {
        Canvas { context, size in
            let mid=size.width/2
            for n in -15...15 {
                let x=mid+CGFloat(n)*((mid-6)/15)
                let h:CGFloat=n.isMultiple(of:5) ? 10:5
                context.fill(Path(CGRect(x:x-0.65,y:(size.height-h)*0.5,width:1.3,height:h)),with:.color(.white.opacity(n==0 ? 0.86:0.35)))
            }
            let x=mid+CGFloat(value)*(mid-6)
            context.fill(Path(roundedRect:CGRect(x:x-2,y:0,width:4,height:size.height),cornerRadius:2),with:.color(.sea))
        }
    }
}
