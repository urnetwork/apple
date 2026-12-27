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
        if isThis(device) {
            return String(localized: "This device")
        }
        return device.privateName.isEmpty
            ? String(localized: "Unknown device")
            : sidecarAddress(device.privateName)
    }

    static func isThis(_ device: BridgeScreen.Device) -> Bool { device.whoseId == thisDevice }

    /// Whose it is, unless its name says so, its address and what is on it; and
    /// on a line of their own the Go apps that run there, which are no rows.
    static func row(of device: BridgeScreen.Device) -> String? {
        let lines = [
            device.isTierOff ? sidecarText("model_tiers_enclave_off") : nil,
            KitRules.facts([
                isThis(device) && device.name.isEmpty ? nil : owner(device.whoseId),
                device.address.isEmpty ? nil : sidecarAddress(device.address),
                list(device.holds.map(hold), more: device.holdsMoreCount),
            ]),
            list(device.goApps.map { sidecarName($0) }, more: device.goAppsMoreCount)
                .map { sidecarText("bridge_go_apps", $0) },
        ].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// An enclave's state, else why the device can't be reached, else how much
    /// it offers.
    static func end(of device: BridgeScreen.Device) -> KitEnd {
        if let state = enclave(device.enclaveStateId) {
            return .goStatus(state.dot, state.words)
        }
        // one that couldn't be asked says nothing of itself
        return device.enclaveStateId.isEmpty
            ? .go(status(device.statusId) ?? device.offerCount.formatted()) : .go()
    }

    private static func hold(_ hold: BridgeScreen.Hold) -> String {
        if hold.kindId == SdkSidecarBridgeHoldEnclave {
            return sidecarText("bridge_enclave")
        }
        if hold.text.isEmpty {
            return sidecarText("bridge_harness")
        }
        return hold.kindId == SdkSidecarBridgeHoldName ? sidecarAddress(hold.text) : sidecarName(hold.text)
    }

    /// "Codex, Claude Code, 2 more", nil for none.
    private static func list(_ names: [String], more: Int) -> String? {
        let names = names + (0 < more ? [sidecarText("bridge_holds_more", more)] : [])
        return names.isEmpty ? nil : names.formatted(.list(type: .and, width: .narrow))
    }

    // MARK: an enclave

    /// Nil where it couldn't be asked.
    static func enclave(_ stateId: String) -> (dot: KitDot, words: String)? {
        switch stateId {
        case SdkSidecarBridgeEnclaveStarting: return (.working, sidecarText("cloud_state_starting"))
        case SdkSidecarBridgeEnclaveRunning: return (.good, sidecarText("bridge_enclave_running"))
        case SdkSidecarBridgeEnclaveStopping: return (.working, sidecarText("cloud_state_stopping"))
        case SdkSidecarBridgeEnclaveStopped: return (.idle, sidecarText("bridge_enclave_stopped"))
        case SdkSidecarBridgeEnclaveFailed: return (.failed, sidecarText("bridge_enclave_failed"))
        default: return nil
        }
    }

    /// The row that deletes it, nil for none. It waits for the person's own
    /// approval; one they denied is as if it had not been asked.
    static func deletion(of enclave: BridgeScreen.Enclave) -> (line: String?, isBusy: Bool)? {
        switch enclave.deleteStepId {
        case SdkSidecarBridgeStepWorking: return (sidecarText("bridge_enclave_delete_waits"), true)
        case SdkSidecarBridgeStepFailed: return (sidecarText("something_went_wrong"), false)
        default: return enclave.canDelete ? (nil, false) : nil
        }
    }

    /// What is asked before, and what is lost.
    static func deletionEffect(of enclave: BridgeScreen.Enclave) -> String {
        sidecarText(enclave.deleteLosesWork ? "bridge_enclave_delete_body_work" : "bridge_enclave_delete_body")
    }

    static func details(of enclave: BridgeScreen.Enclave) -> [KitFact] {
        [
            enclave.machine.isEmpty
                ? nil : KitFact(label: sidecarText("compute_launch_machine"), value: enclave.machine),
            enclave.sellerName.isEmpty ? nil : KitFact(
                label: sidecarText("bridge_enclave_seller"), value: sidecarName(enclave.sellerName),
                pill: ModelTierWords.pill(enclave.tierId)
            ),
            enclave.hourNanoUsd == 0 ? nil : KitFact(
                label: sidecarText("compute_launch_price"), value: ComputePlanWords.hour(enclave.hourNanoUsd)
            ),
        ].compactMap { $0 }
    }

    /// Whose machine it is, where the seller's name doesn't say it.
    static func holder(_ holderId: String) -> String? {
        holderId == "cathedral" ? sidecarText("compute_holder_cathedral") : nil
    }

    /// Why one tap wasn't enough, over the form that opened for it. Nil where
    /// the form says it by itself.
    static func why(_ whyFormId: String) -> String? {
        switch whyFormId {
        case SdkSidecarBridgeFormPrice: return sidecarText("bridge_enclave_price")
        case SdkSidecarBridgeFormDisclosure: return sidecarText("bridge_enclave_disclosure")
        case SdkSidecarBridgeFormNoMachine: return sidecarText("bridge_enclave_no_machine")
        case SdkSidecarBridgeFormBalance: return sidecarText("bridge_enclave_balance")
        case SdkSidecarBridgeFormTier: return sidecarText("bridge_enclave_tier")
        default: return nil
        }
    }

    // MARK: a harness

    static func name(of harness: BridgeScreen.Harness) -> String {
        harness.name.isEmpty ? sidecarText("bridge_harness") : sidecarName(harness.name)
    }

    /// What it works on, and how many sessions it has: always for the device's own,
    /// and for a connected one that has several.
    static func line(of harness: BridgeScreen.Harness) -> String? {
        let isCounted = harness.name.isEmpty || 1 < harness.sessionCount
        return KitRules.facts([
            harness.text.isEmpty ? nil : sidecarName(harness.text),
            isCounted ? BotHarnessWords.sessions(harness.sessionCount, statusId: harness.statusId) : nil,
        ])
    }

    /// The harness whose sessions are shown, nil once it is gone or has a single one.
    static func withSessions(_ key: String, of harnesses: [BridgeScreen.Harness]) -> BridgeScreen.Harness? {
        harnesses.first { $0.id == key && 1 < $0.sessions.count }
    }

    /// Nil where it isn't known.
    static func harness(_ statusId: String) -> (dot: KitDot, words: String)? {
        switch statusId {
        case SdkSidecarBridgeHarnessWaiting: return (.waiting, sidecarText("bot_agent_status_waiting"))
        case SdkSidecarHarnessReady: return (.good, sidecarText("bot_harnesses_ready"))
        case SdkSidecarHarnessWorking, SdkSidecarHarnessDenied, SdkSidecarHarnessNotAnswering, SdkSidecarHarnessStopped:
            return BotHarnessWords.state(statusId)
        default: return nil
        }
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
        case thisDevice: return String(localized: "This device")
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
