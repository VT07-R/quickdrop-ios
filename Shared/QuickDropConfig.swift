import Foundation

enum QuickDropConfig {
    /// Automatically derives the main app bundle ID in both the app and the `.broadcast` extension,
    /// so AltStore / SideStore / Sideloadly bundle-ID rewriting keeps App Groups and preferredExtension aligned.
    static var mainBundleId: String {
        let raw = Bundle.main.bundleIdentifier ?? "tech.teivt43.quickdrop"
        if raw.hasSuffix(".broadcast") {
            return String(raw.dropLast(".broadcast".count))
        }
        return raw
    }

    static var broadcastExtensionBundleId: String {
        "\(mainBundleId).broadcast"
    }

    static var appGroupId: String {
        var candidates: [String] = []
        if let altGroups = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            candidates.append(contentsOf: altGroups)
        }
        candidates.append("group.\(mainBundleId)")
        candidates.append("group.tech.teivt43.quickdrop")
        for group in candidates where !group.isEmpty {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
                return group
            }
        }
        return "group.\(mainBundleId)"
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }

    private enum Keys {
        static let serverUrl = "qd_server_url"
        static let roomCode = "qd_room_code"
        static let deviceName = "qd_device_name"
        static let hostPeerId = "qd_host_peer_id"
        static let targetPeerId = "qd_target_peer_id"
        static let watchRequestNonce = "qd_watch_req_nonce"
        static let lastAliveMs = "qd_broadcast_alive_ms"
        static let broadcastClientId = "qd_broadcast_client_id"
        static let broadcastStatus = "qd_broadcast_status"
        static let lastError = "qd_last_error"
        static let isBroadcasting = "qd_is_broadcasting"
    }

    static var serverUrl: String {
        get {
            let val = sharedDefaults.string(forKey: Keys.serverUrl)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (val?.isEmpty == false) ? val! : "wss://drop.teivt43.tech/ws"
        }
        set {
            sharedDefaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.serverUrl)
        }
    }

    static var roomCode: String {
        get {
            sharedDefaults.string(forKey: Keys.roomCode) ?? ""
        }
        set {
            let clean = String(newValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16))
            sharedDefaults.set(clean, forKey: Keys.roomCode)
        }
    }

    static var deviceName: String {
        get {
            let val = sharedDefaults.string(forKey: Keys.deviceName)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (val?.isEmpty == false) ? val! : "iPhone"
        }
        set {
            let clean = String(newValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
            sharedDefaults.set(clean, forKey: Keys.deviceName)
        }
    }

    static var hostPeerId: String {
        get { sharedDefaults.string(forKey: Keys.hostPeerId) ?? "" }
        set { sharedDefaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.hostPeerId) }
    }

    static var targetPeerId: String {
        get { sharedDefaults.string(forKey: Keys.targetPeerId) ?? "" }
        set { sharedDefaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.targetPeerId) }
    }

    static var watchRequestNonce: Int {
        get { sharedDefaults.integer(forKey: Keys.watchRequestNonce) }
        set { sharedDefaults.set(newValue, forKey: Keys.watchRequestNonce) }
    }

    static var lastAliveMs: Int {
        get { sharedDefaults.integer(forKey: Keys.lastAliveMs) }
        set { sharedDefaults.set(newValue, forKey: Keys.lastAliveMs) }
    }

    static var broadcastClientId: String {
        get { sharedDefaults.string(forKey: Keys.broadcastClientId) ?? "" }
        set { sharedDefaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.broadcastClientId) }
    }

    static var broadcastStatus: String {
        get { sharedDefaults.string(forKey: Keys.broadcastStatus) ?? "Sẵn sàng" }
        set { sharedDefaults.set(newValue, forKey: Keys.broadcastStatus) }
    }

    static var lastError: String {
        get { sharedDefaults.string(forKey: Keys.lastError) ?? "" }
        set { sharedDefaults.set(newValue, forKey: Keys.lastError) }
    }

    static var isBroadcasting: Bool {
        get { sharedDefaults.bool(forKey: Keys.isBroadcasting) }
        set { sharedDefaults.set(newValue, forKey: Keys.isBroadcasting) }
    }
}
