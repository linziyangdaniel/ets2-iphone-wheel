import SwiftUI

struct EditorBar: View {
    @EnvironmentObject var driver: Driver
    var body: some View {
        HStack(spacing:10) {
            Label("编辑布局",systemImage:"hand.draw").font(.subheadline.weight(.semibold))
            Spacer()
            Button { driver.panel = .library } label:{
                Label("按键库",systemImage:"square.grid.2x2.fill")
            }.glassButton().accessibilityIdentifier("edit-slots")
            Button("完成") {driver.editing = false}.glassButton().tint(.sea).accessibilityIdentifier("finish-layout")
        }.frame(height:40)
    }
}

private struct RowSwitch: View {
    @EnvironmentObject var driver: Driver
    var body: some View {
        Picker("快捷键行",selection:$driver.settings.rows) {
            ForEach(ShortcutRows.allCases,id:\.self) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }.pickerStyle(.segmented).accessibilityIdentifier("visible-rows")
    }
}

private struct VisibilityButton:View {
    let title:String
    let id:String
    @Binding var visible:Bool
    var body:some View {
        Button {visible.toggle()} label:{
            HStack(spacing:6) {
                Image(systemName:visible ? "eye":"eye.slash")
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth:.infinity,minHeight:38)
            .foregroundStyle(visible ? Color.sea : Color.white.opacity(0.65))
            .background(visible ? Color.sea.opacity(0.13):Color.white.opacity(0.06),in:Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(visible ? "已显示":"已隐藏")
        .accessibilityIdentifier("toggle-\(id)")
    }
}

struct SlotPanel:View {
    @EnvironmentObject var driver:Driver
    @Environment(\.dismiss) private var dismiss
    @State private var detail:Bool
    @State private var reset=false
    init(detail:Bool) { _detail=State(initialValue:detail) }

    var body:some View {
        NavigationStack {
            Group {
                if detail { SlotEditor(index:driver.selected,reset:$reset) }
                else {
                    KeyLibrary { index in
                        driver.selected=index
                        detail=true
                    }
                }
            }
            .navigationTitle(detail ? "编辑按键" : "按键库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    if detail {
                        Button { detail=false } label:{ Label("按键库",systemImage:"chevron.left") }
                            .accessibilityIdentifier("back-to-keys")
                    } else {
                        Button {reset=true} label:{Label("重置布局",systemImage:"arrow.counterclockwise")}
                            .accessibilityIdentifier("reset-layout")
                    }
                }
                ToolbarItem(placement:.confirmationAction) { Button("完成"){dismiss()} }
            }
        }.tint(.sea).presentationDetents([.large])
        .confirmationDialog("恢复全部按键的位置、大小、名称、显示状态和映射？",isPresented:$reset,titleVisibility:.visible) {
            Button("恢复默认值",role:.destructive){driver.settings.resetLayout()}
            Button("取消",role:.cancel){}
        }
    }
}

private struct KeyLibrary:View {
    @EnvironmentObject var driver:Driver
    let select:(Int)->Void
    private var order:[Int] {
        let slots=driver.settings.slots
        let side=[ActionKey.sideShortcut,.enter].compactMap { key in slots.firstIndex{$0.key == key} }
        return side + slots.indices.filter{slots[$0].key.isVJoy} + slots.indices.filter{slots[$0].key.preset != nil}
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                RowSwitch()
                HStack(spacing:10) {
                    VisibilityButton(title:"舱内视角栏",id:"views",visible:$driver.settings.viewStripVisible)
                    VisibilityButton(title:"左侧快捷键",id:"left",visible:$driver.settings.shortcutVisible)
                    VisibilityButton(title:"Enter",id:"enter",visible:$driver.settings.enterVisible)
                }
                Text("轻点眼睛显示或隐藏，轻点下方图标编辑按键。")
                    .font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:105),spacing:10)],spacing:10) {
                    ForEach(order,id:\.self) { index in
                        let slot=driver.settings.slots[index]
                        let shown=driver.settings.rows.shows(slot)
                        let title=slot.key == .sideShortcut ? "左侧快捷键" : slot.title
                        let mapping=slot.mapping(in:driver.settings.slots)
                        let detail=slot.key == .sideShortcut ? slot.label(in:driver.settings.slots) + " · " + mapping : mapping
                        Button {select(index)} label:{
                            VStack(spacing:5) {
                                ControlGlyph(key:slot.action,size:24).foregroundStyle(shown ? Color.sea:Color.white.opacity(0.55))
                                Text(title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth:.infinity,minHeight:90)
                            .background(.thinMaterial,in:RoundedRectangle(cornerRadius:17))
                            .overlay(alignment:.topTrailing) {
                                if !shown {
                                    Image(systemName:"eye.slash").font(.caption2).foregroundStyle(.secondary).padding(8)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius:17).stroke(
                                index==driver.selected ? Color.sea : .white.opacity(0.08),lineWidth:1.2))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(title + "，" + detail + (shown ? "" : "，已隐藏"))
                        .accessibilityIdentifier("slot-\(slot.key.rawValue)")
                    }
                }
            }.padding(.horizontal,18).padding(.vertical,12)
        }
    }
}

private struct SlotEditor:View {
    @EnvironmentObject var driver:Driver
    let index:Int
    @Binding var reset:Bool
    @State private var mapping=false
    private var item:Slot {driver.settings.slots[index]}

    var body:some View {
        Form {
            Section {
                HStack(spacing:14) {
                    ControlGlyph(key:item.action,size:28).foregroundStyle(Color.sea)
                    Text(item.key.rawValue).font(.headline)
                    Spacer()
                    if item.key.isVJoy {
                        Button {mapping=true} label:{
                            Label(item.mapping(in:driver.settings.slots),systemImage:"square.grid.3x3.fill")
                        }.buttonStyle(.bordered).accessibilityIdentifier("choose-vjoy")
                    } else if item.key == .sideShortcut {
                        ShortcutChoice()
                    } else { Text(item.mapping(in:driver.settings.slots)).monospacedDigit().foregroundStyle(.secondary) }
                }
                let name=Binding<String>(get:{item.customName ?? ""},set:{
                    driver.settings.slots[index].customName=$0.isEmpty ? nil : String($0.prefix(6))
                })
                LabeledContent("自定义名称") {
                    TextField(item.key == .enter ? "Enter" : item.action.rawValue,text:name)
                        .multilineTextAlignment(.trailing).autocorrectionDisabled()
                }
                Toggle("显示在驾驶页",isOn:$driver.settings.slots[index].visible)
                    .accessibilityIdentifier("show-slot")
                if item.visible && !driver.settings.rows.shows(item) {
                    Text("该键所在的一排已收起。可在按键库顶部切换显示方式。").foregroundStyle(Color.amber)
                }
                Adjust(label:"按键大小",value:$driver.settings.slots[index].size,
                       range:0.75...1.65,step:0.05,unit:"%",multiplier:100)
                if item.key.isVJoy,let other=driver.settings.slots.first(where:{
                    $0.key != item.key && $0.number == item.number && driver.settings.rows.shows($0)
                }) {
                    Text("与「\(other.title)」共用按钮 \(item.number)").foregroundStyle(Color.amber)
                }
            } footer:{
                if item.key.isVJoy { Text("轻点按钮编号更换映射。请在欧卡中绑定相同编号。32 号专用于回正。") }
                else if item.key == .sideShortcut { Text("轻点右侧功能更换快捷键。它沿用所选功能的 vJoy 编号，原按键隐藏时也能用。") }
                else { Text("电脑仅在欧卡处于前台时发送此键。无需占用 vJoy 按钮。") }
            }
            Section {
                Button("恢复此键的默认位置和大小") {
                    let slot=Slot.originals[index]
                    driver.settings.slots[index].x=slot.x
                    driver.settings.slots[index].y=slot.y
                    driver.settings.slots[index].size=slot.size
                    driver.settings.slots[index].visible=true
                }
                Button("恢复全部布局和映射",role:.destructive){reset=true}
            }
        }
        .sheet(isPresented:$mapping) { MappingPicker(index:index).environmentObject(driver) }
    }
}

private struct ShortcutChoice:View {
    @EnvironmentObject var driver:Driver
    @State private var choosing=false
    var body:some View {
        let action=driver.settings.shortcutAction
        let slot=driver.settings.slots.first{$0.key==action}
        Button {choosing=true} label:{
            HStack(spacing:8) {
                Text(slot?.title ?? action.rawValue)
                if let slot {Text("按钮 \(slot.number)").font(.caption.monospacedDigit())}
                Image(systemName:"chevron.right").font(.caption)
            }.lineLimit(1).minimumScaleFactor(0.75)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("choose-action")
        .sheet(isPresented:$choosing) { ShortcutPicker().environmentObject(driver) }
    }
}

private struct ShortcutPicker:View {
    @EnvironmentObject var driver:Driver
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:105),spacing:10)],spacing:10) {
                    ForEach(driver.settings.slots.filter{$0.key.isVJoy}) { slot in
                        let current=slot.key==driver.settings.shortcutAction
                        Button {
                            driver.settings.shortcutAction=slot.key
                            dismiss()
                        } label:{
                            VStack(spacing:5) {
                                ControlGlyph(key:slot.key,size:24)
                                Text(slot.title).font(.subheadline.bold()).lineLimit(1)
                                Text("按钮 \(slot.number)").font(.caption).foregroundStyle(.secondary)
                            }
                            .foregroundStyle(current ? Color.sea : .white)
                            .frame(maxWidth:.infinity,minHeight:90)
                            .background(.thinMaterial,in:RoundedRectangle(cornerRadius:17))
                            .overlay(RoundedRectangle(cornerRadius:17).stroke(current ? Color.sea:.clear,lineWidth:1.5))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("action-\(slot.key.rawValue)")
                        .accessibilityAddTraits(current ? .isSelected : [])
                    }
                }.padding(16)
            }
            .navigationTitle("选择左侧快捷键").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.cancellationAction) { Button("取消"){dismiss()} }}
        }.tint(.sea)
    }
}

private struct MappingPicker:View {
    @EnvironmentObject var driver:Driver
    @Environment(\.dismiss) private var dismiss
    let index:Int
    var body:some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:93),spacing:10)],spacing:10) {
                    ForEach(1...31,id:\.self) { number in
                        let current=driver.settings.slots[index].number == number
                        let slot=driver.settings.slots.first{$0.number==number}
                        Button {
                            driver.settings.slots[index].number=number
                            dismiss()
                        } label:{
                            VStack(spacing:6) {
                                if let slot {ControlGlyph(key:slot.key)}
                                else {Image(systemName:"circle.dashed").font(.title3)}
                                Text("按钮 \(number)").font(.subheadline.bold())
                                Text(slot?.title ?? "空闲").font(.caption2).foregroundStyle(.secondary)
                            }
                            .foregroundStyle(current ? Color.sea : .white)
                            .frame(maxWidth:.infinity,minHeight:85)
                            .background(.thinMaterial,in:RoundedRectangle(cornerRadius:15))
                            .overlay(RoundedRectangle(cornerRadius:15).stroke(current ? Color.sea:.clear,lineWidth:1.5))
                        }.buttonStyle(.plain).accessibilityIdentifier("vjoy-\(number)")
                    }
                }.padding(16)
            }
            .navigationTitle("选择 vJoy 按钮").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.cancellationAction) { Button("取消"){dismiss()} }}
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
                // Start each category at the top with its own set of native rows.
                .id(page)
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
        Section {
            Toggle("显示舱内视角栏",isOn:$driver.settings.viewStripVisible)
        } footer:{
            Text("六个预设按方向排在仪表下方。隐藏后可使用更大的滑动区。")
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
            RowSwitch()
        } header:{Text("驾驶页快捷键")} footer:{Text("收起一排会释放空间给踏板和仪表，按键布局会保留。")}
        Section {
            Toggle("显示舱内视角栏",isOn:$driver.settings.viewStripVisible)
                .accessibilityIdentifier("settings-view-strip")
            Toggle("显示左侧快捷键",isOn:$driver.settings.shortcutVisible)
            Toggle("显示 Enter",isOn:$driver.settings.enterVisible)
            LabeledContent {
                ShortcutChoice()
            } label:{
                HStack {
                    ControlGlyph(key:driver.settings.shortcutAction).foregroundStyle(Color.sea)
                    Text("左侧功能")
                }
            }
        } header:{Text("仪表周围")} footer:{
            Text("这三项可单独开关，不受上下排影响。左侧快捷键沿用所选功能的 vJoy 按钮编号。")
        }
        Section {
            Button {
                driver.editing=true
                driver.panel = .library
            } label:{Label("打开图标按键库",systemImage:"square.grid.2x2.fill")}
            Button("进入布局编辑") {driver.editing=true;dismiss()}
        } footer: {
            Text("驾驶页上轻点按键可编辑，长按并拖动可移位。按键库中也能恢复已隐藏的按键。")
        }
    }
}
