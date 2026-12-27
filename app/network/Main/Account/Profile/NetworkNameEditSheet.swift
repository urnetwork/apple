//
//  NetworkNameEditSheet.swift
//  URnetwork
//
//  Another name for the network, typed: the edit of the page Network name.
//

import SwiftUI
import URnetworkSdk

struct NetworkNameEditSheet: View {
    @StateObject private var viewModel: ProfileView.ViewModel
    @EnvironmentObject private var deviceManager: DeviceManager
    @EnvironmentObject private var snackbarManager: UrSnackbarManager

    let networkName: String
    /// the network still has the name that it was given: its first own one is
    /// claimed, and the old one isn't held back for a day as after a change
    let isNameGiven: Bool
    let close: () -> Void

    init(api: SdkApi, networkName: String, isNameGiven: Bool, close: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: ProfileView.ViewModel(api: api))
        self.networkName = networkName
        self.isNameGiven = isNameGiven
        self.close = close
    }

    var body: some View {
        KitSheet(heading: sidecarText("name_title")) {
            if isNameGiven {
                KitPlainText(text: String(localized: "Claim a custom network name to replace your auto-generated one"))
                    .padding(.top, KitSpace.gap(.block))
            }
            KitSection {
                NameField(
                    label: sidecarText("name_title"), text: $viewModel.editedNetworkName, kind: .name,
                    error: viewModel.networkNameError, saysErrorAtOnce: true,
                    isEnabled: !viewModel.isSavingNetworkName
                )
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(
                    label: String(localized: "Cancel"), isEnabled: !viewModel.isSavingNetworkName, run: close
                ),
                primary: KitAction(label: String(localized: "Save"), isEnabled: canSave, run: save),
                isBusy: viewModel.isSavingNetworkName
            )
        }
        .onAppear { viewModel.startEditingNetworkName(currentName: networkName) }
        .interactiveDismissDisabled(viewModel.isSavingNetworkName)
    }

    private var canSave: Bool {
        !viewModel.isSavingNetworkName
            && !viewModel.editedNetworkName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        Task {
            let result = isNameGiven ? await viewModel.claimNetworkName() : await viewModel.saveNetworkName()
            // a refusal stands under the field
            if case .success(let newName) = result {
                snackbarManager.showSnackbar(message: String(localized: "Network name changed to \(newName)"))
                deviceManager.takeNetworkName()
                close()
            }
        }
    }
}
