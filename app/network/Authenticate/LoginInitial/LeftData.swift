//
//  LeftData.swift
//  URnetwork
//
//  "Erase this device's data" (owner decision 1471): what earlier sign-ins left
//  on this device, for whoever has it while nobody is signed in. A quiet button
//  under the sign-in, only where something is left, which names nobody. The
//  question has a row for each network, and the person can leave one out. The
//  same as on Android (LeftData.kt).
//

import SwiftUI
import URnetworkSdk

/// What is left here, and how far its erase is
/// (sidecar_left_data_view_controller.go).
struct LeftDataScreen: SidecarScreenValue, Equatable {

    /// One network that something is left of.
    struct Network: Identifiable, Equatable {
        /// what the erase takes for it
        let id: String
        /// both "" for data that can't be read
        var networkId = ""
        var name = ""
        /// this device is still in it, as far as its data says
        var isEnrolled = false
        var byteCount: Int64 = 0
        var lastUsedAt: Date?
        /// it goes with the red button
        var isChosen = true

        /// Two networks can have one name, so the id's first characters tell them
        /// apart.
        var title: String {
            if networkId.isEmpty, name.isEmpty { return sidecarText("left_data_unknown") }
            if name.isEmpty { return sidecarAddress(networkId) }
            return KitRules.facts([sidecarName(name), networkId.isEmpty ? nil : sidecarAddress(String(networkId.prefix(8)))])
                ?? sidecarName(name)
        }

        /// When it was used last and what it takes, each only where that is known.
        var facts: String? {
            let day = lastUsedAt.map { $0.formatted(date: .abbreviated, time: .omitted) }
            return KitRules.facts([
                day.map { String(localized: "Last used \($0)") },
                byteCount <= 0 ? nil : sidecarSize(byteCount),
            ])
        }
    }

    var version: Int64 = 0
    /// an SdkSidecarLeftData* state
    var stateId = SdkSidecarLeftDataNone
    var networks: [Network] = []
    var canChoose = false
    var canErase = false
    /// once it is erased: the networks that nothing stays of, and whether that
    /// is all there was
    var erasedNetworkIds: [String] = []
    var isAllErased = false

    /// The question, or what came of it, is on the screen.
    var isOpen: Bool { canChoose || isErasing || isErased }
    var isErasing: Bool { stateId == SdkSidecarLeftDataErasing }
    var isErased: Bool { stateId == SdkSidecarLeftDataErased }
    var hasFailed: Bool { stateId == SdkSidecarLeftDataFailed }
    /// a Mac: an ur that the app didn't start has the data, so it isn't the
    /// app's to erase, and ur logout is the way out
    var isUrs: Bool { stateId == SdkSidecarLeftDataOffersUrLogout }
    var hasButton: Bool { stateId == SdkSidecarLeftDataOffer || isUrs || isOpen }

    /// On a Mac the erase signs the ur of the terminal out too.
    var signsUrOut: Bool {
        #if os(macOS)
        return networks.contains { $0.isChosen && $0.isEnrolled }
        #else
        return false
        #endif
    }
}

/// Only the person's press on the red button erases: no link, notice or agent
/// leads here.
final class LeftDataController: SidecarScreenController {
    private let left: SdkSidecarLeftDataViewController

    init(_ left: SdkSidecarLeftDataViewController) {
        self.left = left
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = left.add(LeftDataChanges(changed))
        return { sub?.close() }
    }

    func start() { left.start() }
    func stop() { left.stop() }
    func close() { left.close() }

    func read(after held: LeftDataScreen?) -> LeftDataScreen? {
        guard let snapshot = left.getSnapshot() else { return nil }
        return LeftDataScreen(
            version: snapshot.version,
            stateId: snapshot.stateId,
            networks: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                .init(
                    id: $0.id_, networkId: $0.networkId, name: $0.networkName, isEnrolled: $0.enrolled,
                    byteCount: $0.byteCount, lastUsedAt: sidecarDate(millis: $0.lastUsedAtMillis), isChosen: $0.chosen
                )
            },
            canChoose: snapshot.canChoose,
            canErase: snapshot.canErase,
            erasedNetworkIds: snapshot.erasedNetworkIds.map(sidecarStrings) ?? [],
            isAllErased: snapshot.erasedAll
        )
    }

    // MARK: what the person does. Each returns at once

    func ask() { left.ask() }
    func choose(_ network: LeftDataScreen.Network, isOn: Bool) { left.choose(network.id, chosen: isOn) }
    func erase() { left.erase() }
    func dismiss() { left.dismiss() }
}

/// The controller's listener, on an sdk thread.
private final class LeftDataChanges: NSObject, SdkSidecarLeftDataListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func leftDataChanged() {
        changed()
    }
}

/// The button, with its question.
struct LeftDataErase: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deviceManager: DeviceManager
    @StateObject private var holder = SidecarScreenHolder<() -> LeftDataController?, LeftDataController> { $0() }
    @State private var isNamingUr = false

    var body: some View {
        VStack(spacing: 0) {
            if let screen = holder.screen, screen.hasButton {
                KitButton(
                    action: KitAction(label: sidecarText("left_data_erase")) {
                        if screen.isUrs { isNamingUr = true } else { holder.controller?.ask() }
                    },
                    weight: .text
                )
                .padding(.top, KitSpace.xl)
                .sheetOffTheFold(isPresented: $isNamingUr) {
                    LeftDataOfUr { isNamingUr = false }
                        .environmentObject(ThemeManager.sheet)
                }
            }
        }
        .onAppear { follow(deviceManager.networkSpace) }
        .onReceive(deviceManager.$networkSpace) { follow($0) }
        // the device has something of a sidecar only since now
        .kitOnChange(of: host.state) { _ in follow(deviceManager.networkSpace) }
        .onDisappear { holder.setShown(false) }
        .kitOnChange(of: holder.screen?.isErased) { isErased in
            if isErased == true, let screen = holder.screen {
                LeftBehind.forget(networkIds: screen.erasedNetworkIds, isAll: screen.isAllErased)
            }
        }
        .sheetOffTheFold(isPresented: Binding(
            get: { holder.screen?.isOpen == true },
            set: { if !$0 { holder.controller?.dismiss() } }
        )) {
            if let screen = holder.screen {
                LeftDataQuestion(screen: screen, controller: holder.controller)
                    .environmentObject(ThemeManager.sheet)
            }
        }
    }

    /// What is left is asked for one server's networks at a time.
    private func follow(_ networkSpace: SdkNetworkSpace?) {
        holder.follow(
            networkSpace.flatMap { host.openLeftData(of: $0) }, id: networkSpace.map { AnyHashable(ObjectIdentifier($0)) },
            isShown: true
        )
    }
}

/// In the question's place on a Mac whose own ur has the data: nothing to erase
/// here, and the command that does it.
private struct LeftDataOfUr: View {
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: sidecarText("left_data_title")) {
            KitSection {
                KitPlainText(text: sidecarText("sign_out_own_ur", sidecarAddress("ur logout")))
            }
        } foot: {
            KitButton(action: KitAction(label: String(localized: "Close"), run: onClose), weight: .primary, isFullWidth: true)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct LeftDataQuestion: View {
    let screen: LeftDataScreen
    let controller: LeftDataController?

    var body: some View {
        Group {
            if screen.isErased {
                KitSheet(heading: sidecarText("deleted_network_erased")) {
                    EmptyView()
                } foot: {
                    KitButton(
                        action: KitAction(label: String(localized: "Done")) { controller?.dismiss() }, weight: .primary,
                        isFullWidth: true
                    )
                }
            } else {
                question
            }
        }
        .interactiveDismissDisabled(screen.isErasing)
        .presentationDetents([.medium, .large])
        .kitOnChange(of: screen.stateId) { stateId in
            switch stateId {
            case SdkSidecarLeftDataErased: KitAnnouncement.say(sidecarText("deleted_network_erased"))
            case SdkSidecarLeftDataFailed: KitAnnouncement.say(sidecarText("storage_restore_retry"))
            default: break
            }
        }
    }

    private var question: some View {
        KitSheet(heading: sidecarText("left_data_title"), request: AnyHashable("left_data")) {
            KitSection {
                KitPlainText(text: sidecarText("left_data_body"))
            }
            KitSection {
                KitGroup {
                    ForEach(screen.networks) { network in
                        KitRow(
                            title: network.title,
                            supporting: network.facts,
                            // a single one has nothing to choose
                            end: screen.networks.count == 1 ? .none
                                : .toggle(isOn: network.isChosen) { controller?.choose(network, isOn: $0) },
                            isEnabled: screen.canChoose,
                            isWhole: true
                        )
                    }
                }
            }
            KitPageNote(screen.signsUrOut ? sidecarText("left_data_ur_too", sidecarAddress("ur")) : nil)
            if screen.hasFailed {
                KitSection {
                    KitNote(text: sidecarText("storage_restore_retry"), tone: .danger)
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !screen.isErasing) {
                    controller?.dismiss()
                },
                primary: KitAction(
                    label: sidecarText("deleted_network_erase"), isDanger: true, isEnabled: screen.canErase,
                    needsAll: true
                ) { controller?.erase() },
                isBusy: screen.isErasing
            )
        }
    }
}
