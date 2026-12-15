// Synthetic NetworkExtension that behaves the way the status observers depend
// on: a profile's status is reported by every connection object made for it,
// each posting NEVPNStatusDidChange with itself as the object, and every
// whole load makes new manager and connection objects, which post the status
// once they have read it. A manager's own loadFromPreferences reads its
// profile again in place and makes no object. Loads of both kinds are held
// until the driver completes them, in order, so loads in flight can be
// counted. Every connection object made is counted: the real NetworkExtension
// never lets one go (TestFlight 2026.12.13). No Apple VPN service is imported
// or used.
import Foundation

public enum NEVPNStatus {
    case invalid, disconnected, connecting, connected, reasserting, disconnecting
}

/// One installed profile: the tunnel's status, shared by every connection
/// object made for it.
public final class FakeProfile {
    public let providerBundleIdentifier: String
    public private(set) var status: NEVPNStatus
    public private(set) var connectedDate: Date?
    private var connections: [WeakConnection] = []

    public init(providerBundleIdentifier: String, status: NEVPNStatus, connectedDate: Date?) {
        self.providerBundleIdentifier = providerBundleIdentifier
        self.status = status
        self.connectedDate = connectedDate
    }

    /// The tunnel changes: every live connection object of the profile reads
    /// it and posts.
    public func set(status: NEVPNStatus, connectedDate: Date?) {
        self.status = status
        self.connectedDate = connectedDate
        for connection in liveConnections {
            connection.status = status
            connection.connectedDate = connectedDate
            NotificationCenter.default.post(name: .NEVPNStatusDidChange, object: connection)
        }
    }

    /// A connection object another part of the app made for this profile, as
    /// a load elsewhere makes one, reading the status and posting it.
    public func otherConnection() -> NETunnelProviderSession {
        let connection = NETunnelProviderSession(profile: self)
        connection.status = status
        connection.connectedDate = connectedDate
        return connection
    }

    public var liveConnections: [NEVPNConnection] {
        connections = connections.filter { $0.connection != nil }
        return connections.compactMap { $0.connection }
    }

    fileprivate func add(_ connection: NEVPNConnection) {
        connections.append(WeakConnection(connection: connection))
    }

    private struct WeakConnection {
        weak var connection: NEVPNConnection?
    }
}

public enum TunnelCalls {
    public static var profiles: [FakeProfile] = []
    /// Whether a new connection object has read its status by the time the
    /// load completes; false leaves it invalid until it reads, just after.
    public static var statusReadAtLoad = true
    public static var loadError: Error?
    /// Every profile read started: whole loads and in place refreshes.
    public static private(set) var loadsStarted = 0
    /// The whole loads started, each of which makes a connection object per
    /// profile.
    public static private(set) var wholeLoadsStarted = 0
    /// The connection objects made for a profile, by loads or otherwise.
    public static fileprivate(set) var connectionsMade = 0
    public static private(set) var maxLoadsInFlight = 0
    private static var pendingLoads: [() -> Void] = []
    /// Every provider message sent: the message, and the session it went to.
    public static private(set) var messages: [(text: String, session: ObjectIdentifier)] = []

    public static var loadsInFlight: Int { pendingLoads.count }

    public static func reset() {
        profiles = []
        statusReadAtLoad = true
        loadError = nil
        loadsStarted = 0
        wholeLoadsStarted = 0
        connectionsMade = 0
        maxLoadsInFlight = 0
        pendingLoads = []
        messages = []
    }

    /// Completes the oldest load in flight; false when there is none.
    @discardableResult
    public static func completeLoad() -> Bool {
        guard !pendingLoads.isEmpty else {
            return false
        }
        pendingLoads.removeFirst()()
        return true
    }

    public static func messageCount(_ prefix: String) -> Int {
        messages.filter { $0.text.hasPrefix(prefix) }.count
    }

    fileprivate static func startWholeLoad() {
        wholeLoadsStarted += 1
    }

    fileprivate static func startLoad(_ complete: @escaping () -> Void) {
        loadsStarted += 1
        pendingLoads.append(complete)
        maxLoadsInFlight = max(maxLoadsInFlight, pendingLoads.count)
    }

    fileprivate static func record(_ data: Data, session: NETunnelProviderSession) {
        messages.append((text: String(data: data, encoding: .utf8) ?? "", session: ObjectIdentifier(session)))
    }
}

open class NEVPNConnection {
    public var status: NEVPNStatus = .invalid
    public var connectedDate: Date?
    public init() {}
    open func startVPNTunnel() throws {
        try startVPNTunnel(options: nil)
    }
    open func startVPNTunnel(options: [String: NSObject]?) throws {}
    open func stopVPNTunnel() {}
}

open class NETunnelProviderSession: NEVPNConnection {
    public override init() {
        super.init()
    }

    fileprivate init(profile: FakeProfile) {
        super.init()
        TunnelCalls.connectionsMade += 1
        profile.add(self)
    }

    public func sendProviderMessage(_ data: Data, responseHandler: ((Data?) -> Void)? = nil) throws {
        TunnelCalls.record(data, session: self)
        responseHandler?(nil)
    }
}

open class NEVPNProtocol {
    public var serverAddress: String?
    public init() {}
}

public class NETunnelProviderProtocol: NEVPNProtocol {
    public var providerBundleIdentifier: String?
    public var providerConfiguration: [String: Any]?
}

open class NEVPNManager {
    public var connection: NEVPNConnection
    public var protocolConfiguration: NEVPNProtocol?
    public var localizedDescription: String?
    public var isEnabled = false
    public init() {
        connection = NEVPNConnection()
    }
    fileprivate init(connection: NEVPNConnection) {
        self.connection = connection
    }
    open func saveToPreferences(completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
    }
    /// Held until the driver completes it, as a whole load is. The manager
    /// keeps its connection object.
    open func loadFromPreferences(completionHandler: @escaping (Error?) -> Void) {
        TunnelCalls.startLoad {
            completionHandler(TunnelCalls.loadError)
        }
    }
    open func removeFromPreferences(completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
    }
}

public class NETunnelProviderManager: NEVPNManager {
    public override init() {
        super.init(connection: NETunnelProviderSession())
    }

    fileprivate init(profile: FakeProfile) {
        super.init(connection: NETunnelProviderSession(profile: profile))
        let tunnelProtocol = NETunnelProviderProtocol()
        tunnelProtocol.providerBundleIdentifier = profile.providerBundleIdentifier
        protocolConfiguration = tunnelProtocol
    }

    /// Held until the driver completes it. Completing makes a new manager and
    /// connection object per profile; each new connection reads its status
    /// and posts it, as NetworkExtension's do.
    public static func loadAllFromPreferences(
        completionHandler: @escaping ([NETunnelProviderManager]?, Error?) -> Void
    ) {
        TunnelCalls.startWholeLoad()
        TunnelCalls.startLoad {
            if let error = TunnelCalls.loadError {
                completionHandler(nil, error)
                return
            }
            let profiles = TunnelCalls.profiles
            let managers = profiles.map { NETunnelProviderManager(profile: $0) }
            let read = {
                for (manager, profile) in zip(managers, profiles) {
                    manager.connection.status = profile.status
                    manager.connection.connectedDate = profile.connectedDate
                }
            }
            if TunnelCalls.statusReadAtLoad {
                read()
            }
            completionHandler(managers, nil)
            DispatchQueue.main.async {
                read()
                for manager in managers where manager.connection.status != .invalid {
                    NotificationCenter.default.post(name: .NEVPNStatusDidChange, object: manager.connection)
                }
            }
        }
    }

    public static func loadAllFromPreferences() async throws -> [NETunnelProviderManager] {
        try await withCheckedThrowingContinuation { continuation in
            loadAllFromPreferences { managers, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: managers ?? [])
                }
            }
        }
    }
}

public class NETransparentProxyManager: NEVPNManager {
    public override init() {
        super.init(connection: NETunnelProviderSession())
    }
    public static func loadAllFromPreferences(
        completionHandler: @escaping ([NETransparentProxyManager]?, Error?) -> Void
    ) {
        completionHandler([], nil)
    }
}

public extension Notification.Name {
    static let NEVPNStatusDidChange = Notification.Name("fixture.tunnel-status")
    static let NEVPNConfigurationChange = Notification.Name("fixture.tunnel-configuration")
}
