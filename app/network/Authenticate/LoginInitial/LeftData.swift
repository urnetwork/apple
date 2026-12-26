//
//  LeftData.swift
//  URnetwork
//
//  "Erase this device's data" (owner decision 1471): what earlier sign-ins left
//  on this device, for whoever has it while nobody is signed in. A quiet button
//  under the sign-in, only where something is left. It says neither whose it is
//  nor of which network. The same as on Android (LeftData.kt).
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

    var byteCount: Int64 = 0
    var lastUsedAt: Date?
    var step = Step.offered

    /// The question, or what came of it, is on the screen.
    var isOpen: Bool { step != .offered }
    /// Once it has begun nobody walks away from it.
    var canClose: Bool { step != .erasing }

    /// When it was used last and what it takes, each only where that is known.
    var facts: String? {
        let day = lastUsedAt.map { $0.formatted(date: .abbreviated, time: .omitted) }
        return KitRules.facts([
            day.map { String(localized: "Last used \($0)") },
            byteCount <= 0 ? nil : sidecarSize(byteCount),
        ])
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

    func ask() {
        if screen?.step == .offered { screen?.step = .asked }
    }

    func close() {
        switch screen?.step {
        case .asked, .failed: screen?.step = .offered
        case .erased: screen = nil
        default: break
        }
    }

    /// `erase` answers "" once all of it is gone, or why not. `again` asks anew
    /// what is left.
    func erase(
        _ erase: (@escaping @MainActor (_ refusedId: String) -> Void) -> Void, again: @escaping @MainActor () -> Void
    ) {
        guard screen?.step == .asked || screen?.step == .failed else { return }
        screen?.step = .erasing
        erase { [weak self] refusedId in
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
            set: { if !$0 { offer.close() } }
        )) {
            if let screen = offer.screen {
                LeftDataQuestion(screen: screen, onErase: erase, onClose: { offer.close() })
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
        offer.erase({ host.eraseLeftData(networkSpace, $0) }, again: look)
    }
}

private struct LeftDataQuestion: View {
    let screen: LeftDataScreen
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
                if let facts = screen.facts {
                    KitNote(text: facts)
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
                    label: sidecarText("deleted_network_erase"), isDanger: true, needsAll: true, run: onErase
                ),
                isBusy: !screen.canClose
            )
        }
    }
}
