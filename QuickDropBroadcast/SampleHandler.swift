import CoreMedia
import Foundation
import ImageIO
import ReplayKit
import WebRTC

final class SampleHandler: RPBroadcastSampleHandler {
    private var factory: RTCPeerConnectionFactory?
    private var peerConnection: RTCPeerConnection?
    private var videoSource: RTCVideoSource?
    private var videoCapturer: RTCVideoCapturer?
    private var videoTrack: RTCVideoTrack?

    private var wsTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var pingTimer: DispatchSourceTimer?
    private var nonceTimer: DispatchSourceTimer?
    private let workQueue = DispatchQueue(label: "tech.teivt43.quickdrop.broadcast")

    private var clientId: String = "ios-\(UUID().uuidString.prefix(8).lowercased())"
    private var roomCode: String = ""
    private var activePeerId: String?
    private var activePeerName: String = ""
    private var isStreaming: Bool = false
    private var lastFrameTimeNs: Int64 = 0
    private var adaptedWidth: Int = 0
    private var adaptedHeight: Int = 0
    private var lastHandledWatchNonce: Int = 0
    private let minFrameIntervalNs: Int64 = 33_000_000 // ~30 fps cap to protect 50 MB ReplayKit RAM limit

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        let code = QuickDropConfig.roomCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else {
            let err = NSError(
                domain: "QuickDropBroadcast",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Chưa nhập Mã phòng trong ứng dụng QuickDrop."]
            )
            QuickDropConfig.lastError = err.localizedDescription
            QuickDropConfig.isBroadcasting = false
            finishBroadcastWithError(err)
            return
        }

        roomCode = code
        lastHandledWatchNonce = QuickDropConfig.watchRequestNonce
        QuickDropConfig.lastError = ""
        QuickDropConfig.broadcastClientId = clientId
        QuickDropConfig.lastAliveMs = Int(Date().timeIntervalSince1970 * 1000)
        QuickDropConfig.isBroadcasting = true
        QuickDropConfig.broadcastStatus = "Đang kết nối Phòng \(code)..."

        workQueue.async { [weak self] in
            self?.setupWebRTCFactory()
            self?.connectWebSocket()
        }
    }

    override func broadcastPaused() {
        QuickDropConfig.broadcastStatus = "Tạm dừng truyền phát"
    }

    override func broadcastResumed() {
        QuickDropConfig.broadcastStatus = isStreaming
            ? "Đang phát -> \(activePeerName)"
            : "Đang chờ thiết bị trong Phòng \(roomCode)..."
    }

    override func broadcastFinished() {
        QuickDropConfig.isBroadcasting = false
        QuickDropConfig.lastAliveMs = 0
        QuickDropConfig.broadcastClientId = ""
        QuickDropConfig.broadcastStatus = "Đã dừng"
        workQueue.sync {
            if let peerId = activePeerId {
                sendJSON(["type": "screen-stop", "to": peerId])
            }
            teardownPeerConnection()
            teardownWebSocket()
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, isStreaming else { return }
        autoreleasepool {
            guard let source = videoSource, let capturer = videoCapturer else { return }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            let timeStampNs = Int64(CMTimeGetSeconds(pts) * 1_000_000_000)
            if timeStampNs - lastFrameTimeNs < minFrameIntervalNs {
                return
            }
            lastFrameTimeNs = timeStampNs

            let srcW = CVPixelBufferGetWidth(pixelBuffer)
            let srcH = CVPixelBufferGetHeight(pixelBuffer)
            if srcW > 0 && srcH > 0 {
                let maxLongEdge: Double = 1440.0
                let longEdge = Double(max(srcW, srcH))
                let scale = longEdge > maxLongEdge ? (maxLongEdge / longEdge) : 1.0
                let targetW = max(2, Int((Double(srcW) * scale) / 2.0) * 2)
                let targetH = max(2, Int((Double(srcH) * scale) / 2.0) * 2)
                if targetW != adaptedWidth || targetH != adaptedHeight {
                    adaptedWidth = targetW
                    adaptedHeight = targetH
                    source.adaptOutputFormat(toWidth: Int32(targetW), height: Int32(targetH), fps: 24)
                }
            }

            let rotation = extractRotation(from: sampleBuffer)
            let rtcBuffer = RTCCVPixelBuffer(pixelBuffer: pixelBuffer)
            let frame = RTCVideoFrame(buffer: rtcBuffer, rotation: rotation, timeStampNs: timeStampNs)
            source.capturer(capturer, didCapture: frame)
        }
    }

    private func extractRotation(from sampleBuffer: CMSampleBuffer) -> RTCVideoRotation {
        guard let raw = CMGetAttachment(
            sampleBuffer,
            key: RPVideoSampleOrientationKey as CFString,
            attachmentModeOut: nil
        ) as? NSNumber else {
            return ._0
        }
        switch CGImagePropertyOrientation(rawValue: raw.uint32Value) {
        case .left:
            return ._90
        case .down:
            return ._180
        case .right:
            return ._270
        default:
            return ._0
        }
    }

    // MARK: - WebRTC Setup

    private func setupWebRTCFactory() {
        RTCInitializeSSL()
        let encoderFactory = RTCDefaultVideoEncoderFactory()
        let decoderFactory = RTCDefaultVideoDecoderFactory()
        let f = RTCPeerConnectionFactory(encoderFactory: encoderFactory, decoderFactory: decoderFactory)
        let source = f.videoSource()
        adaptedWidth = 0
        adaptedHeight = 0
        let capturer = RTCVideoCapturer(delegate: source)
        let track = f.videoTrack(with: source, trackId: "quickdrop-ios-screen")
        track.isEnabled = true

        factory = f
        videoSource = source
        videoCapturer = capturer
        videoTrack = track
    }

    private func teardownPeerConnection() {
        isStreaming = false
        peerConnection?.close()
        peerConnection = nil
    }

    private func startWebRTCOffer(to peerId: String, peerName: String) {
        teardownPeerConnection()
        guard let factory = factory, let track = videoTrack else { return }

        activePeerId = peerId
        activePeerName = peerName

        let config = RTCConfiguration()
        config.iceServers = [
            RTCIceServer(urlStrings: [
                "stun:stun.l.google.com:19302",
                "stun:stun1.l.google.com:19302",
                "stun:stun.cloudflare.com:3478",
            ])
        ]
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let pc = factory.peerConnection(with: config, constraints: constraints, delegate: self) else {
            return
        }
        if let sender = pc.add(track, streamIds: ["quickdrop-screen-stream"]) {
            let params = sender.parameters
            if let encoding = params.encodings.first {
                encoding.maxBitrateBps = NSNumber(value: 2_500_000)
                encoding.minBitrateBps = NSNumber(value: 450_000)
                encoding.maxFramerate = NSNumber(value: 24)
                sender.parameters = params
            }
        }
        peerConnection = pc
        isStreaming = true

        let offerConstraints = RTCMediaConstraints(
            mandatoryConstraints: [
                "OfferToReceiveAudio": "false",
                "OfferToReceiveVideo": "false",
            ],
            optionalConstraints: nil
        )

        pc.offer(for: offerConstraints) { [weak self] sdp, error in
            guard let self = self, let sdp = sdp, error == nil else { return }
            pc.setLocalDescription(sdp) { [weak self] err in
                guard let self = self, err == nil else { return }
                self.workQueue.async {
                    self.sendJSON([
                        "type": "screen-offer",
                        "to": peerId,
                        "fresh": true,
                        "sdp": [
                            "type": "offer",
                            "sdp": sdp.sdp,
                        ],
                    ])
                    QuickDropConfig.broadcastStatus = "Đang phát -> \(peerName)"
                }
            }
        }
    }

    // MARK: - Signaling WebSocket (wss://drop.teivt43.tech/ws)

    private func connectWebSocket() {
        teardownWebSocket()

        var base = QuickDropConfig.serverUrl
        if !base.hasPrefix("ws://") && !base.hasPrefix("wss://") {
            base = "wss://drop.teivt43.tech/ws"
        }
        var comps = URLComponents(string: base)
        comps?.queryItems = [
            URLQueryItem(name: "id", value: clientId),
            URLQueryItem(name: "room", value: roomCode),
        ]
        guard let url = comps?.url else {
            QuickDropConfig.lastError = "URL máy chủ không hợp lệ."
            return
        }

        let sessionConfig = URLSessionConfiguration.default
        sessionConfig.httpAdditionalHeaders = [
            "User-Agent": "QuickDrop-iOS/1.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)"
        ]
        let session = URLSession(configuration: sessionConfig)
        let task = session.webSocketTask(with: url)
        urlSession = session
        wsTask = task
        task.resume()

        let deviceName = QuickDropConfig.deviceName
        sendJSON(["type": "rename", "name": deviceName])
        QuickDropConfig.broadcastStatus = "Đang chờ thiết bị trong Phòng \(roomCode)..."

        startPingTimer()
        receiveNextMessage()
    }

    private func teardownWebSocket() {
        pingTimer?.cancel()
        pingTimer = nil
        nonceTimer?.cancel()
        nonceTimer = nil
        wsTask?.cancel(with: .normalClosure, reason: nil)
        wsTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
    }

    private func startPingTimer() {
        let timer = DispatchSource.makeTimerSource(queue: workQueue)
        timer.schedule(deadline: .now() + 12, repeating: 12)
        timer.setEventHandler { [weak self] in
            self?.sendJSON(["type": "ping"])
        }
        timer.resume()
        pingTimer = timer

        let watchTimer = DispatchSource.makeTimerSource(queue: workQueue)
        watchTimer.schedule(deadline: .now() + 0.8, repeating: 0.8)
        watchTimer.setEventHandler { [weak self] in
            guard let self = self else { return }
            QuickDropConfig.lastAliveMs = Int(Date().timeIntervalSince1970 * 1000)

            // Sync room changes dynamically if user switched/scanned into a new room while broadcasting
            let latestRoom = QuickDropConfig.roomCode.trimmingCharacters(in: .whitespacesAndNewlines)
            if !latestRoom.isEmpty && latestRoom != self.roomCode {
                self.roomCode = latestRoom
                self.activePeerId = nil
                self.teardownPeerConnection()
                QuickDropConfig.broadcastStatus = "Đang chuyển sang Phòng \(latestRoom)..."
                self.sendJSON(["type": "switch-room", "room": latestRoom])
            }

            let nonce = QuickDropConfig.watchRequestNonce
            guard nonce != 0 && nonce != self.lastHandledWatchNonce else { return }
            self.lastHandledWatchNonce = nonce
            let targetId = QuickDropConfig.targetPeerId
            guard !targetId.isEmpty && targetId != self.clientId else { return }
            self.activePeerId = targetId
            self.activePeerName = "Thiết bị trong phòng"
            self.teardownPeerConnection()
            QuickDropConfig.broadcastStatus = "Đang kết nối tới người xem..."
            self.sendJSON(["type": "screen-invite", "to": targetId])
        }
        watchTimer.resume()
        nonceTimer = watchTimer
    }

    private func sendJSON(_ dict: [String: Any]) {
        guard let task = wsTask,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        task.send(.string(text)) { _ in }
    }

    private func receiveNextMessage() {
        wsTask?.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.workQueue.async {
                        self.handleSignalText(text)
                    }
                }
                self.receiveNextMessage()
            case .failure:
                self.workQueue.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self = self, QuickDropConfig.isBroadcasting else { return }
                    self.connectWebSocket()
                }
            }
        }
    }

    private func handleSignalText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = msg["type"] as? String else {
            return
        }

        switch type {
        case "peers":
            guard activePeerId == nil,
                  let roomPeers = msg["roomPeers"] as? [[String: Any]] else {
                return
            }
            let hostId = QuickDropConfig.hostPeerId
            let preferredTarget = QuickDropConfig.targetPeerId
            let remotePeers = roomPeers.filter { peer in
                guard let pid = peer["id"] as? String else { return false }
                if !hostId.isEmpty && pid == hostId { return false }
                if pid == clientId { return false }
                return true
            }
            let chosen = remotePeers.first(where: { ($0["id"] as? String) == preferredTarget }) ?? remotePeers.first
            guard let target = chosen, let peerId = target["id"] as? String else {
                return
            }
            let peerName = (target["name"] as? String) ?? "Thiết bị trong phòng"
            activePeerId = peerId
            activePeerName = peerName
            QuickDropConfig.broadcastStatus = "Đã gửi mời tới \(peerName)..."
            sendJSON(["type": "screen-invite", "to": peerId])

        case "screen-watch-req":
            guard let fromId = msg["from"] as? String else { return }
            let fromName = (msg["fromName"] as? String) ?? "Thiết bị trong phòng"
            sendJSON([
                "type": "screen-consent",
                "to": fromId,
                "allow": true,
                "role": "sharer",
            ])
            startWebRTCOffer(to: fromId, peerName: fromName)

        case "screen-consent":
            guard let fromId = msg["from"] as? String else { return }
            let allow = (msg["allow"] as? Bool) ?? false
            let role = (msg["role"] as? String) ?? ""
            let fromName = (msg["fromName"] as? String) ?? activePeerName
            if allow && role == "viewer" {
                startWebRTCOffer(to: fromId, peerName: fromName)
            } else if !allow {
                activePeerId = nil
                teardownPeerConnection()
                QuickDropConfig.broadcastStatus = "\(fromName) đã từ chối. Đang chờ..."
            }

        case "screen-resume":
            guard let fromId = msg["from"] as? String else { return }
            let fromName = (msg["fromName"] as? String) ?? activePeerName
            startWebRTCOffer(to: fromId, peerName: fromName)

        case "screen-answer":
            guard let pc = peerConnection,
                  let sdpDict = msg["sdp"] as? [String: Any],
                  let sdpStr = sdpDict["sdp"] as? String else {
                return
            }
            let remote = RTCSessionDescription(type: .answer, sdp: sdpStr)
            pc.setRemoteDescription(remote) { _ in }

        case "screen-ice":
            guard let pc = peerConnection,
                  let cand = msg["candidate"] as? [String: Any],
                  let sdp = cand["candidate"] as? String else {
                return
            }
            let sdpMid = cand["sdpMid"] as? String
            let sdpMLineIndex = Int32((cand["sdpMLineIndex"] as? Int) ?? 0)
            let ice = RTCIceCandidate(sdp: sdp, sdpMLineIndex: sdpMLineIndex, sdpMid: sdpMid)
            pc.add(ice) { _ in }

        case "screen-stop":
            activePeerId = nil
            teardownPeerConnection()
            QuickDropConfig.broadcastStatus = "Người xem đã dừng. Đang chờ trong Phòng \(roomCode)..."

        case "screen-error":
            if let reason = msg["reason"] as? String {
                QuickDropConfig.lastError = reason
            }

        default:
            break
        }
    }
}

extension SampleHandler: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        workQueue.async { [weak self] in
            guard let self = self, let peerId = self.activePeerId else { return }
            self.sendJSON([
                "type": "screen-ice",
                "to": peerId,
                "candidate": [
                    "candidate": candidate.sdp,
                    "sdpMid": candidate.sdpMid ?? "",
                    "sdpMLineIndex": candidate.sdpMLineIndex,
                ],
            ])
        }
    }
}
