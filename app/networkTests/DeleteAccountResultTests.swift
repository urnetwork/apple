import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

/// Answers the account deletion with a fixed result, as the server does.
private final class DeleteResultUrApiService: MockUrApiService {
    private let result: SdkNetworkDeleteResult

    init(result: SdkNetworkDeleteResult) {
        self.result = result
    }

    override func deleteAccount() async throws -> SdkNetworkDeleteResult {
        return result
    }
}

private func refusedResult(_ message: String) -> SdkNetworkDeleteResult {
    let error = SdkApiError()
    error.message = message
    let result = SdkNetworkDeleteResult()
    result.error = error
    return result
}

/// The server refuses an account deletion it cannot complete (a Stripe or
/// Google Play subscription it could not cancel, an App Store subscription
/// that still renews) with an error in a successful response. The account
/// still exists, so the app must not treat the deletion as done and log out.
@MainActor
struct DeleteAccountResultTests {

    @Test func aRefusedDeletionIsAFailureCarryingTheServerReason() async {
        let reason = "Could not cancel your Google Play subscription. Please try again."
        let viewModel = SettingsView.ViewModel(api: DeleteResultUrApiService(result: refusedResult(reason)))

        let result = await viewModel.deleteAccount()

        guard case .failure(let error) = result else {
            Issue.record("a refused deletion was reported as deleted, so the user is logged out of an account that still exists")
            return
        }
        guard case NetworkDeleteError.refused(let message) = error else {
            Issue.record("unexpected error \(error)")
            return
        }
        #expect(message == reason)
        // the user can try again
        #expect(viewModel.isDeletingNetwork == false)
    }

    @Test func aRefusedDeletionWithoutAReasonIsStillAFailure() async {
        let viewModel = SettingsView.ViewModel(api: DeleteResultUrApiService(result: refusedResult("")))

        let result = await viewModel.deleteAccount()

        guard case .failure = result else {
            Issue.record("a refused deletion without a message was reported as deleted")
            return
        }
    }

    @Test func aDeletionWithoutAnErrorSucceeds() async {
        let viewModel = SettingsView.ViewModel(api: DeleteResultUrApiService(result: SdkNetworkDeleteResult()))

        let result = await viewModel.deleteAccount()

        guard case .success(let networkId) = result else {
            Issue.record("a completed deletion was reported as failed")
            return
        }
        // the server didn't name it, and no other network is taken for it
        #expect(networkId == "")
        #expect(viewModel.isDeletingNetwork == false)
    }

    /// It may be another network than the one signed in to, whose data stays.
    @Test func aDeletionSaysWhichNetworkIsGone() async {
        let gone = SdkNetworkDeleteResult()
        gone.deletedNetworkId = "0190a1b2-0000-7000-8000-000000000001"
        let viewModel = SettingsView.ViewModel(api: DeleteResultUrApiService(result: gone))

        guard case .success(let networkId) = await viewModel.deleteAccount() else {
            Issue.record("a completed deletion was reported as failed")
            return
        }
        #expect(networkId == gone.deletedNetworkId)
    }

    @Test func theFailureMessageShowsTheServerReasonAfterTheGenericError() {
        let generic = String(localized: "Sorry, there was an error deleting your account.")
        let reason = "Your subscription is billed through the App Store and cannot be cancelled by URnetwork."

        #expect(deleteAccountFailureMessage(NetworkDeleteError.refused(message: reason)) == "\(generic)\n\(reason)")
        #expect(deleteAccountFailureMessage(NetworkDeleteError.refused(message: "  ")) == generic)
        #expect(deleteAccountFailureMessage(NetworkDeleteError.resultInvalid) == generic)
    }
}

/// What the deletion takes for good stands in its question, by where the sdk
/// says that it is (owner decisions 1167 and 1172).
struct DeleteAccountStorageTests {

    private func lines(_ storage: String, checking: Bool = false) -> [String] {
        DeleteAccountWarning(checking: checking, storage: storage).storageLines
    }

    @Test(arguments: [
        (SdkAccountDeletionStorageHosted, "delete_account_storage_hosted"),
        (SdkAccountDeletionStorageOwnDevices, "delete_account_storage_own_devices"),
        (SdkAccountDeletionStorageEither, "delete_account_storage_either"),
        // a place that only a later sdk names claims neither
        ("a later one", "delete_account_storage_either"),
    ])
    func eachPlaceHasItsSentenceAndSaysToSaveFirst(storage: String, words: String) {
        #expect(lines(storage) == [
            sidecarText("delete_account_effect"), sidecarText(words), sidecarText("delete_account_save_first"),
        ])
    }

    @Test func aNetworkWithNoneOfItIsAskedAsBefore() {
        #expect(lines(SdkAccountDeletionStorageNone).isEmpty)
        #expect(lines(SdkAccountDeletionStorageHosted, checking: true).isEmpty)
        #expect(DeleteAccountWarning().storageLines.isEmpty)
    }
}
