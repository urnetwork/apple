// The sdk surface the provider host and the observers use. The once per
// connect decision is a line for line copy of sdk tunnel_connect_once.go,
// whose own Go tests pin it; here it lets the driver count what the app does
// with it. TestTunnelStatusFixtureConnectOnceAnswersAsTheSdk holds the copy to
// the sdk's answers.
import Foundation

public let SdkAppProviderTunnelStatusUnknown = "unknown"
public let SdkAppProviderTunnelStatusInvalid = "invalid"
public let SdkAppProviderTunnelStatusDisconnected = "disconnected"
public let SdkAppProviderTunnelStatusConnecting = "connecting"
public let SdkAppProviderTunnelStatusConnected = "connected"
public let SdkAppProviderTunnelStatusReasserting = "reasserting"
public let SdkAppProviderTunnelStatusDisconnecting = "disconnecting"

public let SdkAppProviderStatusOff = "off"
public let SdkAppProviderStatusWaiting = "waiting"
public let SdkAppProviderStatusStarting = "starting"
public let SdkAppProviderStatusRunning = "running"
public let SdkAppProviderStatusStopping = "stopping"

public final class SdkTunnelConnectOnce {
    private var acted = false
    private var actedConnectTimeUnixMilli: Int64 = 0

    public init() {}

    public func report(_ tunnelStatus: String?, connectTimeUnixMilli: Int64) -> Bool {
        switch tunnelStatus {
        case SdkAppProviderTunnelStatusConnected:
            break
        case SdkAppProviderTunnelStatusDisconnected, SdkAppProviderTunnelStatusInvalid:
            acted = false
            return false
        default:
            return false
        }
        if connectTimeUnixMilli != 0 && connectTimeUnixMilli == actedConnectTimeUnixMilli {
            acted = true
            return false
        }
        if acted {
            if connectTimeUnixMilli == 0 {
                return false
            }
            if actedConnectTimeUnixMilli == 0 {
                actedConnectTimeUnixMilli = connectTimeUnixMilli
                return false
            }
        }
        acted = true
        actedConnectTimeUnixMilli = connectTimeUnixMilli
        return true
    }
}

public func SdkNewTunnelConnectOnce() -> SdkTunnelConnectOnce? {
    SdkTunnelConnectOnce()
}

public protocol SdkSubProtocol {
    func close()
}

public protocol SdkAppProviderStatusChangeListenerProtocol: AnyObject {
    func appProviderStatusChanged(_ status: String?)
}

public final class SdkId {
    public init() {}
}

public final class SdkDeviceRemote {
    public init() {}
    public func getInstanceId() -> SdkId? { nil }
    public func getClientJwt() -> String { "" }
}

public final class SdkNetworkSpace {
    public init() {}
    public func toJson(_ error: NSErrorPointer) -> String { "" }
}

public final class SdkClientInfo {}

public func SdkNewClientInfoWithDistribution(_ deviceType: String?, _ appVersion: String?, _ distribution: String?) -> SdkClientInfo? {
    SdkClientInfo()
}

public func SdkSetMemoryLimit(_ byteCount: Int64) {}

public func SdkAppProviderShouldRegisterLoginItem(_ providesWhileVpnOff: Bool, _ loginItemEnabled: Bool, _ registeredBefore: Bool) -> Bool {
    false
}

/// Records the tunnel statuses the host reports.
public final class SdkAppProvider {
    public static var last: SdkAppProvider?
    public private(set) var tunnelStatuses: [String] = []
    public private(set) var adoptedIdentityCount = 0

    public init() {}

    public func add(_ listener: SdkAppProviderStatusChangeListenerProtocol?) -> SdkSubProtocol? {
        Subscription()
    }
    public func setIdentity(_ networkSpaceJson: String?, byClientJwt: String?, instanceId: SdkId?) {}
    public func signOut() {}
    public func setProvideControlMode(_ provideControlMode: String?) {}
    public func setRpcServer(_ serverPem: String?, clientCertPem: String?, hostPort: String?) {}
    public func setTunnelStatus(_ tunnelStatus: String?) {
        tunnelStatuses.append(tunnelStatus ?? "")
    }
    public func setTunnelWanted(_ tunnelWanted: Bool) {}
    public func setProvidePaused(_ providePaused: Bool) {}
    public func getProvidesWhileVpnOff() -> Bool { false }
    public func getClientIdentityJson() -> String { "" }
    public func adoptClientIdentityJson(_ clientIdentityJson: String?) throws {
        adoptedIdentityCount += 1
    }
    public func close() {}

    private final class Subscription: SdkSubProtocol {
        func close() {}
    }
}

public func SdkNewAppProvider(
    _ storagePath: String?,
    _ clientInfo: SdkClientInfo?,
    _ deviceDescription: String?,
    _ deviceSpec: String?,
    _ appVersion: String?,
    _ memoryTargetByteCount: Int64
) -> SdkAppProvider? {
    let provider = SdkAppProvider()
    SdkAppProvider.last = provider
    return provider
}
