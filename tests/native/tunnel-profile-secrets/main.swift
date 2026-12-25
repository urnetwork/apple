// SPDX-License-Identifier: MPL-2.0
//
// Driver of test-tunnel-profile-secrets_test.go: the production split of a
// tunnel's provider configuration (TunnelProfileSecrets.swift) and the
// profile's owner (TunnelIntentStore.swift), on synthetic values only. The
// profile is serialized as a property list, as macOS writes it to the file
// every local user can read, and no secret may appear in it.

import Foundation

var checks = 0
var failures: [String] = []

func expect(_ condition: Bool, _ what: String) {
    checks += 1
    if !condition {
        failures.append(what)
    }
}

func finish(_ scenario: String) -> Never {
    if failures.isEmpty {
        print("tunnel profile secrets, \(scenario): \(checks) checks passed")
        exit(0)
    }
    print("tunnel profile secrets, \(scenario): failed: \(failures.joined(separator: "; "))")
    exit(1)
}

// synthetic, test-only values
let instanceId = "6d3a1c52-0f1e-4c3b-9a7d-2b8e4f1c0a11"
let otherInstanceId = "0b9e7d6c-5a4f-4e3d-8c2b-1a0f9e8d7c6b"
// a space with the values a user sets: a private extender and an environment
let networkSpaceJson = #"{"key":{"host_name":"api.example","env_name":""},"values":{"env_secret":"c3ludGhldGljLWVudi1zZWNyZXQ","net_extender":{"ip":"192.0.2.10","secret":"c3ludGhldGljLWV4dGVuZGVyLXNlY3JldA"}}}"#

func base64Url(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

let byJwt: String = {
    let claims: [String: Any] = [
        "client_id": "3f2e1d0c-9b8a-4776-8554-433221100fed",
        "network_id": "1a2b3c4d-5e6f-4a1b-8c2d-3e4f5a6b7c8d",
        "user_id": "9f8e7d6c-5b4a-4c3d-9e2f-1a0b9c8d7e6f",
        "iat": 1_700_000_000,
        "exp": 1_900_000_000,
    ]
    let payload = try! JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys])
    return "eyJhbGciOiJub25lIn0." + base64Url(payload) + ".c3ludGhldGljLXNpZ25hdHVyZQ"
}()
let rpcServerPem = "-----BEGIN CERTIFICATE-----\nc3ludGhldGljLXNlcnZlci1jZXJ0\n-----END CERTIFICATE-----\n-----BEGIN PRIVATE KEY-----\nc3ludGhldGljLXNlcnZlci1rZXktbWF0ZXJpYWw\n-----END PRIVATE KEY-----\n"
let rpcClientCertPem = "-----BEGIN CERTIFICATE-----\nc3ludGhldGljLWNsaWVudC1jZXJ0\n-----END CERTIFICATE-----\n"
let clientIdentityJson = #"{"key_material":"c3ludGhldGljLWlkZW50aXR5LWtleQ"}"#

/// A provider configuration as builds before 2026-12-17 saved it in the
/// profile, all of it.
let legacyConfiguration: [String: Any] = [
    "by_jwt": byJwt,
    "rpc_server_pem": rpcServerPem,
    "rpc_client_pem": rpcClientCertPem,
    "rpc_listen_hostport": "127.0.0.1:12001",
    "network_space": networkSpaceJson,
    "instance_id": instanceId,
    "client_identity": clientIdentityJson,
]

let secretValues = [byJwt, rpcServerPem, clientIdentityJson, networkSpaceJson,
                    "c3ludGhldGljLXNlcnZlci1rZXktbWF0ZXJpYWw", "c3ludGhldGljLWlkZW50aXR5LWtleQ",
                    "c3ludGhldGljLWVudi1zZWNyZXQ", "c3ludGhldGljLWV4dGVuZGVyLXNlY3JldA"]

/// The bytes macOS would write for `configuration`.
func plistText(_ configuration: [String: Any]) -> String {
    let data = try! PropertyListSerialization.data(fromPropertyList: configuration, format: .xml, options: 0)
    return String(decoding: data, as: UTF8.self)
}

func noSecretIn(_ configuration: [String: Any]) -> Bool {
    let text = plistText(configuration)
    return !TunnelProfileSecrets.keys.contains { configuration[$0] != nil } &&
        !secretValues.contains { text.contains($0) }
}

func sameStrings(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
    lhs.compactMapValues { $0 as? String } == rhs.compactMapValues { $0 as? String } && lhs.count == rhs.count
}

let scenario = CommandLine.arguments.dropFirst().first ?? ""
switch scenario {
case "profile":
    // what the app saves now: the split of the session's configuration
    guard let secrets = TunnelProfileSecrets.from(configuration: legacyConfiguration) else {
        expect(false, "the full configuration's secrets")
        finish(scenario)
    }
    let profile = TunnelProfileSecrets.profileConfiguration(legacyConfiguration)
    let split = TunnelProviderConfiguration(profile: profile, secrets: secrets)
    expect(noSecretIn(split.profile), "the profile carries no secret, by key or by value")
    expect(!TunnelProfileSecrets.carriesSecrets(split.profile), "the profile reads as carrying none")
    expect(TunnelProfileSecrets.carriesSecrets(legacyConfiguration), "an earlier build's profile reads as carrying them")
    for key in ["rpc_client_pem", "rpc_listen_hostport", "instance_id"] {
        expect(split.profile[key] as? String == legacyConfiguration[key] as? String, "the profile keeps \(key)")
    }
    expect(split.profile[TunnelProfileSecrets.rpcServerPemSha256Key] as? String == TunnelProfileSecrets.sha256(rpcServerPem),
           "the profile carries the server pem's digest")
    expect(TunnelProfileSecrets.rpcServerPemSha256(profile: split.profile) == TunnelProfileSecrets.rpcServerPemSha256(profile: legacyConfiguration),
           "a profile and an earlier build's tell the same session apart alike")
    expect(split.profile[TunnelProfileSecrets.networkSpaceSha256Key] as? String == TunnelProfileSecrets.sha256(networkSpaceJson),
           "the profile carries the network space's digest")
    expect(TunnelProfileSecrets.networkSpaceSha256(profile: split.profile) == TunnelProfileSecrets.networkSpaceSha256(profile: legacyConfiguration),
           "and tells network spaces apart as an earlier build's does")
    // what a start reads: the profile with the secrets kept out of it
    var expectedStart = legacyConfiguration
    expectedStart[TunnelProfileSecrets.rpcServerPemSha256Key] = TunnelProfileSecrets.sha256(rpcServerPem)
    expectedStart[TunnelProfileSecrets.networkSpaceSha256Key] = TunnelProfileSecrets.sha256(networkSpaceJson)
    expect(sameStrings(split.start, expectedStart), "a start reads every value it read before")
    expect(split.secrets.clientIdentityJson == clientIdentityJson, "the provider's identity is kept with the secrets")
    finish(scenario)

case "store":
    // the keychain item's bytes and the direct-download handover
    let secrets = TunnelProfileSecrets(instanceId: instanceId, byJwt: byJwt, rpcServerPem: rpcServerPem,
                                       clientIdentityJson: nil, networkSpaceJson: networkSpaceJson)
    guard let data = secrets.encode() else {
        expect(false, "complete secrets encode")
        finish(scenario)
    }
    expect(TunnelProfileSecrets.decode(data) == secrets, "the item decodes to the secrets")
    let incomplete = TunnelProfileSecrets(instanceId: instanceId, byJwt: "", rpcServerPem: rpcServerPem,
                                          clientIdentityJson: nil, networkSpaceJson: networkSpaceJson)
    expect(incomplete.encode() == nil, "no item without a sign-in token")
    let future = TunnelProfileSecrets(instanceId: instanceId, byJwt: byJwt, rpcServerPem: rpcServerPem,
                                      clientIdentityJson: nil, networkSpaceJson: networkSpaceJson, version: 2)
    expect(TunnelProfileSecrets.decode(try! JSONEncoder().encode(future)) == nil, "an item of another version is not read")
    let options = secrets.startOptions()
    expect(TunnelProfileSecrets.from(startOptions: options, instanceId: instanceId) == secrets, "the start options hand the secrets over")
    expect(TunnelProfileSecrets.from(startOptions: options, instanceId: otherInstanceId) == nil, "not to another instance's start")
    expect(TunnelProfileSecrets.from(startOptions: nil, instanceId: instanceId) == nil, "a start without the app hands none")
    expect(TunnelProfileSecrets.keychainAccount(instanceId: instanceId) != TunnelProfileSecrets.keychainAccount(instanceId: otherInstanceId),
           "one item per instance")
    expect(!TunnelProfileSecrets.keychainAccount(instanceId: instanceId).contains(instanceId), "the item's name is a digest")
    // an incomplete profile of an earlier build has nothing a start could use
    var noToken = legacyConfiguration
    noToken.removeValue(forKey: "by_jwt")
    expect(TunnelProfileSecrets.from(configuration: noToken) == nil, "no secrets without the token")
    expect(noSecretIn(TunnelProfileSecrets.profileConfiguration(noToken)), "and they still leave its profile")
    finish(scenario)

case "owner":
    // the controls record intents for the profile's account without its token
    let profile: [String: Any] = {
        var profile = TunnelProfileSecrets.profileConfiguration(legacyConfiguration)
        if let owner = TunnelIntentOwner.make(instanceId: instanceId, clientJwt: byJwt, networkSpaceJson: networkSpaceJson),
           let entry = owner.providerConfigurationEntry() {
            profile[TunnelIntentOwner.providerConfigurationKey] = entry
        }
        return profile
    }()
    let legacyOwner = TunnelIntentOwner.fromProviderConfiguration(legacyConfiguration)
    expect(legacyOwner != nil, "an earlier build's profile has an owner")
    expect(TunnelIntentOwner.fromProviderConfiguration(profile) == legacyOwner, "the profile has the same owner")
    expect(noSecretIn(profile), "the owner entry carries no secret")
    expect(TunnelIntentOwner.fromProviderConfiguration(TunnelProfileSecrets.profileConfiguration(legacyConfiguration)) == nil,
           "a profile with neither has none")
    finish(scenario)

default:
    print("tunnel profile secrets: unknown scenario \(scenario)")
    exit(2)
}
