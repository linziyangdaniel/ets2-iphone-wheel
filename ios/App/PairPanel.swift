import SwiftUI
import AVFoundation

struct PairPanel: View {
    @EnvironmentObject var driver: Driver
    @Environment(\.dismiss) private var dismiss
    @State private var ble = false
    @State private var showScan = false
    @State private var address = ""
    @State private var key = ""
    @State private var issue = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("连接方式",selection:$ble) {
                        Text("Wi-Fi").tag(false)
                        Text("蓝牙").tag(true)
                    }.pickerStyle(.segmented).onChange(of:ble){_,_ in issue=""}
                    HStack {
                        Circle().fill(driver.connected ? Color.sea:Color.amber).frame(width:8,height:8)
                        Text(driver.message).font(.subheadline).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        if driver.connected || driver.searching {
                            Button("断开",role:.destructive) {driver.disconnect()}.buttonStyle(.borderless)
                        }
                    }
                    if !issue.isEmpty {Text(issue).foregroundStyle(Color.amber)}
                }
                if ble {
                    Section {
                        Button {issue="";driver.bluetooth()} label:{
                            Label(driver.searching ? "重新广播":"开始蓝牙广播",systemImage:"antenna.radiowaves.left.and.right")
                        }
                    } footer: {
                        Text("电脑打开掌舵接收程序并选择蓝牙。保持此页面在前台，在电脑上选择 Wheel，按系统提示完成配对。请只连接自己的电脑。")
                    }
                } else {
                    Section {
                        Button {issue="";showScan=true} label:{Label("扫描电脑配对码",systemImage:"qrcode.viewfinder")}
                    } footer: {
                        Text("在同一局域网下扫码，首次使用请允许本地网络访问。自动优先使用 UDP，收不到回复时尝试 TCP。切换网卡或刷新配对码后请重新扫码。")
                    }
                    Section("手动连接") {
                        TextField("接收程序显示的 IPv4 地址",text:$address).keyboardType(.decimalPad)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("32 位配对码",text:$key).textInputAutocapitalization(.characters)
                            .autocorrectionDisabled().keyboardType(.asciiCapable)
                        Button("连接电脑") {
                            guard let pair=Pairing(address:address,code:key) else {
                                issue="请检查地址和 32 位配对码";return
                            }
                            issue=""; driver.connect(pair)
                        }
                    }
                }
            }
            .navigationTitle("连接电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.confirmationAction){ Button("完成"){dismiss()} }}
            .onAppear {ble=driver.settings.preferredBluetooth}
            .onChange(of:driver.connected) { _,connected in
                if connected && !showScan {dismiss()}
            }
            .fullScreenCover(isPresented:$showScan,onDismiss:{if driver.connected {dismiss()}}) {
                ZStack {
                    Scanner { result in
                        showScan=false
                        switch result {
                        case .success(let pair): driver.connect(pair)
                        case .failure(let error): issue=error.localizedDescription
                        }
                    }.ignoresSafeArea()
                    VStack {
                        HStack {
                            Text("扫描掌舵配对码").padding(10).background(.black.opacity(0.55),in:Capsule())
                            Spacer()
                            Button("取消"){showScan=false}.glassButton()
                        }.padding()
                        Spacer()
                    }
                }
            }
        }.tint(.sea)
    }
}

private enum ScanIssue: LocalizedError {
    case access, invalid, unavailable
    var errorDescription:String? {
        switch self {
        case .access:return "相机未授权。请在设置中允许相机访问，或手动输入配对信息。"
        case .invalid:return "二维码格式不匹配，请扫描 Windows 接收程序的二维码。"
        case .unavailable:return "无法使用相机，请改用手动连接。"
        }
    }
}

private struct Scanner:UIViewControllerRepresentable {
    let complete:(Result<Pairing,ScanIssue>)->Void
    func makeUIViewController(context:Context)->Camera {Camera(complete)}
    func updateUIViewController(_ controller:Camera,context:Context) {}
    static func dismantleUIViewController(_ controller:Camera,coordinator:()) {controller.stop()}
}

private final class Camera:UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let session=AVCaptureSession()
    private let queue=DispatchQueue(label:"wheel.camera")
    private var preview:AVCaptureVideoPreviewLayer?
    private var completed=false
    private let result:(Result<Pairing,ScanIssue>)->Void
    init(_ result:@escaping (Result<Pairing,ScanIssue>)->Void) {
        self.result=result
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder){nil}
    override func viewDidLoad() {
        super.viewDidLoad()
        AVCaptureDevice.requestAccess(for:.video){ [weak self] allowed in
            DispatchQueue.main.async {
                guard let self,!self.completed else {return}
                if !allowed {self.finish(.failure(.access));return}
                self.prepare()
            }
        }
    }
    private func prepare() {
        guard let camera=AVCaptureDevice.default(for:.video),
              let input=try? AVCaptureDeviceInput(device:camera),session.canAddInput(input)
        else {finish(.failure(.unavailable));return}
        session.addInput(input)
        let output=AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {finish(.failure(.unavailable));return}
        session.addOutput(output)
        guard output.availableMetadataObjectTypes.contains(.qr) else {finish(.failure(.unavailable));return}
        output.setMetadataObjectsDelegate(self,queue:.main)
        output.metadataObjectTypes=[.qr]
        let layer=AVCaptureVideoPreviewLayer(session:session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer);preview=layer; view.setNeedsLayout()
        let capture=session
        queue.async {capture.startRunning()}
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame=view.bounds
        let right = view.window?.windowScene?.interfaceOrientation == .landscapeRight
        let angle:CGFloat = right ? 0:180
        if preview?.connection?.isVideoRotationAngleSupported(angle) == true {
            preview?.connection?.videoRotationAngle=angle
        }
    }
    func metadataOutput(_ output:AVCaptureMetadataOutput, didOutput metadataObjects:[AVMetadataObject],
                        from connection:AVCaptureConnection) {
        guard let code=(metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else {return}
        guard let pair=Pairing(qr:code) else {finish(.failure(.invalid));return}
        finish(.success(pair))
    }
    private func finish(_ value:Result<Pairing,ScanIssue>) {
        guard !completed else {return}
        stop();result(value)
    }
    func stop() {
        completed=true
        let capture=session
        queue.async {if capture.isRunning {capture.stopRunning()}}
    }
}
