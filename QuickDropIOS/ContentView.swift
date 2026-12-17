import AVFoundation
import ReplayKit
import SwiftUI
import UIKit
import WebKit

private let quickDropWebURL = URL(string: "https://drop.teivt43.tech/")!

private func findButton(in view: UIView) -> UIButton? {
    for subview in view.subviews {
        if let btn = subview as? UIButton {
            return btn
        }
        if let nested = findButton(in: subview) {
            return nested
        }
    }
    return nil
}

/// Real unobstructed Apple RPSystemBroadcastPickerView wrapped so it can BOTH be tapped directly
/// AND triggered programmatically via `.sendActions(for: .allTouchEvents)`.
struct SystemBroadcastPickerHost: UIViewRepresentable {
    var preferredExtension: String
    var triggerToken: Int
    var tintColor: UIColor = .white

    final class Coordinator {
        var lastTriggerToken: Int = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = false
        picker.backgroundColor = .clear
        if let btn = findButton(in: picker) {
            btn.imageView?.tintColor = tintColor
            btn.tintColor = tintColor
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = preferredExtension
        if let btn = findButton(in: uiView) {
            btn.imageView?.tintColor = tintColor
            btn.tintColor = tintColor
        }
        if triggerToken != context.coordinator.lastTriggerToken {
            context.coordinator.lastTriggerToken = triggerToken
            DispatchQueue.main.async {
                if let btn = findButton(in: uiView) {
                    btn.sendActions(for: .allTouchEvents)
                }
            }
        }
    }
}

/// Native iOS Hardware QR Scanner powered by AVFoundation (instant autofocus + torch + haptic).
final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScanned: ((String) -> Void)?
    var onCameraDenied: (() -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "tech.teivt43.quickdrop.qr")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasScanned = false
    private var isConfigured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkPermissionAndSetup()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        sessionQueue.async { [weak self] in
            if self?.session.isRunning == true {
                self?.session.stopRunning()
            }
        }
    }

    func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    private func checkPermissionAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureSession()
                    } else {
                        self?.onCameraDenied?()
                    }
                }
            }
        default:
            DispatchQueue.main.async { [weak self] in
                self?.onCameraDenied?()
            }
        }
    }

    private func configureSession() {
        guard !isConfigured else { return }
        isConfigured = true

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            DispatchQueue.main.async { [weak self] in
                self?.onCameraDenied?()
            }
            return
        }

        session.beginConfiguration()
        if session.canAddInput(input) {
            session.addInput(input)
        }
        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.insertSublayer(preview, at: 0)
        previewLayer = preview

        sessionQueue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !hasScanned,
              let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              obj.type == .qr,
              let raw = obj.stringValue,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        hasScanned = true
        setTorch(false)
        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.success)
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
        onScanned?(raw)
    }
}

struct NativeQRScannerRepresentable: UIViewControllerRepresentable {
    @Binding var torchOn: Bool
    var onScanned: (String) -> Void
    var onCameraDenied: () -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onScanned = onScanned
        vc.onCameraDenied = onCameraDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {
        uiViewController.setTorch(torchOn)
    }
}

struct QRScannerSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var torchOn = false
    @State private var cameraDenied = false
    var onScanned: (String) -> Void

    private let ubuntuOrange = Color(red: 0.914, green: 0.329, blue: 0.125)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !cameraDenied {
                NativeQRScannerRepresentable(
                    torchOn: $torchOn,
                    onScanned: { code in
                        onScanned(code)
                        dismiss()
                    },
                    onCameraDenied: {
                        cameraDenied = true
                    }
                )
                .ignoresSafeArea()

                // Reticle overlay
                VStack {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color.black.opacity(0.62))
                                .clipShape(Circle())
                        }
                        Spacer()
                        Text("Quét mã QR vào phòng")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.black.opacity(0.58))
                            .clipShape(Capsule())
                        Spacer()
                        Button {
                            torchOn.toggle()
                        } label: {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.headline)
                                .foregroundStyle(torchOn ? ubuntuOrange : .white)
                                .frame(width: 40, height: 40)
                                .background(Color.black.opacity(0.62))
                                .clipShape(Circle())
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 16)

                    Spacer()

                    RoundedRectangle(cornerRadius: 20)
                        .stroke(ubuntuOrange, lineWidth: 3)
                        .frame(width: 248, height: 248)
                        .background(Color.clear)

                    Text("Đưa mã QR trên máy tính vào khung cam")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.66))
                        .clipShape(Capsule())
                        .padding(.top, 20)

                    Spacer()
                }
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(ubuntuOrange)
                    Text("Chưa cấp quyền Camera")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Vào Cài đặt → QuickDrop → bật quyền Camera để quét mã QR vào phòng.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("Mở Cài đặt iPhone") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(ubuntuOrange)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    Button("Đóng") {
                        dismiss()
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.top, 4)
                }
            }
        }
    }
}

final class QuickDropWebBridge: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    @Published var isLoading: Bool = true
    @Published var loadError: String? = nil
    @Published var triggerToken: Int = 0
    @Published var showBroadcastSheet: Bool = false
    @Published var showQrScanner: Bool = false
    @Published var activeRoomCode: String = QuickDropConfig.roomCode
    @Published var isBroadcasting: Bool = QuickDropConfig.isBroadcasting
    @Published var broadcastStatus: String = QuickDropConfig.broadcastStatus
    @Published var broadcastError: String = QuickDropConfig.lastError

    weak var webView: WKWebView?
    private var lastPushedState: String = ""

    private func isReplayKitReallyRunning() -> Bool {
        guard QuickDropConfig.isBroadcasting else { return false }
        let nowMs = Int(Date().timeIntervalSince1970 * 1000)
        let aliveFresh = QuickDropConfig.lastAliveMs > 0 && (nowMs - QuickDropConfig.lastAliveMs) < 4000
        let captured = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.isCaptured ?? UIScreen.main.isCaptured
        return captured && aliveFresh
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "quickdropNative",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else {
            return
        }

        DispatchQueue.main.async {
            if let room = body["roomCode"] as? String {
                QuickDropConfig.roomCode = room
                self.activeRoomCode = QuickDropConfig.roomCode
            }
            if let name = body["deviceName"] as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                QuickDropConfig.deviceName = name
            }
            if let hostId = body["hostPeerId"] as? String {
                QuickDropConfig.hostPeerId = hostId
            }
            if let targetId = body["targetPeerId"] as? String {
                QuickDropConfig.targetPeerId = targetId
            }

            if action == "startBroadcast" {
                let targetId = (body["targetPeerId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if self.isReplayKitReallyRunning() && !targetId.isEmpty {
                    // Confirmed live ReplayKit extension — signal it directly to invite the requesting viewer!
                    QuickDropConfig.targetPeerId = targetId
                    QuickDropConfig.watchRequestNonce = Int(Date().timeIntervalSince1970 * 1000)
                } else {
                    if !self.isReplayKitReallyRunning() {
                        QuickDropConfig.isBroadcasting = false
                        QuickDropConfig.broadcastClientId = ""
                    }
                    self.showBroadcastSheet = true
                }
            } else if action == "scanQr" {
                self.showQrScanner = true
            } else if action == "sync" {
                self.pushBroadcastStateToWeb(force: true)
            }
        }
    }

    func deliverScannedQr(_ rawText: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: [rawText]),
              let arrJson = String(data: data, encoding: .utf8) else {
            return
        }
        DispatchQueue.main.async {
            self.webView?.evaluateJavaScript(
                "window.__qdNativeQrScanned && window.__qdNativeQrScanned((\(arrJson))[0]);",
                completionHandler: nil
            )
        }
    }

    func reloadWeb() {
        loadError = nil
        isLoading = true
        webView?.load(URLRequest(url: quickDropWebURL, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    func pollBroadcastStatus() {
        var live = QuickDropConfig.isBroadcasting
        if live && !isReplayKitReallyRunning() {
            // Auto-clear stale flag if iOS terminated the broadcast extension in background
            let nowMs = Int(Date().timeIntervalSince1970 * 1000)
            if QuickDropConfig.lastAliveMs > 0 && (nowMs - QuickDropConfig.lastAliveMs) >= 4000 {
                QuickDropConfig.isBroadcasting = false
                QuickDropConfig.broadcastClientId = ""
                live = false
            }
        }
        let status = QuickDropConfig.broadcastStatus
        let err = QuickDropConfig.lastError
        let clientId = QuickDropConfig.broadcastClientId

        if live != isBroadcasting {
            isBroadcasting = live
            if live && showBroadcastSheet {
                showBroadcastSheet = false
            }
        }
        broadcastStatus = status
        broadcastError = err

        let payload: [String: Any] = [
            "isBroadcasting": live,
            "status": status,
            "lastError": err,
            "broadcastPeerId": clientId,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload),
           let json = String(data: data, encoding: .utf8),
           json != lastPushedState {
            lastPushedState = json
            webView?.evaluateJavaScript("window.__qdNativeBroadcastState && window.__qdNativeBroadcastState(\(json));", completionHandler: nil)
        }
    }

    func pushBroadcastStateToWeb(force: Bool = false) {
        if force { lastPushedState = "" }
        pollBroadcastStatus()
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = true
            self.loadError = nil
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.loadError = nil
            self.pushBroadcastStateToWeb(force: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        DispatchQueue.main.async {
            self.isLoading = false
            self.loadError = error.localizedDescription
        }
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            UIApplication.shared.open(url)
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: "QuickDrop", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presentAlert(alert, fallback: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: "QuickDrop", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Đồng ý", style: .default) { _ in completionHandler(true) })
        presentAlert(alert) { completionHandler(false) }
    }

    private func presentAlert(_ alert: UIAlertController, fallback: () -> Void) {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            fallback()
            return
        }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        top.present(alert, animated: true)
    }
}

struct QuickDropWebView: UIViewRepresentable {
    @ObservedObject var bridge: QuickDropWebBridge

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = "QuickDropIOS/1.0.12"
        config.userContentController.add(bridge, name: "quickdropNative")

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = bridge
        webView.uiDelegate = bridge
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.078, green: 0.078, blue: 0.078, alpha: 1.0)
        webView.scrollView.backgroundColor = UIColor(red: 0.078, green: 0.078, blue: 0.078, alpha: 1.0)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.allowsBackForwardNavigationGestures = false

        bridge.webView = webView
        webView.load(URLRequest(url: quickDropWebURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ContentView: View {
    @StateObject private var bridge = QuickDropWebBridge()
    private let statusTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    private let panelDark = Color(red: 0.067, green: 0.067, blue: 0.067)     // #111111
    private let cardDark = Color(red: 0.141, green: 0.141, blue: 0.149)      // #242426
    private let ubuntuOrange = Color(red: 0.914, green: 0.329, blue: 0.125)  // #e95420
    private let liveGreen = Color(red: 0.200, green: 0.820, blue: 0.478)     // #33d17a

    var body: some View {
        ZStack {
            panelDark.ignoresSafeArea()

            // Full Ubuntu OS Web UI (https://drop.teivt43.tech) — edge-to-edge covering notch & home indicator
            QuickDropWebView(bridge: bridge)
                .ignoresSafeArea()

            // Initial loading indicator
            if bridge.isLoading && bridge.loadError == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(ubuntuOrange)
                        .scaleEffect(1.2)
                    Text("Đang mở QuickDrop...")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(24)
                .background(cardDark)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }

            // Offline / load error fallback
            if let err = bridge.loadError {
                VStack(spacing: 14) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 36))
                        .foregroundStyle(ubuntuOrange)
                    Text("Không thể kết nối QuickDrop")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                    Button("Thử kết nối lại") {
                        bridge.reloadWeb()
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(ubuntuOrange)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .padding(24)
                .frame(maxWidth: 320)
                .background(cardDark)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
            }
        }
        .fullScreenCover(isPresented: $bridge.showQrScanner) {
            QRScannerSheetView { scanned in
                bridge.deliverScannedQr(scanned)
            }
        }
        .sheet(isPresented: $bridge.showBroadcastSheet) {
            VStack(spacing: 18) {
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 40, height: 5)
                    .padding(.top, 10)

                HStack(spacing: 10) {
                    Circle()
                        .fill(bridge.isBroadcasting ? liveGreen : ubuntuOrange)
                        .frame(width: 10, height: 10)
                    Text(bridge.isBroadcasting ? "Đang phát màn hình iPhone" : "Phát màn hình iPhone (ReplayKit)")
                        .font(.headline)
                        .foregroundStyle(.white)
                }

                if !bridge.activeRoomCode.isEmpty {
                    Text("Phòng \(bridge.activeRoomCode) · Chạy nền không bị ngắt khi thoát app hoặc khóa màn hình")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.75))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                }

                // Direct, unobstructed native Apple ReplayKit circle button (100% reliable on iOS 16–27)
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(bridge.isBroadcasting ? Color.red.opacity(0.25) : ubuntuOrange.opacity(0.24))
                            .frame(width: 84, height: 84)
                            .overlay(
                                Circle()
                                    .stroke(bridge.isBroadcasting ? Color.red : ubuntuOrange, lineWidth: 2)
                            )
                        SystemBroadcastPickerHost(
                            preferredExtension: QuickDropConfig.broadcastExtensionBundleId,
                            triggerToken: bridge.triggerToken,
                            tintColor: .white
                        )
                        .frame(width: 64, height: 64)
                    }

                    Text("Chạm vào biểu tượng ghi hình tròn ở trên → chọn Bắt đầu truyền phát")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.vertical, 6)
                .onAppear {
                    // Auto-trigger Apple Broadcast Sheet after SwiftUI sheet animation settles (zero modal collision)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                        if bridge.showBroadcastSheet {
                            bridge.triggerToken += 1
                        }
                    }
                }

                if !bridge.broadcastError.isEmpty {
                    Text(bridge.broadcastError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 16)
                        .multilineTextAlignment(.center)
                }

                Button("Đóng") {
                    bridge.showBroadcastSheet = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
            .background(cardDark.ignoresSafeArea())
            .presentationDetents([.height(310)])
            .presentationDragIndicator(.hidden)
        }
        .onAppear {
            if QuickDropConfig.deviceName == "iPhone" {
                QuickDropConfig.deviceName = UIDevice.current.name
            }
            bridge.pollBroadcastStatus()
        }
        .onReceive(statusTimer) { _ in
            bridge.pollBroadcastStatus()
        }
    }
}
