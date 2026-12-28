import SwiftUI

struct EditorBar: View {
    @EnvironmentObject var driver: Driver
    var body: some View {
        HStack(spacing:10) {
            Label("编辑布局",systemImage:"hand.draw").font(.subheadline.weight(.semibold))
            Spacer()
            Button("按键列表 · \(driver.settings.slots[driver.selected].title)") {
                driver.panel = .layout
            }.glassButton().accessibilityIdentifier("edit-slots")
            Button("完成") {driver.editing = false}.glassButton().tint(.sea).accessibilityIdentifier("finish-layout")
        }.frame(height:40)
    }
}

struct SlotPanel: View {
    @EnvironmentObject var driver: Driver
    @State private var reset = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("选择快捷键") {
                    Picker("目标按键",selection:$driver.selected) {
                        ForEach(driver.settings.slots.indices,id:\.self) { i in
                            let item=driver.settings.slots[i]
                            Text(item.title + (item.visible ? "" : " · 已隐藏")).tag(i)
                        }
                    }
                    let name=Binding<String>(get:{driver.settings.slots[driver.selected].customName ?? ""},set:{
                        driver.settings.slots[driver.selected].customName=$0.isEmpty ? nil : String($0.prefix(6))
                    })
                    LabeledContent("自定义名称") {
                        TextField(driver.settings.slots[driver.selected].key.rawValue,text:name)
                            .multilineTextAlignment(.trailing).autocorrectionDisabled()
                    }
                    Toggle("显示在驾驶页",isOn:$driver.settings.slots[driver.selected].visible)
                    Adjust(label:"按键大小",value:$driver.settings.slots[driver.selected].size,
                           range:0.75...1.65,step:0.05,unit:"%",multiplier:100)
                }
                Section {
                    Picker("vJoy 按钮",selection:$driver.settings.slots[driver.selected].number) {
                        ForEach(1...31,id:\.self) { n in
                            Text("按钮 \(n)").tag(n)
                        }
                    }
                    let selected=driver.settings.slots[driver.selected]
                    if let other=driver.settings.slots.first(where:{$0.key != selected.key && $0.number == selected.number && $0.visible}) {
                        Text("与「\(other.title)」共用按钮 \(selected.number)").foregroundStyle(Color.amber)
                    }
                } header: { Text("游戏映射") } footer: {
                    Text("在欧卡按键设置中绑定同一个按钮编号。32 号专用于视角朝前。关闭本页可继续拖动按键。")
                }
                Section {
                    Button("重新排布此按键") {
                        let i = driver.selected
                        let slot=Slot.originals[i]
                        driver.settings.slots[i].x=slot.x
                        driver.settings.slots[i].y=slot.y
                        driver.settings.slots[i].size=slot.size
                        driver.settings.slots[i].visible=true
                    }
                    Button("恢复全部布局和映射",role:.destructive){reset=true}
                }
            }
            .navigationTitle("布局与按键")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成"){dismiss()} } }
            .confirmationDialog("恢复所有按钮的位置、大小和映射？",isPresented:$reset,titleVisibility:.visible) {
                Button("恢复默认值",role:.destructive){driver.settings.slots=Slot.originals}
                Button("取消",role:.cancel){}
            }
        }.tint(.sea)
    }
}

struct Adjust: View {
    let label:String
    @Binding var value:Double
    let range:ClosedRange<Double>
    let step:Double
    let unit:String
    var multiplier:Double = 1
    var body: some View {
        HStack(spacing:14) {
            Text(label).fixedSize()
            Slider(value:$value,in:range,step:step).accessibilityLabel(label)
            Text((value*multiplier).formatted(.number.precision(.fractionLength(0...1))) + unit)
                .monospacedDigit().foregroundStyle(.secondary).frame(minWidth:61,alignment:.trailing)
        }
    }
}

struct SettingsPanel: View {
    @EnvironmentObject var driver: Driver
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    private let labels = ["操控","视角","触感","按键"]
    var body: some View {
        NavigationStack {
            VStack(spacing:0) {
                Picker("设置类别",selection:$page) {
                    ForEach(labels.indices,id:\.self){i in Text(labels[i]).tag(i)}
                }.pickerStyle(.segmented).padding(.horizontal).padding(.bottom,5)
                Form {
                    switch page {
                    case 0: motion
                    case 1: camera
                    case 2: feedback
                    default: bindings
                    }
                }
            }.navigationTitle("驾驶设置").navigationBarTitleDisplayMode(.inline)
                .toolbar {ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}}
        }.tint(.sea)
    }
    @ViewBuilder var motion: some View {
        Section("体感方向盘") {
            Adjust(label:"单侧打满",value:$driver.settings.lock,range:35...360,step:5,unit:"°")
            Adjust(label:"中心死区",value:$driver.settings.deadZone,range:0...8,step:0.1,unit:"°")
            Adjust(label:"转向平滑",value:$driver.settings.smoothing,range:0...0.16,step:0.005,unit:" ms",multiplier:1000)
            Toggle("反向转向",isOn:$driver.settings.invertWheel)
        }
        Section {
            Picker("踏板类型",selection:$driver.settings.digital) {
                Text("线性滑动").tag(false)
                Text("按住全踩").tag(true)
            }.pickerStyle(.segmented)
        } header:{ Text("油门与刹车") } footer: {
            Text(driver.settings.digital ? "按住时输出 100%，松手回零。":"触摸位置越靠上，踏板力度越大。松手回零。")
        }
    }
    @ViewBuilder var camera:some View {
        Section {
            Picker("松手后",selection:$driver.settings.autoCenter) {
                Text("保持视角").tag(false)
                Text("平滑回正").tag(true)
            }.pickerStyle(.segmented)
            Adjust(label:"滑动灵敏度",value:$driver.settings.sensitivity,range:0.3...2.5,step:0.05,unit:"%",multiplier:100)
            Toggle("反转左右",isOn:$driver.settings.invertX)
            Toggle("反转上下",isOn:$driver.settings.invertY)
        } header: {Text("中央滑动区")} footer:{
            Text("两种模式都支持双击回正。把 vJoy 的 Rx、Ry 分别绑定为水平和垂直视角，将 32 号按钮绑定为驾驶室向前看。")
        }
    }
    @ViewBuilder var feedback:some View {
        if !Feedback.supported {
            Text("当前设备不支持自定义触感。").foregroundStyle(Color.amber)
        }
        ForEach(Feeling.allCases) { item in
            let key=item.rawValue
            let enabled=Binding<Bool>(get:{!driver.settings.disabled.contains(key)},set:{ on in
                if on {driver.settings.disabled.remove(key)} else {driver.settings.disabled.insert(key)}
            })
            let intensity=Binding<Double>(get:{driver.settings.levels[key] ?? item.level},set:{driver.settings.levels[key]=$0})
            Section {
                Toggle(key,isOn:enabled)
                if enabled.wrappedValue {
                    HStack {
                        Adjust(label:"强度",value:intensity,range:0...1,step:0.05,unit:"%",multiplier:100)
                        Button("试振"){driver.buzz(item)}.buttonStyle(.bordered).disabled(!Feedback.supported)
                    }
                }
            }
        }
    }
    @ViewBuilder var bindings:some View {
        Section {
            Button("进入布局编辑") {driver.editing=true;dismiss()}
            ForEach(driver.settings.slots.indices,id:\.self) { i in
                let slot=driver.settings.slots[i]
                Button {
                    driver.selected=i
                    driver.editing=true
                    dismiss()
                } label:{
                    HStack {
                        Label(slot.title,systemImage:slot.key.symbol)
                        Spacer()
                        Text((slot.visible ? "" : "已隐藏 · ")+"按钮 \(slot.number)").foregroundStyle(.secondary)
                    }
                }
            }
        } header: { Text("选择按键并进入编辑，再点按键列表调整大小和映射") }
    }
}
