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

/// What is left here, and how far its erase is.
struct LeftDataScreen: Equatable {
    enum Step: Equatable {
        /// the button alone
        case offered
        case asked
        case erasing
        /// something is left; the same press goes on with it
        case failed
        case erased
    }

    /// One network that something is left of.
    struct Network: Identifiable, Equatable {
        /// what the erase takes for it
        let id: String
        /// both "" for data that can't be read
        var networkId = ""
        var name = ""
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

    var networks: [Network] = []
    var step = Step.offered

    /// The question, or what came of it, is on the screen.
    var isOpen: Bool { step != .offered }
    /// Once it has begun nobody walks away from it.
    var canClose: Bool { step != .erasing }
    /// The rows that the person left chosen. Nothing else is ever erased.
    var chosenIds: [String] { networks.filter(\.isChosen).map(\.id) }
    /// No row was left out.
    var isAllChosen: Bool { networks.allSatisfy(\.isChosen) }
    /// The networks that nothing stays of. A row that can't be read names none.
    var chosenNetworkIds: Set<String> {
        Set(networks.filter(\.isChosen).map(\.networkId))
            .subtracting(networks.filter { !$0.isChosen }.map(\.networkId))
            .subtracting([""])
    }
}

/// Only the person's press on the red button erases: no link, notice or agent
/// leads here.
@MainActor
final class LeftDataOffer: ObservableObject {
    /// nil where nothing is left
    @Published private(set) var screen: LeftDataScreen?

    /// Asks what is left here. An open question stays as it is.
    func look(_ look: (@escaping @MainActor (LeftDataScreen?) -> Void) -> Void) {
        guard screen?.isOpen != true else { return }
        look { [weak self] left in
            guard let self, self.screen?.isOpen != true else { return }
            self.screen = left
        }
    }

    /// The question. All are chosen as it opens.
    func ask() {
        guard var next = screen, next.step == .offered else { return }
        for index in next.networks.indices { next.networks[index].isChosen = true }
        next.step = .asked
        screen = next
    }

    func choose(_ id: String, _ isChosen: Bool) {
        guard screen?.step == .asked || screen?.step == .failed,
              let index = screen?.networks.firstIndex(where: { $0.id == id }) else { return }
        screen?.networks[index].isChosen = isChosen
    }

    func close() {
        switch screen?.step {
        case .asked, .failed: screen?.step = .offered
        case .erased: screen = nil
        default: break
        }
    }

    /// `erase` gets the question as it was answered, and answers "" once the chosen
    /// rows are gone, or why not. `again` asks anew what is left.
    func erase(
        _ erase: (_ answered: LeftDataScreen, _ answer: @escaping @MainActor (_ refusedId: String) -> Void) -> Void,
        again: @escaping @MainActor () -> Void
    ) {
        guard let answered = screen, !answered.chosenIds.isEmpty, answered.step == .asked || answered.step == .failed
        else { return }
        screen?.step = .erasing
        erase(answered) { [weak self] refusedId in
            guard let self, self.screen?.step == .erasing else { return }
            switch refusedId {
            case "":
                self.screen?.step = .erased
            case SdkSidecarLeftDataInUse:
                // somebody signed in meanwhile, and nothing went
                self.screen = nil
                again()
            default:
                self.screen?.step = .failed
            }
        }
    }
}

/// The button, with its question.
struct LeftDataErase: View {
    @EnvironmentObject private var host: SidecarHost
    @EnvironmentObject private var deviceManager: DeviceManager
    @StateObject private var offer = LeftDataOffer()

    var body: some View {
        VStack(spacing: 0) {
            if offer.screen != nil {
                KitButton(action: KitAction(label: sidecarText("left_data_erase")) { offer.ask() }, weight: .text)
                    .padding(.top, KitSpace.xl)
            }
        }
        .onAppear(perform: look)
        // a sign-out is with the sidecar a moment after this page shows
        .kitOnChange(of: host.state) { _ in look() }
        .sheetOffTheFold(isPresented: Binding(
            get: { offer.screen?.isOpen == true },
            set: { if !$0 { close() } }
        )) {
            if let screen = offer.screen {
                LeftDataQuestion(
                    screen: screen, onChoose: { offer.choose($0, $1) }, onErase: erase, onClose: close
                )
                    .environmentObject(ThemeManager.sheet)
            }
        }
    }

    private func look() {
        let networkSpace = deviceManager.networkSpace
        offer.look { host.leftData(networkSpace, $0) }
    }

    private func erase() {
        let networkSpace = deviceManager.networkSpace
        offer.erase({ host.eraseLeftData(networkSpace, $0, $1) }, again: look)
    }

    /// One that was left out is offered again.
    private func close() {
        offer.close()
        look()
    }
}

private struct LeftDataQuestion: View {
    let screen: LeftDataScreen
    let onChoose: (_ id: String, _ isChosen: Bool) -> Void
    let onErase: () -> Void
    let onClose: () -> Void

    var body: some View {
        Group {
            if screen.step == .erased {
                KitSheet(heading: sidecarText("deleted_network_erased")) {
                    EmptyView()
                } foot: {
                    KitButton(
                        action: KitAction(label: String(localized: "Done"), run: onClose), weight: .primary,
                        isFullWidth: true
                    )
                }
            } else {
                question
            }
        }
        .interactiveDismissDisabled(!screen.canClose)
        .presentationDetents([.medium, .large])
        .kitOnChange(of: screen.step) { step in
            switch step {
            case .erased: KitAnnouncement.say(sidecarText("deleted_network_erased"))
            case .failed: KitAnnouncement.say(sidecarText("storage_restore_retry"))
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
                                : .toggle(isOn: network.isChosen) { onChoose(network.id, $0) },
                            isEnabled: screen.canClose,
                            isWhole: true
                        )
                    }
                }
            }
            if screen.step == .failed {
                KitSection {
                    KitNote(text: sidecarText("storage_restore_retry"), tone: .danger)
                }
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), isEnabled: screen.canClose, run: onClose),
                primary: KitAction(
                    label: sidecarText("deleted_network_erase"), isDanger: true, isEnabled: !screen.chosenIds.isEmpty,
                    needsAll: true, run: onErase
                ),
                isBusy: !screen.canClose
            )
        }
    }
}
