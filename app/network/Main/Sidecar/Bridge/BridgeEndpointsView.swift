//
//  BridgeEndpointsView.swift
//  URnetwork
//
//  What a device offers (DESIGN-UI BR2), or everyone (BR3), by kind; and for
//  this device what it tells the others. An enclave has its state, Stop and
//  its deletion there, and the harnesses on a device open in the Bot.
//

import SwiftUI
import URnetworkSdk

struct BridgeEndpointsPage: View {
    @EnvironmentObject private var fields: SidecarFields

    let screen: BridgeScreen
    let controller: BridgeController?
    let onHarness: (BridgeScreen.Harness) -> Void
    /// shares the device of that key with another network
    let onShare: (_ deviceId: String) -> Void
    /// the public names of that computer's ports
    let onPublicNames: (_ deviceId: String) -> Void
    /// a message to Support, which the person writes and sends
    let onSupport: () -> Void

    private var isEveryone: Bool { screen.endpointsDeviceId.isEmpty }

    var body: some View {
        let words = BridgeReads.list
        KitWindowList(
            rows: screen.endpoints,
            newest: .first,
            failed: words.failed,
            group: { BridgeWords.section($0.sectionId) },
            onOlder: { controller?.loadMoreEndpoints() },
            onNewer: { controller?.loadEarlierEndpoints() },
            onAtNewest: { controller?.setAtStart(endpoints: $0) }
        ) { entry in
            KitRow(
                title: BridgeWords.name(of: entry),
                supporting: KitRules.facts([
                    isEveryone && !entry.deviceName.isEmpty ? sidecarName(entry.deviceName) : nil,
                    BridgeWords.badge(entry.badgeId),
                    BridgeWords.kind(of: entry),
                    entry.description.isEmpty ? nil : entry.description,
                ]),
                // what a person comes for; the page has the rest
                end: entry.canCopy
                    ? .act(KitAction(label: String(localized: "Copy"), isEnabled: !screen.isUsing) {
                        controller?.copy(entry)
                    })
                    : .go(),
                isWhole: true,
                action: { controller?.open(entry) }
            )
        } head: {
            if screen.hasEndpointSearch {
                KitSection {
                    KitSearch(text: query, label: sidecarText("bridge_search_endpoints"))
                }
            }
            if isEveryone, 1 < screen.filters.count {
                KitSection {
                    KitFilters(
                        options: filters,
                        selected: [screen.filterId],
                        onToggle: { controller?.openEveryone(filterId: $0 == screen.filterId ? "" : $0) }
                    )
                }
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 6, onRetry: { controller?.refresh() }) {
                if let device = screen.device {
                    KitSection(note: device.updatedAt.map { at in
                        let when = sidecarWhen(at)
                        return String(localized: "Updated \(when)")
                    }) {
                        KitGroup { KitFacts(facts: BridgeWords.details(of: device)) }
                    }
                }
                if let enclave = screen.enclave {
                    if enclave.isHeld {
                        // why there is a hold nobody is told, so the app doesn't guess
                        KitSection {
                            KitMessage(
                                text: sidecarText("compute_hold"),
                                action: KitAction(label: sidecarText("storage_move_support"), run: onSupport),
                                isInCard: true
                            )
                        }
                    }
                    BridgeEnclaveSection(
                        enclave: enclave,
                        internet: controller?.internet,
                        providerKeys: controller?.providerKeys,
                        onStop: { controller?.stop(enclave) },
                        onDelete: { controller?.deletion.ask(enclave) }
                    )
                }
                BridgeHarnessesSection(harnesses: screen.harnesses, onOpen: onHarness)
                if let device = screen.device {
                    KitSection {
                        KitGroup {
                            if device.publishNameId == SdkSidecarBridgePublishNameCan {
                                KitRow(title: sidecarText("publish_name_title"), end: .go(), isWhole: true) {
                                    onPublicNames(device.id)
                                }
                            } else if device.publishNameId == SdkSidecarBridgePublishNameEnclave {
                                KitRow(
                                    title: sidecarText("publish_name_title"),
                                    supporting: sidecarText("publish_name_enclave_stopped"),
                                    isEnabled: false,
                                    isWhole: true
                                )
                            }
                            KitRow(title: sidecarText("netshare_share_this"), end: .go(), isWhole: true) {
                                onShare(device.id)
                            }
                        }
                    }
                }
                if let local = screen.local {
                    BridgeLocalSections(local: local, controller: controller)
                }
                KitPageNote(screen.device?.isTruncated == true ? sidecarText("bridge_list_truncated") : nil)
                KitPageNote(screen.isEndpointsEmpty ? sidecarText(isNarrowed ? "bridge_no_matching" : "bridge_no_endpoints") : nil)
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: screen.device.map { BridgeWords.name(of: $0) } ?? sidecarText("bridge_endpoints"))
    }

    private var isNarrowed: Bool { !screen.filterId.isEmpty || !screen.query.isEmpty }

    private var query: Binding<String> {
        let typed = fields.binding("search", "")
        return Binding(
            get: { typed.wrappedValue },
            set: { query in
                typed.wrappedValue = query
                controller?.searchEndpoints(query)
            }
        )
    }

    private var filters: [KitOption<String>] {
        [KitOption(id: "", label: sidecarText("burner_all"))] + screen.filters.map {
            KitOption(id: $0.id, label: KitRules.facts([BridgeWords.filter($0.id), $0.count.formatted()]) ?? "")
        }
    }
}

/// Whether the others see this device, and the ports it keeps to itself.
private struct BridgeLocalSections: View {
    let local: BridgeScreen.Local
    let controller: BridgeController?

    var body: some View {
        if local.isUnconfirmed {
            KitSection {
                KitAttention(
                    title: sidecarText("bridge_confirm_ports"),
                    message: KitRules.facts(local.ports.filter { !$0.isHidden }.map { BridgeWords.name(of: $0) }),
                    actions: [
                        KitAction(label: sidecarText("bridge_confirm"), isEnabled: controller != nil) {
                            controller?.confirmPorts()
                        },
                    ]
                )
            }
        }
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("bridge_visible"),
                    supporting: sidecarText("bridge_all_endpoints"),
                    end: .toggle(isOn: !local.isHidden) { controller?.setDevice(isHidden: !$0) },
                    isEnabled: controller != nil,
                    isWhole: true
                )
                if !local.isHidden {
                    ForEach(local.ports.filter(\.isHidden)) { port in
                        KitRow(
                            title: BridgeWords.name(of: port),
                            supporting: port.label.isEmpty ? port.description : port.label,
                            end: .act(KitAction(label: sidecarText("burner_category_show")) {
                                controller?.set(port, isHidden: false)
                            }),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}
