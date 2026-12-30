import Foundation
import URnetworkSdk

// The production model of Settings' product updates row, over a server whose
// answer to a change is lost.

enum ClientEvents {
    static let platform = "ios"
    static let appVersion = "1"
    static let locale = "en"
}

let unsure = "We couldn't confirm the change. This shows what's saved."
let plainFailed = "Couldn't update your preferences. Please try again."
let emailFailed = "Couldn't save. Check your connection and try again."

func kept(_ productUpdates: Bool, email: String?) -> SdkAccountPreferencesGetResult {
    let kept = SdkAccountPreferencesGetResult()
    kept.productUpdates = productUpdates
    kept.email = email
    return kept
}

@main
struct Preferences {
    @MainActor
    static func main() async {
        for email in [nil, ""] {
            let row = email == nil ? "the plain tick" : "the email row"
            let failed = email == nil ? plainFailed : emailFailed

            /// The row after the tick was turned on, with this much of it done.
            func turnOn(_ kind: String, taken: Bool, readFails: Bool = false) async -> (checked: Bool, line: String?, busy: Bool) {
                PreferencesServer.kept = kept(false, email: email)
                PreferencesServer.changeFails = ""
                PreferencesServer.readFails = false
                let model = AccountPreferencesViewModel(api: SdkApi(), device: nil)
                // the first read lands
                let unread = model.productUpdates
                await until { model.productUpdates !== unread }
                PreferencesServer.changeFails = kind
                PreferencesServer.takesChanges = taken
                PreferencesServer.readFails = readFails
                if email != nil { model.productUpdatesEmail = "new@example.com" }
                model.setProductUpdates(true, surface: SdkProductUpdatesSurfaceSettings)
                await until { !model.isUpdatingAccountPreferences }
                return (model.canReceiveProductUpdates, model.saveErrorMessage ?? model.productUpdatesErrorMessage, model.isUpdatingAccountPreferences)
            }

            var now = await turnOn("", taken: true)
            check(now.checked && now.line == nil && !now.busy, "\(row), answered: \(now)")
            for lost in [SdkApiErrorKindOutcomeUnknown, SdkApiErrorKindInProgress] {
                now = await turnOn(lost, taken: true)
                check(now.checked && now.line == nil && !now.busy, "\(row), \(lost) and in force: \(now)")
                now = await turnOn(lost, taken: false)
                check(!now.checked && now.line == unsure && !now.busy, "\(row), \(lost) and not in force: \(now)")
                now = await turnOn(lost, taken: true, readFails: true)
                check(!now.checked && now.line == unsure && !now.busy, "\(row), \(lost) and no read either: \(now)")
            }
            now = await turnOn(SdkApiErrorKindFailed, taken: false)
            check(!now.checked && now.line == failed && !now.busy, "\(row), failed: \(now)")
            now = await turnOn(SdkApiErrorKindRetryShortly, taken: false)
            check(!now.checked && now.line == "The service is busy right now. Try again in a moment.", "\(row), busy: \(now)")
        }
        finish()
    }
}
