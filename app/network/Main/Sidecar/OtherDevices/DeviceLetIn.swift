//
//  DeviceLetIn.swift
//  URnetwork
//
//  What let a device into the network, as the network's own log says it.
//

import Foundation
import URnetworkSdk

struct DeviceLetIn: Equatable {
    /// an SdkSidecarLetIn*
    let wayId: String
    /// other people's words: who let it in or made the key, what the Team calls
    /// the key, and the role that its devices take. "" where not known
    var person = ""
    var keyName = ""
    var role = ""
    /// the key can still let devices in
    var isKeyStanding = false
}

extension DeviceLetIn {
    init(_ letIn: SdkSidecarDeviceLetIn) {
        self.init(
            wayId: letIn.wayId, person: letIn.person, keyName: letIn.keyName, role: letIn.role,
            isKeyStanding: letIn.keyStands
        )
    }

    /// Nil for a way that this build doesn't know.
    var words: String? {
        switch wayId {
        case SdkSidecarLetInFirst: return sidecarText("device_let_in_first")
        case SdkSidecarLetInOwn: return sidecarText("device_let_in_own")
        case SdkSidecarLetInPerson: return sidecarText("device_let_in_person", TeamWords.person(person))
        case SdkSidecarLetInKey:
            return [
                sidecarText(
                    "device_let_in_key",
                    keyName.isEmpty ? sidecarText("team_key_unnamed") : sidecarName(keyName), TeamWords.person(person)
                ),
                role.isEmpty ? nil : sidecarText("device_let_in_role", sidecarName(role)),
                isKeyStanding ? sidecarText("device_let_in_key_stands") : nil,
            ].compactMap { $0 }.joined(separator: "\n")
        default: return nil
        }
    }
}
