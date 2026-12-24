//
//  BridgeWords.swift
//  URnetwork
//
//  What the Bridge's pages say of a device, a port and an endpoint.
//

import Foundation
import URnetworkSdk

enum BridgeWords {
    static var unconfirmed: String {
        String(localized: "We couldn't confirm the change. This shows what's saved.")
    }

    static func name(of device: BridgeScreen.Device) -> String {
        if !device.name.isEmpty {
            return sidecarName(device.name)
        }
        if device.whoseId == thisDevice {
            return sidecarText("manage_devices_this_device")
        }
        return device.privateName.isEmpty
            ? String(localized: "Unknown device")
            : sidecarAddress(device.privateName)
    }

    /// Whose it is, unless its name says so, and its address.
    static func facts(of device: BridgeScreen.Device) -> String? {
        KitRules.facts([
            device.whoseId == thisDevice && device.name.isEmpty ? nil : owner(device.whoseId),
            device.address.isEmpty ? nil : sidecarAddress(device.address),
        ])
    }

    static func details(of device: BridgeScreen.Device) -> [KitFact] {
        facts([
            (String(localized: "Device"), owner(device.whoseId)),
            (sidecarText("burner_address_label"), address(device.address)),
            (String(localized: "Name"), address(device.privateName)),
            (sidecarText("bot_agent_status"), status(device.statusId)),
        ])
    }

    /// The address, else the name it is published under, else its port.
    static func name(of entry: BridgeScreen.Entry) -> String {
        sidecarAddress(
            [entry.address, entry.name, entry.privateName].first { !$0.isEmpty } ?? String(entry.port)
        )
    }

    static func kind(of entry: BridgeScreen.Entry) -> String? {
        let kind: String?
        switch entry.kindId {
        case "forward": kind = sidecarText("bridge_forward")
        case "map": kind = sidecarText("bridge_port_map")
        case "sock": kind = sidecarText("bridge_named_socket")
        case "tls", "ssh": kind = entry.kindId.uppercased()
        default: kind = nil
        }
        return KitRules.facts([kind, entry.protoId.isEmpty ? nil : entry.protoId.uppercased()])
    }

    static func details(of entry: BridgeScreen.Entry) -> [KitFact] {
        facts([
            (String(localized: "Device"), entry.deviceName.isEmpty ? nil : sidecarName(entry.deviceName)),
            (sidecarText("bot_agent_status"), badge(entry.badgeId)),
            (
                sidecarText("bridge_service"),
                KitRules.facts([kind(of: entry), entry.description.isEmpty ? nil : entry.description])
            ),
            (String(localized: "Name"), address(entry.privateName)),
            (sidecarText("bridge_destination"), address(entry.destination)),
            (String(localized: "Expires"), entry.until.map { sidecarWhen($0) }),
            (String(localized: "Rules"), address(entry.rule)),
        ])
    }

    static func name(of port: BridgeScreen.Local.Port) -> String {
        sidecarAddress([port.protoId.uppercased(), String(port.port)].filter { !$0.isEmpty }.joined(separator: " "))
    }

    static func section(_ id: String) -> String {
        switch id {
        case SdkSidecarBridgeSectionPublic: return sidecarText("bridge_section_public")
        case SdkSidecarBridgeSectionServices: return sidecarText("bridge_section_services")
        case SdkSidecarBridgeSectionForwards: return sidecarText("bridge_section_forwards")
        case SdkSidecarBridgeSectionRoutes: return sidecarText("bridge_section_routes")
        default: return ""
        }
    }

    static func filter(_ id: String) -> String {
        id == SdkSidecarBridgeFilterBlocked ? String(localized: "Blocked") : section(id)
    }

    static func status(_ id: String) -> String? {
        switch id {
        case SdkSidecarBridgeStatusSuspended: return sidecarText("bridge_device_suspended")
        case SdkSidecarBridgeStatusOffline: return String(localized: "Offline")
        case SdkSidecarBridgeStatusWaiting: return String(localized: "Waiting")
        case SdkSidecarBridgeStatusUnavailable: return sidecarText("bridge_list_unavailable")
        case SdkSidecarBridgeStatusNoAddress: return String(localized: "No address")
        case SdkSidecarBridgeStatusNotFromHere: return String(localized: "Not from here")
        default: return nil
        }
    }

    static func badge(_ id: String) -> String? {
        switch id {
        case "listed": return sidecarText("bridge_listed")
        case "reachable": return sidecarText("bridge_reachable")
        case "blocked": return String(localized: "Blocked")
        case "shared_port": return String(localized: "Shared port")
        case "not_from_here": return String(localized: "Not from here")
        case "no_address": return String(localized: "No address")
        case "offline": return String(localized: "Offline")
        default: return nil
        }
    }

    private static let thisDevice = "this_device"

    private static func owner(_ whoseId: String) -> String? {
        switch whoseId {
        case thisDevice: return sidecarText("manage_devices_this_device")
        case "own": return sidecarText("bridge_own_device")
        case "member": return sidecarText("bridge_member_device")
        case "tagged": return sidecarText("bridge_tagged_device")
        default: return nil
        }
    }

    private static func address(_ text: String) -> String? {
        text.isEmpty ? nil : sidecarAddress(text)
    }

    private static func facts(_ facts: [(label: String, value: String?)]) -> [KitFact] {
        facts.compactMap { fact in fact.value.map { KitFact(label: fact.label, value: $0) } }
    }
}
