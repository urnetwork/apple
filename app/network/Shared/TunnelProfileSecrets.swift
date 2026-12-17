// SPDX-License-Identifier: MPL-2.0
//
//  TunnelProfileSecrets.swift
//  URnetwork
//
//  The tunnel's secrets, kept out of its VPN profile (owner, 2026-12-17).
//  macOS keeps every VPN profile, providerConfiguration included, in
//  /Library/Preferences/com.apple.networkextension.plist, which every local
//  user can read (0644). Until 2026-12-17 the profile carried the sign-in
//  token (by_jwt), the private key of the rpc server the extension presents
//  (rpc_server_pem), on macOS the identity the app's provider presents
//  (client_identity, with its keys), and the network space (network_space),
//  whose values carry the user's private extender secret, VLESS id and
//  connection region and an environment's secret. They are kept in the
//  keychain now. The profile carries only values that grant nothing: the
//  instance, the rpc listen address, the rpc client's certificate (public),
//  digests of the rpc server pem and the network space the app tells its
//  sessions apart by, the account the controls record intents for, and
//  (direct download) the intent.
//
//  Where the secrets are kept:
//  - iOS and the App Store Mac app, whose tunnel is an app extension run as
//    the user: one item per instance in the data protection keychain, in the
//    access group only the app and its extension have
//    (URSharedKeychainAccessGroup), on this device only, readable after the
//    first unlock. The app saves it before it saves the profile, and the
//    extension reads it at each start (TunnelProfileSecretStore, one in each).
//  - the direct-download Mac app, whose tunnel is a system extension run as
//    root: root cannot read the user's keychain, and the root boundary keeps
//    the system extension off everything the user owns. The app hands the
//    secrets over NetworkExtension, which keeps nothing: in the start options
//    (startOptions) and in the in-place session restart. The system extension
//    keeps them in the System keychain, which only root can write, as items
//    whose access list trusts only the system extension that made them, for
//    the starts the system makes without the app (VPN On Demand, the System
//    Settings toggle).
//
//  A profile saved by an earlier build still carries the secrets: the
//  extension starts from them as before (the system extension keeps them),
//  and the app takes them out of every installed profile once it has kept
//  them (VPNManager.removeProfileSecrets).
//
//  Compiled into the app and both packet tunnel targets (listed explicitly in
//  the extensions' sources phases). No SDK and no Security import, on
//  purpose: the stores call the keychain.
//

import Foundation
import CryptoKit

struct TunnelProfileSecrets: Codable, Equatable {
    /// The provider configuration keys of the secrets, as a start reads them.
    static let byJwtKey = "by_jwt"
    static let rpcServerPemKey = "rpc_server_pem"
    static let clientIdentityKey = "client_identity"
    static let networkSpaceKey = "network_space"
    static let keys = [byJwtKey, rpcServerPemKey, clientIdentityKey, networkSpaceKey]
    /// The profile's digests of the rpc server pem and the network space,
    /// which the app compares sessions by (VPNTunnelConfigurationIdentity)
    /// without the values themselves.
    static let rpcServerPemSha256Key = "rpc_server_pem_sha256"
    static let networkSpaceSha256Key = "network_space_sha256"
    /// The start option the direct-download app hands the secrets over in.
    static let startOptionKey = "tunnel_profile_secrets"
    /// The keychain items' service, in both stores.
    static let keychainService = "network.ur.tunnel-profile-secrets"

    static let currentVersion = 1

    let version: Int
    let instanceId: String
    var byJwt: String
    var rpcServerPem: String
    var clientIdentityJson: String?
    var networkSpaceJson: String

    init(
        instanceId: String,
        byJwt: String,
        rpcServerPem: String,
        clientIdentityJson: String?,
        networkSpaceJson: String,
        version: Int = currentVersion
    ) {
        self.version = version
        self.instanceId = instanceId
        self.byJwt = byJwt
        self.rpcServerPem = rpcServerPem
        self.clientIdentityJson = clientIdentityJson.flatMap { $0.isEmpty ? nil : $0 }
        self.networkSpaceJson = networkSpaceJson
    }

    var isComplete: Bool {
        version == Self.currentVersion && !instanceId.isEmpty && !byJwt.isEmpty &&
            !rpcServerPem.isEmpty && !networkSpaceJson.isEmpty
    }

    var rpcServerPemSha256: String {
        Self.sha256(rpcServerPem)
    }

    var networkSpaceSha256: String {
        Self.sha256(networkSpaceJson)
    }

    /// The configuration a start reads: `configuration` with these secrets
    /// where it carries none of its own.
    func startConfiguration(_ configuration: [String: Any]) -> [String: Any] {
        var start = configuration
        if start[Self.byJwtKey] == nil {
            start[Self.byJwtKey] = byJwt
        }
        if start[Self.rpcServerPemKey] == nil {
            start[Self.rpcServerPemKey] = rpcServerPem
        }
        if start[Self.clientIdentityKey] == nil, let clientIdentityJson {
            start[Self.clientIdentityKey] = clientIdentityJson
        }
        if start[Self.networkSpaceKey] == nil {
            start[Self.networkSpaceKey] = networkSpaceJson
        }
        return start
    }

    /// The secrets `configuration` carries (a profile of an earlier build, or
    /// an in-place session restart's), nil when the instance, the sign-in
    /// token, the rpc server pem or the network space is missing.
    static func from(configuration: [String: Any]) -> TunnelProfileSecrets? {
        guard let instanceId = configuration["instance_id"] as? String,
              let byJwt = configuration[byJwtKey] as? String,
              let rpcServerPem = configuration[rpcServerPemKey] as? String,
              let networkSpaceJson = configuration[networkSpaceKey] as? String else {
            return nil
        }
        let secrets = TunnelProfileSecrets(
            instanceId: instanceId,
            byJwt: byJwt,
            rpcServerPem: rpcServerPem,
            clientIdentityJson: configuration[clientIdentityKey] as? String,
            networkSpaceJson: networkSpaceJson
        )
        return secrets.isComplete ? secrets : nil
    }

    /// Whether `configuration` carries any secret.
    static func carriesSecrets(_ configuration: [String: Any]) -> Bool {
        keys.contains { configuration[$0] != nil }
    }

    /// `configuration` as a profile carries it: no secret, and the digests of
    /// the rpc server pem and the network space it had.
    static func profileConfiguration(_ configuration: [String: Any]) -> [String: Any] {
        var profile = configuration
        if let rpcServerPem = configuration[rpcServerPemKey] as? String, !rpcServerPem.isEmpty {
            profile[rpcServerPemSha256Key] = sha256(rpcServerPem)
        }
        if let networkSpaceJson = configuration[networkSpaceKey] as? String, !networkSpaceJson.isEmpty {
            profile[networkSpaceSha256Key] = sha256(networkSpaceJson)
        }
        for key in keys {
            profile.removeValue(forKey: key)
        }
        return profile
    }

    /// A profile's rpc server digest: its own, or that of the pem a profile
    /// of an earlier build carries.
    static func rpcServerPemSha256(profile configuration: [String: Any]) -> String? {
        if let digest = configuration[rpcServerPemSha256Key] as? String, !digest.isEmpty {
            return digest
        }
        if let rpcServerPem = configuration[rpcServerPemKey] as? String, !rpcServerPem.isEmpty {
            return sha256(rpcServerPem)
        }
        return nil
    }

    /// A profile's network space digest: its own, or that of the network
    /// space a profile of an earlier build carries.
    static func networkSpaceSha256(profile configuration: [String: Any]) -> String? {
        if let digest = configuration[networkSpaceSha256Key] as? String, !digest.isEmpty {
            return digest
        }
        if let networkSpaceJson = configuration[networkSpaceKey] as? String, !networkSpaceJson.isEmpty {
            return sha256(networkSpaceJson)
        }
        return nil
    }

    static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map {
            String(format: "%02x", $0)
        }.joined()
    }

    /// The keychain item of `instanceId`, in both stores: by digest, so the
    /// item's name says nothing either.
    static func keychainAccount(instanceId: String) -> String {
        "v1-" + sha256(instanceId)
    }

    func encode() -> Data? {
        guard isComplete else { return nil }
        return try? JSONEncoder().encode(self)
    }

    /// Complete secrets of the current version, else nil.
    static func decode(_ data: Data) -> TunnelProfileSecrets? {
        guard let secrets = try? JSONDecoder().decode(TunnelProfileSecrets.self, from: data),
              secrets.isComplete else {
            return nil
        }
        return secrets
    }

    // MARK: the direct-download handover

    /// The start options that hand these secrets to the system extension.
    func startOptions() -> [String: NSObject] {
        guard let data = encode() else { return [:] }
        return [Self.startOptionKey: String(decoding: data, as: UTF8.self) as NSString]
    }

    /// The secrets the app handed over in `options`, for `instanceId` only.
    static func from(startOptions options: [String: NSObject]?, instanceId: String) -> TunnelProfileSecrets? {
        guard let json = options?[startOptionKey] as? String,
              let secrets = decode(Data(json.utf8)),
              secrets.instanceId == instanceId else {
            return nil
        }
        return secrets
    }
}

/// A session's provider configuration, split for the profile.
struct TunnelProviderConfiguration {
    /// What the profile carries: nothing secret.
    let profile: [String: Any]
    /// What the keychain keeps.
    let secrets: TunnelProfileSecrets

    /// What a start reads, for the in-place session restart, which hands it
    /// over without saving it.
    var start: [String: Any] {
        secrets.startConfiguration(profile)
    }
}
