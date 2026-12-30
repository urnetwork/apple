import Combine
import Foundation
import URnetworkSdk
import UserNotifications

// The production model of Settings, over a server whose new recovery phrase
// comes after the page closed.

// what of the app the model names besides, and these tests don't judge
enum SettingsView {}
enum TeamRoute { case people, networks }
enum NetworkDeleteError: Error {
    case refused(message: String)
    case inProgress
    case resultInvalid
}
enum DeviceInfoError: Error { case resultEmpty }
enum Sdk { static func version() -> String { "" } }
struct ReleaseNotesPresentation {}
struct ReleaseNotes {
    static let bundled: ReleaseNotes? = nil
    static let appLocalization = ""
    func presentation(version: String, localization: String) -> ReleaseNotesPresentation? { nil }
}
func sidecarText(_ id: String, _ arguments: CVarArg...) -> String { id }
func sidecarName(_ name: String) -> String { name }
func sidecarValues<Value, Item>(_ count: Int?, _ value: (Int) -> Value?, _ make: (Value) -> Item) -> [Item] {
    (0..<(count ?? 0)).compactMap { value($0).map(make) }
}

/// The framework's own needs an app around it.
final class UNUserNotificationCenter {
    static func current() -> UNUserNotificationCenter { UNUserNotificationCenter() }
    func getNotificationSettings(completionHandler: @escaping (UNNotificationSettings) -> Void) {}
    func requestAuthorization(options: UNAuthorizationOptions, completionHandler: @escaping (Bool, Error?) -> Void) {}
}

@MainActor
final class Server: UrApiServiceProtocol {
    /// false for answers that are lost
    var answers = true
    let gate = Gate()
    private(set) var made = 0

    private func make() async throws -> SdkSeedphraseResult {
        made += 1
        let phrase = "phrase \(made)"
        let answers = answers
        await gate.answer()
        guard answers else { throw NSError(domain: SdkApiErrorKindOutcomeUnknown, code: 1) }
        let result = SdkSeedphraseResult()
        result.seedphrase = phrase
        return result
    }

    nonisolated func generateSeedphrase() async throws -> SdkGenerateSeedphraseResult { try await make() }
    nonisolated func regenerateSeedphrase() async throws -> SdkRegenerateSeedphraseResult { try await make() }
}

@MainActor
struct Settings {
    let server = Server()
    let user: NetworkUserViewModel

    /// One sign-in to the network.
    init(networkId: String? = nil) {
        user = NetworkUserViewModel(api: SdkApi(), networkId: networkId)
    }

    func open() async -> SettingsView.ViewModel {
        let page = SettingsView.ViewModel(api: server, networkUserViewModel: user)
        page.setOnScreen(true)
        await pause(20)
        return page
    }

    /// Presses it, `asked` being the requests that the server has by then.
    func regenerate(_ page: SettingsView.ViewModel, asked: Int) async {
        page.confirmRegenerateSeedphrase()
        Task { await page.executePendingSeedphraseAction() }
        await until { server.gate.asked == asked }
        await pause(20)
    }

    /// The answer comes, and `page` shows what it does with it.
    func answer(_ page: SettingsView.ViewModel, _ shown: () -> Bool) async {
        server.gate.open()
        await until { shown() && !page.isRegeneratingSeedphrase }
        await pause(20)
    }

    /// How often `page` says that it changed while nothing happens to it.
    func changesAtRest(_ page: SettingsView.ViewModel) async -> Int {
        var changes = 0
        let told = page.objectWillChange.sink { changes += 1 }
        await pause(50)
        told.cancel()
        return changes
    }
}

/// What the server gives for a sign-in to the network.
func token(_ networkId: String) -> String {
    let claims = try! JSONSerialization.data(withJSONObject: ["network_id": networkId, "user_id": "person"])
    let payload = claims.base64EncodedString().replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    return "e30.\(payload).c2ln"
}

let unsure = "We couldn't confirm whether a new recovery phrase was made. Your previous phrase may no longer work. Make a new one now."

@main
struct RecoveryPhrase {
    @MainActor
    static func main() async {
        // the page stays
        var settings = Settings()
        var page = await settings.open()
        var changes = await settings.changesAtRest(page)
        check(changes == 0, "a page that shows, with nothing to say, was drawn again \(changes) times")
        await settings.regenerate(page, asked: 1)
        check(page.isRegeneratingSeedphrase, "a new phrase is being made, and the page doesn't say so")
        await settings.answer(page) { page.presentSeedphraseSheet }
        check(page.presentSeedphraseSheet && page.generatedSeedphrase == "phrase 1", "the page that stayed shows \"\(page.generatedSeedphrase)\"")
        check(!page.isRegeneratingSeedphrase, "the page that stayed says that a phrase is still being made")
        page.dismissSeedphraseSheet()
        await pause(20)
        check(!page.presentSeedphraseSheet, "a phrase that is saved shows again")

        // it closes before the answer
        await settings.regenerate(page, asked: 2)
        page.setOnScreen(false)
        await settings.answer(page) { true }
        check(!page.presentSeedphraseSheet, "the closed page shows the phrase to nobody")
        page = await settings.open()
        check(page.presentSeedphraseSheet && page.generatedSeedphrase == "phrase 2", "the new phrase came after Settings closed, the old one is dead, and the next page shows \"\(page.generatedSeedphrase)\"")
        page.dismissSeedphraseSheet()
        await pause(20)
        page = await settings.open()
        check(!page.presentSeedphraseSheet, "a phrase that is saved shows on the next page")

        // the next page opens before the answer
        settings = Settings()
        page = await settings.open()
        await settings.regenerate(page, asked: 1)
        page.setOnScreen(false)
        let next = await settings.open()
        check(next.isRegeneratingSeedphrase, "the next page doesn't say that a phrase is being made")
        await settings.regenerate(next, asked: 1)
        check(settings.server.made == 1, "a second press made \(settings.server.made) phrases at once")
        await settings.answer(next) { next.presentSeedphraseSheet }
        check(next.presentSeedphraseSheet && next.generatedSeedphrase == "phrase 1", "the next page shows \"\(next.generatedSeedphrase)\"")
        next.dismissSeedphraseSheet()

        // the answer is lost after the page closed
        settings = Settings()
        settings.server.answers = false
        page = await settings.open()
        await settings.regenerate(page, asked: 1)
        page.setOnScreen(false)
        let reads = networkUserReads
        await settings.answer(page) { networkUserReads == reads + 1 }
        page = await settings.open()
        check(page.seedphraseError == unsure, "the old phrase may be dead, and the next page says \(page.seedphraseError ?? "nothing")")
        check(networkUserReads == reads + 1, "the account's sign-in methods were read \(networkUserReads - reads) times")
        page = await settings.open()
        check(page.seedphraseError == nil, "the same line is said twice")

        // and while the page stays
        await settings.regenerate(page, asked: 2)
        await settings.answer(page) { page.seedphraseError != nil }
        check(page.seedphraseError == unsure, "the page that stayed says \(page.seedphraseError ?? "nothing")")
        check(!page.isRegeneratingSeedphrase, "the page that stayed says that a phrase is still being made")
        changes = await settings.changesAtRest(page)
        check(changes == 0, "a page that has said its line was drawn again \(changes) times")

        // the network is signed out before the answer, and another one signed in
        let left = SeedphraseChanges.shared
        check(left.unsaved.isEmpty, "\(left.unsaved.count) phrases that were saved wait for the sign-in page")
        settings = Settings(networkId: "one")
        page = await settings.open()
        await settings.regenerate(page, asked: 1)
        page.setOnScreen(false)
        let answers = settings.server.gate
        let first = settings.user.seedphraseChange
        settings = Settings(networkId: "two")
        page = await settings.open()
        check(!page.isRegeneratingSeedphrase, "Settings of another network says that a phrase is being made")
        answers.open()
        await until { !left.unsaved.isEmpty }
        await pause(20)
        check(left.unsaved.map(\.phrase) == ["phrase 1"], "the new phrase came after the sign-out, the old one is dead, and the sign-in page has \(left.unsaved.map(\.phrase))")
        check(!page.presentSeedphraseSheet, "Settings of another network shows the phrase as its own")
        check(left.onSignInPage == nil, "another network has signed in since, and its person is shown the phrase after the sign-out")
        await settings.regenerate(page, asked: 1)
        await settings.answer(page) { page.presentSeedphraseSheet }
        page.dismissSeedphraseSheet()
        check(left.unsaved.count == 1, "another network's own phrase, saved, took the one that waits")

        // the first one signs in again
        page.setOnScreen(false)
        settings = Settings(networkId: "one")
        page = await settings.open()
        check(page.presentSeedphraseSheet && page.generatedSeedphrase == "phrase 1", "Settings of the network that signed in again shows \"\(page.generatedSeedphrase)\"")
        check(left.onSignInPage === first, "the network that signed in again leaves its phrase, and the sign-in page doesn't show it")
        page.dismissSeedphraseSheet()
        check(left.unsaved.isEmpty, "a phrase that is saved shows on the sign-in page")

        // signed out before the answer, and another network's sign-in fails
        // after the server let it in, before the main screens: its person is on
        // the sign-in page. Once before the answer, and once after
        for comesLate in [true, false] {
            settings = Settings(networkId: "one")
            page = await settings.open()
            await settings.regenerate(page, asked: 1)
            page.setOnScreen(false)
            if !comesLate {
                settings.server.gate.open()
                await until { left.onSignInPage != nil }
                check(left.onSignInPage === first, "the new phrase came after the sign-out, and the sign-in page doesn't show it")
            }
            var told = 0
            let changed = left.objectWillChange.sink { told += 1 }
            left.signedIn(byJwt: token("two"))
            changed.cancel()
            check(told == 1, "the sign-in page was told \(told) times that another network signs in")
            check(left.onSignInPage == nil, "another network's sign-in was let in, and its person is shown the phrase")
            if comesLate {
                settings.server.gate.open()
                await until { !left.unsaved.isEmpty }
            }
            await pause(20)
            check(left.unsaved.count == 1 && left.onSignInPage == nil, "another network's sign-in failed, and brought \(left.onSignInPage?.phrase ?? "nothing") back to the sign-in page")
            left.signedIn(byJwt: "no token")
            check(left.onSignInPage == nil, "the sign-in of nobody knows whom is shown the phrase")
            // its own network's, which fails too
            left.signedIn(byJwt: token("one"))
            check(left.onSignInPage === first, "the network that signed in again failed, and the sign-in page doesn't show its phrase")
            first.saved()
        }

        finish()
    }
}
