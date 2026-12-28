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
                                       slots:driver.settings.slots,rows:driver.settings.rows)
            let pw = CGFloat(layout.pedalWidth)
            ZStack {
                HStack(spacing:16) {
                    PedalStrip(gas:false).frame(width:pw)
                    Cluster()
                    PedalStrip(gas:true).frame(width:pw)
                }
                .padding(.top,CGFloat(layout.top)).padding(.bottom,CGFloat(layout.bottom))
                .allowsHitTesting(driver.canControl)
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
                if driver.showingViews {
                    CabViewPad()
                        .frame(width:max(1,geo.size.width-2*pw-28),height:CGFloat(layout.centerHeight))
                        .position(x:geo.size.width/2,y:CGFloat(layout.centerY))
                        .zIndex(3)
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
    @State private var pressed=false
    @State private var origin:CGPoint?
    private var lit:Bool { driver.liveLamps & slot.key.lamp != 0 }
    private var selected:Bool { driver.editing && index==driver.selected }
    private var color:Color {
        switch slot.key {
        case .hazard,.park: return .coral
        case .high: return .cyan
        default: return .sea
        }
    }
    var body: some View {
        ZStack {
            VStack(spacing:1) {
                ControlGlyph(key:slot.key,size:min(22,height*0.39))
                Text(slot.title).font(.system(size:min(13,height*0.24),weight:.medium)).lineLimit(1).minimumScaleFactor(0.65)
                    .frame(maxWidth:max(1,width*0.83))
            }.foregroundStyle(lit || pressed ? color:Color.white)
        }
        .frame(width:width,height:height)
        .controlGlass(tint:pressed || lit ? color : nil)
        .overlay {
            if selected { Capsule().stroke(Color.amber,lineWidth:2.2) }
        }
        .overlay {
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
            } else if slot.key == .cabPad {
                Button { driver.toggleViews() } label: {
                    Capsule().fill(.clear).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityLabel("驾驶舱预设视角").accessibilityIdentifier("cab-presets")
            } else if driver.canControl {
                FingerSurface(label:slot.title,start:{_,_ in
                    pressed=true
                    driver.press(slot.key,down:true)
                },end:{_,_ in
                    pressed=false
                    driver.press(slot.key,down:false)
                })
            }
        }
        .scaleEffect(pressed ? 0.95 : 1)
        .onChange(of:driver.canControl) { _,can in if !can {pressed=false} }
    }
}

private struct CabViewPad: View {
    @EnvironmentObject var driver:Driver
    var body:some View {
        GeometryReader { geo in
            let compact=geo.size.height<154
            VStack(spacing:compact ? 4:7) {
                HStack {
                    Label("驾驶舱视角",systemImage:"steeringwheel").font(.footnote.bold())
                    Spacer()
                    Button {driver.toggleViews()} label:{Image(systemName:"xmark.circle.fill").font(.title3)}
                        .accessibilityLabel("收起视角").buttonStyle(.plain)
                }
                ForEach(CabView.keypad.indices,id:\.self) { row in
                    HStack(spacing:8) {
                        ForEach(CabView.keypad[row]) { view in
                            Button {driver.choose(view)} label:{
                                HStack(spacing:6) {
                                    Text("\(view.number)").font(.system(size:12,weight:.bold,design:.rounded))
                                        .foregroundStyle(Color.sea)
                                    ControlGlyph(key:view.key,size:compact ? 13:17)
                                    Text(view.key.rawValue).font(.system(size:compact ? 12:14,weight:.semibold))
                                        .lineLimit(1).minimumScaleFactor(0.75)
                                }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).controlGlass(tint:view == .ahead ? .sea : nil)
                            .accessibilityLabel("\(view.key.rawValue)，小键盘 \(view.number)")
                            .accessibilityIdentifier("view-\(view.number)")
                        }
                    }
                }
            }
            .padding(.horizontal,12).padding(.vertical,compact ? 6:10)
            .frame(width:geo.size.width,height:geo.size.height)
            .background(Color.ocean,in:RoundedRectangle(cornerRadius:22))
            .overlay(RoundedRectangle(cornerRadius:22).stroke(.white.opacity(0.16)))
        }
    }
}

private struct Cluster: View {
    @EnvironmentObject var driver: Driver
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
    var body: some View {
        GeometryReader { geo in
            let h=geo.size.height
            let compact=h<148
            ZStack {
                VStack(spacing:0) {
                    HStack(spacing:18) {
                        Image(systemName:"arrow.left").foregroundStyle(driver.liveLamps&1 != 0 ? .sea:Color.white.opacity(0.26))
                        ControlGlyph(key:.high,size:compact ? 17:21).foregroundStyle(driver.liveLamps&8 != 0 ? Color.cyan:Color.white.opacity(0.2))
                        Image(systemName:"parkingsign.circle").foregroundStyle(driver.liveLamps&16 != 0 ? .coral:Color.white.opacity(0.2))
                        Image(systemName:"arrow.right").foregroundStyle(driver.liveLamps&2 != 0 ? .sea:Color.white.opacity(0.26))
                    }.font(.system(size:compact ? 13:17,weight:.semibold))
                    Spacer(minLength:1)
                    HStack(alignment:.center,spacing:16) {
                        Text(speed).font(.system(size:min(82,max(32,h*0.39)),weight:.semibold,design:.rounded))
                            .monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
                        VStack(alignment:.leading,spacing:1) {
                            Text(gear).font(.system(size:compact ? 15:20,weight:.semibold,design:.rounded)).foregroundStyle(Color.amber)
                            Text("km/h").font(.system(size:compact ? 11:13,weight:.medium)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength:1)
                    SteeringGauge(value:driver.state.steering)
                        .frame(maxWidth:263).frame(height:compact ? 12:19)
                    Spacer(minLength:1)
                    Text(hint).font(.system(size:compact ? 11:13))
                        .foregroundStyle(.white.opacity(0.68)).lineLimit(1).minimumScaleFactor(0.75)
                }
                .padding(.vertical,compact ? 2:9)
                .frame(maxWidth:.infinity)
                .allowsHitTesting(false)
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
