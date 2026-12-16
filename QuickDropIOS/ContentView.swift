import ReplayKit
import SwiftUI

struct BroadcastPickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = QuickDropConfig.broadcastExtensionBundleId
        picker.showsMicrophoneButton = false
        for subview in picker.subviews {
            if let btn = subview as? UIButton {
                btn.imageView?.tintColor = .white
            }
        }
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {
        uiView.preferredExtension = QuickDropConfig.broadcastExtensionBundleId
    }
}

struct ContentView: View {
    @State private var roomCode: String = QuickDropConfig.roomCode
    @State private var deviceName: String = {
        let saved = QuickDropConfig.deviceName
        return saved == "iPhone" ? UIDevice.current.name : saved
    }()
    @State private var serverUrl: String = QuickDropConfig.serverUrl
    @State private var statusText: String = QuickDropConfig.broadcastStatus
    @State private var lastError: String = QuickDropConfig.lastError
    @State private var isLive: Bool = QuickDropConfig.isBroadcasting
    @State private var showAdvanced: Bool = false

    private let statusTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    private let bgColor = Color(red: 0.141, green: 0.141, blue: 0.141)       // #242424 Adwaita Dark
    private let cardColor = Color(red: 0.118, green: 0.118, blue: 0.118)     // #1e1e1e
    private let surfaceColor = Color(red: 0.098, green: 0.098, blue: 0.098)  // #191919
    private let accentBlue = Color(red: 0.110, green: 0.443, blue: 0.847)    // #1c71d8
    private let liveGreen = Color(red: 0.180, green: 0.761, blue: 0.494)     // #2ec27e

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Status banner
                    HStack(spacing: 10) {
                        Circle()
                            .fill(isLive ? liveGreen : Color.gray.opacity(0.6))
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(isLive ? "Đang phát màn hình hệ thống" : "Trạng thái")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(statusText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isLive ? liveGreen : .primary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(isLive ? liveGreen.opacity(0.4) : Color.white.opacity(0.08), lineWidth: 1)
                    )

                    if !lastError.isEmpty {
                        Text(lastError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    // Room & Device form
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Mã phòng (bắt buộc giống trên web)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField("Nhập mã phòng (vd: 4829)", text: $roomCode)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(surfaceColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                    )
                                    .onChange(of: roomCode) { _, newValue in
                                        QuickDropConfig.roomCode = newValue
                                    }

                                Button("Tạo mã") {
                                    let code = String(Int.random(in: 1000...9999))
                                    roomCode = code
                                    QuickDropConfig.roomCode = code
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.08))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Tên thiết bị hiển thị")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            TextField("iPhone của bạn", text: $deviceName)
                                .padding(12)
                                .background(surfaceColor)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                )
                                .onChange(of: deviceName) { _, newValue in
                                    QuickDropConfig.deviceName = newValue
                                }
                        }

                        DisclosureGroup("Máy chủ Signaling", isExpanded: $showAdvanced) {
                            TextField("wss://drop.teivt43.tech/ws", text: $serverUrl)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(12)
                                .background(surfaceColor)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                                )
                                .padding(.top, 6)
                                .onChange(of: serverUrl) { _, newValue in
                                    QuickDropConfig.serverUrl = newValue
                                }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                    .padding(16)
                    .background(cardColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )

                    // Native iOS ReplayKit Broadcast Trigger
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14)
                                .fill(roomCode.trimmingCharacters(in: .whitespaces).isEmpty ? Color.gray.opacity(0.35) : accentBlue)
                                .frame(height: 58)

                            HStack(spacing: 10) {
                                Image(systemName: isLive ? "record.circle.fill" : "display")
                                    .font(.title3)
                                Text(isLive ? "Quản lý / Dừng phát màn hình" : "Bắt đầu phát màn hình iPhone")
                                    .font(.headline)
                            }
                            .foregroundStyle(.white)
                            .allowsHitTesting(false)

                            if !roomCode.trimmingCharacters(in: .whitespaces).isEmpty {
                                BroadcastPickerView()
                                    .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 58)
                                    .opacity(0.02)
                            }
                        }

                        Text(
                            roomCode.trimmingCharacters(in: .whitespaces).isEmpty
                            ? "Hãy nhập Mã phòng trước khi bấm bắt đầu."
                            : "Chạy ở cấp hệ điều hành iOS (ReplayKit): thoát app, mở app khác hay khóa màn hình đều không bị ngắt."
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    }
                    .padding(.top, 4)
                }
                .padding(18)
            }
            .background(bgColor.ignoresSafeArea())
            .navigationTitle("QuickDrop iOS")
            .onAppear {
                QuickDropConfig.deviceName = deviceName
                QuickDropConfig.serverUrl = serverUrl
                refreshStatus()
            }
            .onReceive(statusTimer) { _ in
                refreshStatus()
            }
        }
    }

    private func refreshStatus() {
        statusText = QuickDropConfig.broadcastStatus
        lastError = QuickDropConfig.lastError
        isLive = QuickDropConfig.isBroadcasting
    }
}
