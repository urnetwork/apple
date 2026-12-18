// SPDX-License-Identifier: MPL-2.0
//
//  TunnelInPlaceMessage.swift
//  URnetwork
//
//  The provider messages the app sends a running packet tunnel to recover or
//  reconfigure it in place, without stopping it (connect CODESTYLE.md,
//  "Connected apps hold traffic until a provider is available"; owner rule
//  2026-12-16). A stopped tunnel takes its routes with it, and until it is
//  started again the device's traffic leaves on the ordinary route. So while
//  the tunnel holds the traffic (a connection, or the kill switch), the app
//  never stops it to recover or re-key it: it sends one of these, and the
//  extension recovers inside the running process with its routes in place.
//
//  Compiled into the app and both packet tunnel targets (the app extension
//  and the macOS system extension). A provider message is NetworkExtension's
//  own channel to the extension, so it works when the device rpc does not.
//  An extension that does not know a message echoes it back
//  (PacketTunnelProvider.handleAppMessage), which no reply here decodes to.
//

import Foundation

/// The app asks the running tunnel to reconnect in place: the app's health
/// check found it unhealthy past its grace. What the extension does is its own
/// decision from its own state (tunnelAppReconnectPlan); the app says only
/// what it could see from outside.
struct TunnelReconnectRequest: Equatable, Codable {
    /// The app's device rpc to the extension is down, so the app cannot read
    /// the tunnel's state and the extension's rpc listener is opened again.
    var rpcUnreachable: Bool

    enum CodingKeys: String, CodingKey {
        case rpcUnreachable = "rpc_unreachable"
    }

    static let prefix = "tunnel-reconnect-in-place:"

    func encode() -> Data {
        TunnelInPlaceMessageCoding.encode(prefix: Self.prefix, self)
    }

    /// The request a message carries, nil for any other message.
    static func decode(_ messageData: Data) -> TunnelReconnectRequest? {
        TunnelInPlaceMessageCoding.decode(prefix: prefix, messageData)
    }
}

/// The app hands the running tunnel a new device rpc session (the listener's
/// address, its server certificate and key, and the client certificate it
/// pins), so the app can reach a tunnel whose profile carried a session the
/// app no longer holds, without restarting it. Accepted only for the
/// tunnel's own instance: the session is the app's way into this device, and
/// a different sign-in is a different device (it is restarted instead).
struct TunnelRpcSessionRequest: Equatable, Codable {
    var instanceId: String
    var serverPem: String
    var clientCertPem: String
    var hostPort: String

    enum CodingKeys: String, CodingKey {
        case instanceId = "instance_id"
        case serverPem = "rpc_server_pem"
        case clientCertPem = "rpc_client_pem"
        case hostPort = "rpc_listen_hostport"
    }

    static let prefix = "tunnel-rpc-session:"

    func encode() -> Data {
        TunnelInPlaceMessageCoding.encode(prefix: Self.prefix, self)
    }

    /// The request a message carries, nil for any other message.
    static func decode(_ messageData: Data) -> TunnelRpcSessionRequest? {
        TunnelInPlaceMessageCoding.decode(prefix: prefix, messageData)
    }
}

/// The app hands the running tunnel the whole provider configuration of a
/// different device session (another sign-in's instance and credentials, or a
/// session the extension has logged out of), and the extension starts that
/// session inside the running process, over the old one, with its routes in
/// place (PacketTunnelProvider.restartSessionInPlace). Until 2026-12-16 the
/// app stopped the tunnel and installed the profile again, and the traffic
/// left in the clear until the new start applied its settings. The values are
/// the profile's own keys (by_jwt, network_space, instance_id and the rpc
/// session), all strings.
struct TunnelSessionRestartRequest: Equatable, Codable {
    var providerConfiguration: [String: String]

    enum CodingKeys: String, CodingKey {
        case providerConfiguration = "provider_configuration"
    }

    static let prefix = "tunnel-session-restart:"

    func encode() -> Data {
        TunnelInPlaceMessageCoding.encode(prefix: Self.prefix, self)
    }

    /// The request a message carries, nil for any other message.
    static func decode(_ messageData: Data) -> TunnelSessionRestartRequest? {
        TunnelInPlaceMessageCoding.decode(prefix: prefix, messageData)
    }
}

/// The app asks the running tunnel to hold the device's traffic for a connect
/// it has not made yet, or to let it go (owner 2026-12-18, "Fix all closable";
/// connect CODESTYLE.md, "Capture starts at Connect"). Sent while the tunnel
/// runs only to provide (iOS, Provide on), so it takes none of the traffic:
/// when the sdk's start gate reads a stale balance (held until it answers),
/// and at once for a connect the gate admits (held until the connect's
/// destination is in the device, so the capture does not wait on the sdk's
/// connect round trips). `hold` false releases it: the gate refused, or the
/// connect never came. The extension holds in place (TunnelConnectHold): its
/// routes and DNS stand-ins in, the packets dropped, with no destination.
struct TunnelConnectHoldRequest: Equatable, Codable {
    var hold: Bool

    static let prefix = "tunnel-connect-hold:"

    func encode() -> Data {
        TunnelInPlaceMessageCoding.encode(prefix: Self.prefix, self)
    }

    /// The request a message carries, nil for any other message.
    static func decode(_ messageData: Data) -> TunnelConnectHoldRequest? {
        TunnelInPlaceMessageCoding.decode(prefix: prefix, messageData)
    }
}

/// The extension's answer to a request.
enum TunnelInPlaceReply: String, Equatable {
    /// The connect hold is in place (TunnelConnectHoldRequest).
    case held = "tunnel-in-place:held"
    /// No connect hold is in place: it was released, or the device has its
    /// destination and holds by itself.
    case released = "tunnel-in-place:released"
    /// The reconnect was started inside the running tunnel.
    case reconnecting = "tunnel-in-place:reconnecting"
    /// The new rpc session is being served.
    case rekeyed = "tunnel-in-place:rekeyed"
    /// The new session started in place.
    case restarted = "tunnel-in-place:restarted"
    /// The extension has no running session to act on.
    case noSession = "tunnel-in-place:no-session"
    /// A start is in flight: nothing is changed under it.
    case busy = "tunnel-in-place:busy"
    /// The request was not for this tunnel (another instance), or the new
    /// session could not be served.
    case refused = "tunnel-in-place:refused"

    func encode() -> Data {
        Data(rawValue.utf8)
    }

    /// The reply a response carries. Nil for no response and for any other
    /// response, such as an older extension's echo of the request.
    static func decode(_ response: Data?) -> TunnelInPlaceReply? {
        guard let response, let text = String(data: response, encoding: .utf8) else {
            return nil
        }
        return TunnelInPlaceReply(rawValue: text)
    }
}

/// A prefix, then the request as JSON: the prefix keeps these apart from the
/// other provider messages, which are plain words or their own prefixes.
enum TunnelInPlaceMessageCoding {
    static func encode<T: Encodable>(prefix: String, _ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = (try? encoder.encode(value)) ?? Data("{}".utf8)
        return Data(prefix.utf8) + json
    }

    static func decode<T: Decodable>(prefix: String, _ messageData: Data) -> T? {
        let prefixData = Data(prefix.utf8)
        guard messageData.starts(with: prefixData) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: messageData.dropFirst(prefixData.count))
    }
}
