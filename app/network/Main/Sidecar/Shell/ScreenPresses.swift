//
//  ScreenPresses.swift
//  URnetwork
//
//  The press of each main thing a person does (owner decision 1724): the
//  button or the switch as its screen draws it, and the call it makes of the
//  screen's controller. The screens build theirs here, so that a test presses
//  the same one with a stand-in for the controller.
//

import Foundation
import URnetworkSdk

protocol SetUpActs: AnyObject {
    func begin()
    func wroteDown()
}
extension SetUpController: SetUpActs {}

protocol WaitingActs: AnyObject {
    func enter(code: String)
}
extension WaitingController: WaitingActs {}

protocol LostKeysActs: AnyObject {
    func open(code: String)
    func startNew()
}
extension LostKeysController: LostKeysActs {}

protocol RestoreActs: AnyObject {
    func restore(words: String) -> Bool
}
extension RestoreController: RestoreActs {}

protocol StorageActs: AnyObject {
    func startExport(in folder: URL)
    func saveCap(_ byteCount: Int64, of part: StorageScreen.Part)
}
extension StorageController: StorageActs {}

protocol DisclosureActs: AnyObject {
    func acknowledge(_ detail: DisclosuresScreen.Detail)
}
extension DisclosuresController: DisclosureActs {}

protocol OtherDevicesActs: AnyObject {
    func revoke(_ revocation: OtherDevicesScreen.Revocation)
}
extension OtherDevicesController: OtherDevicesActs {}

protocol ApprovalActs: AnyObject {
    func approve(_ approval: PendingApproval)
    func sendForSession(_ approval: PendingApproval)
    func deny(_ approval: PendingApproval)
}
extension PendingApprovalsController: ApprovalActs {}

protocol MailHomeActs: AnyObject {
    func createAddress()
}
extension BurnerHomeController: MailHomeActs {}

protocol MailInboxActs: AnyObject {
    func save()
    func delete(_ address: String)
}
extension InboxEditController: MailInboxActs {}

protocol MailSearchActs: AnyObject {
    func setText(_ text: String)
}
extension SearchController: MailSearchActs {}

protocol MailComposeActs: AnyObject {
    func sendMail()
    func setSendWhenApproved(_ isOn: Bool)
}
extension ComposeController: MailComposeActs {}

protocol MailBlockActs: AnyObject {
    func unblock(_ key: String)
}
extension BlockedController: MailBlockActs {}

protocol MailSwitchActs: AnyObject {
    func turnOn()
}
extension RecordsController: MailSwitchActs {}

protocol MailSenderActs: AnyObject {
    func blockSender(_ key: String)
}
extension CleanupController: MailSenderActs {}

protocol BotRunSending: AnyObject {
    func sendMessage()
    func stopTurn()
}
extension BotRunController: BotRunSending {}

protocol BotQuestionActs: AnyObject {
    func send(_ key: String)
}
extension BotQuestionsController: BotQuestionActs {}

protocol BotAttachedActs: AnyObject {
    func answer(_ run: BotAttachedScreen.Run, _ prompt: BotAttachedScreen.Prompt, isAllowed: Bool)
}
extension BotAttachedController: BotAttachedActs {}

protocol BotLeftOpenActs: AnyObject {
    func finish(_ row: BotLeftOpenScreen.Row)
    func drop(_ row: BotLeftOpenScreen.Row)
    func restore(_ row: BotLeftOpenScreen.Row)
}
extension BotLeftOpenController: BotLeftOpenActs {}

protocol ComputeSpendActs: AnyObject {
    func setChargesShown(_ isShown: Bool)
    func setWindow(_ windowId: String)
    func accept(_ terms: ComputeBalanceScreen.Terms)
}
extension ComputeBalanceController: ComputeSpendActs {}

protocol ComputeBuyActs: AnyObject {
    func choose(_ plan: ComputePlansScreen.Plan)
}
extension ComputePlansController: ComputeBuyActs {}

protocol StorageMoveActs: AnyObject {
    func press(_ actionId: String, of move: StorageMoveScreen.Move)
    func choose(_ place: StorageMoveScreen.Place)
}
extension StorageMoveController: StorageMoveActs {}

protocol StorageCopiesActs: AnyObject {
    func keep(on row: StorageCopiesScreen.Row)
}
extension StorageCopiesController: StorageCopiesActs {}

protocol StorageBringBackActs: AnyObject {
    func bringBack()
}
extension StorageBringBackController: StorageBringBackActs {}

protocol OldVersionsActs: AnyObject {
    func canDelete(_ choice: OldVersionsScreen.Choice, name: String, word: String) -> Bool
    func delete(_ choice: OldVersionsScreen.Choice, name: String, word: String)
}
extension OldVersionsController: OldVersionsActs {}

enum Press {

    // MARK: start

    /// "Set up". Where it sets up at once, the device's own lock asks first.
    static func setUp(
        _ screen: SetUpScreen, acts: SetUpActs?, confirm: @escaping (@escaping (SetUpActs) -> Void) -> Void
    ) -> KitAction {
        KitAction(label: sidecarText("set_up_action"), isEnabled: acts != nil) {
            if screen.setsUpAtOnce {
                confirm { $0.begin() }
            } else {
                acts?.begin()
            }
        }
    }

    /// The 12 words are written down, which the device's own lock confirms.
    static func wroteDown(
        _ screen: SetUpScreen, confirm: @escaping (@escaping (SetUpActs) -> Void) -> Void
    ) -> KitAction {
        KitAction(label: sidecarText("set_up_wrote_down"), isEnabled: !screen.isOffline) {
            confirm { $0.wroteDown() }
        }
    }

    /// The code that lets this device in: the 12 words' way back.
    static func enter(code: String, isOffline: Bool?, acts: WaitingActs?) -> KitAction {
        KitAction(
            label: String(localized: "Continue"),
            isEnabled: acts != nil && isOffline == false
                && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ) { acts?.enter(code: code) }
    }

    static func openWithCode(_ code: String, acts: LostKeysActs?) -> KitAction {
        KitAction(label: sidecarText("lost_keys_open")) { acts?.open(code: code) }
    }

    static func startNew(acts: LostKeysActs?) -> KitAction {
        KitAction(label: sidecarText("lost_keys_start"), isDanger: true) { acts?.startNew() }
    }

    static func acknowledge(_ detail: DisclosuresScreen.Detail, label: String, acts: DisclosureActs?) -> KitAction {
        KitAction(label: label, isEnabled: detail.canAcknowledge, needsAll: true) { acts?.acknowledge(detail) }
    }

    // MARK: devices and approvals

    static func approve(_ approval: PendingApproval, isIdle: Bool, acts: ApprovalActs?) -> KitAction {
        let label = approval.mailSession ? sidecarText("approval_mail_send_one") : sidecarText("bot_run_approve")
        return KitAction(label: label, isEnabled: approval.canApprove && isIdle, needsAll: true) {
            acts?.approve(approval)
        }
    }

    static func sendForSession(_ approval: PendingApproval, isIdle: Bool, acts: ApprovalActs?) -> KitAction {
        let enabled = approval.mailSession && approval.canApprove && isIdle
        return KitAction(label: sidecarText("burner_send"), isEnabled: enabled, needsAll: true) {
            if enabled { acts?.sendForSession(approval) }
        }
    }

    static func deny(_ approval: PendingApproval, isIdle: Bool, acts: ApprovalActs?) -> KitAction {
        KitAction(label: sidecarText("bot_run_deny"), isEnabled: approval.canDeny && isIdle) {
            acts?.deny(approval)
        }
    }

    /// The yes to the question about a device that goes.
    static func revoke(
        _ revocation: OtherDevicesScreen.Revocation, label: String, acts: OtherDevicesActs?
    ) -> KitAction {
        KitAction(label: label, isDanger: true) { acts?.revoke(revocation) }
    }

    // MARK: the storage

    static func export(_ chosen: Result<URL, Error>, acts: StorageActs?) {
        if case .success(let folder) = chosen {
            acts?.startExport(in: folder)
        }
    }

    /// The words that open an export. True once they were taken.
    static func restore(acts: RestoreActs?) -> (String) -> Bool {
        { acts?.restore(words: $0) ?? false }
    }

    static func saveCap(_ byteCount: Int64, of part: StorageScreen.Part, acts: StorageActs?) -> KitAction {
        KitAction(label: String(localized: "Save"), isEnabled: byteCount != part.capByteCount && acts != nil) {
            acts?.saveCap(byteCount, of: part)
        }
    }

    static func startMove(_ move: StorageMoveScreen.Move, isIdle: Bool, acts: StorageMoveActs?) -> KitAction {
        KitAction(label: sidecarText("migration_bar_move"), isEnabled: isIdle) {
            acts?.press(SdkSidecarStorageActionStart, of: move)
        }
    }

    static func moveTo(_ place: StorageMoveScreen.Place, acts: StorageMoveActs?) -> () -> Void {
        { acts?.choose(place) }
    }

    static func keepCopy(_ row: StorageCopiesScreen.Row, isIdle: Bool, acts: StorageCopiesActs?) -> KitAction {
        KitAction(label: sidecarText("storage_copy_add"), isEnabled: isIdle) { acts?.keep(on: row) }
    }

    static func bringBack(_ screen: StorageBringBackScreen, acts: StorageBringBackActs?) -> KitAction {
        KitAction(
            label: sidecarText("storage_back_bring", sidecarSize(screen.chosenByteCount)), isEnabled: screen.can.bring
        ) { acts?.bringBack() }
    }

    /// Whether what was typed is right is the sdk's answer, for each letter.
    static func deleteOld(
        _ choice: OldVersionsScreen.Choice, name: String, word: String, canType: Bool, acts: OldVersionsActs?
    ) -> KitAction {
        let canDelete = canType && acts?.canDelete(choice, name: name, word: word) == true
        return KitAction(label: sidecarText("old_versions_delete"), isDanger: true, isEnabled: canDelete, needsAll: true) {
            acts?.delete(choice, name: name, word: word)
        }
    }

    // MARK: mail

    static func createAddress(acts: MailHomeActs?) -> () -> Void {
        { acts?.createAddress() }
    }

    static func saveInbox(canSave: Bool, acts: MailInboxActs?) -> KitAction {
        KitAction(label: String(localized: "Save"), isEnabled: canSave) { acts?.save() }
    }

    static func deleteInbox(_ address: String, label: String, acts: MailInboxActs?) -> KitAction {
        KitAction(label: label, isDanger: true) { acts?.delete(address) }
    }

    static func openMessage(_ id: String, open: @escaping (BurnerRoute) -> Void) -> () -> Void {
        { open(.message(id: id)) }
    }

    static func search(acts: MailSearchActs?) -> (String) -> Void {
        { acts?.setText($0) }
    }

    static func sendMail(_ screen: ComposeScreen, acts: MailComposeActs?) -> KitAction {
        KitAction(
            label: screen.isWaiting || screen.isMaybeSent
                ? sidecarText("burner_send_again") : sidecarText("burner_send"),
            isEnabled: screen.canSend
        ) { acts?.sendMail() }
    }

    static func turnMailOn(acts: MailSwitchActs?) -> () -> Void {
        { acts?.turnOn() }
    }

    /// "Send when approved", which the person turns on or off for this device.
    static func sendWhenApproved(_ isOn: Bool, acts: MailComposeActs?) -> KitAction {
        KitAction(label: sidecarText("burner_send_when_approved"), isOn: isOn) {
            acts?.setSendWhenApproved(!isOn)
        }
    }

    static func blockSender(_ key: String, label: String, isBusy: Bool, acts: MailSenderActs?) -> KitAction {
        KitAction(label: label, isEnabled: !isBusy) { acts?.blockSender(key) }
    }

    static func unblock(_ key: String, acts: MailBlockActs?) {
        acts?.unblock(key)
    }

    // MARK: the bot

    static func send(acts: BotRunSending?) -> () -> Void {
        { acts?.sendMessage() }
    }

    static func stopTurn(acts: BotRunSending?) -> KitAction {
        KitAction(label: sidecarText("bot_run_stop"), isDanger: true) { acts?.stopTurn() }
    }

    static func answer(_ question: BotQuestionsScreen.Question, acts: BotQuestionActs?) -> KitAction {
        KitAction(label: String(localized: "Send"), isEnabled: question.canSend && !question.isSending) {
            acts?.send(question.id)
        }
    }

    static func confirm(
        _ key: String, _ isConfirmed: Bool, canAnswer: Bool, acts: BotRequestAnswering?
    ) -> KitAction {
        KitAction(
            label: isConfirmed ? sidecarText("yes") : sidecarText("no"), isEnabled: canAnswer, needsAll: isConfirmed
        ) { acts?.confirm(key, isConfirmed) }
    }

    static func allow(
        _ prompt: BotAttachedScreen.Prompt, of run: BotAttachedScreen.Run, isAllowed: Bool, acts: BotAttachedActs?
    ) -> KitAction {
        KitAction(
            label: isAllowed ? String(localized: "Allow") : sidecarText("bot_run_deny"),
            isEnabled: prompt.canAnswer && acts != nil, needsAll: isAllowed
        ) { acts?.answer(run, prompt, isAllowed: isAllowed) }
    }

    static func finish(_ row: BotLeftOpenScreen.Row, acts: BotLeftOpenActs?) -> KitAction {
        KitAction(label: BotLeftOpenWords.finish(row.kindId)) { acts?.finish(row) }
    }

    static func drop(_ row: BotLeftOpenScreen.Row, acts: BotLeftOpenActs?) -> KitAction {
        KitAction(label: sidecarText("bot_thr_drop")) { acts?.drop(row) }
    }

    static func bringBackItem(_ row: BotLeftOpenScreen.Row, acts: BotLeftOpenActs?) -> KitAction {
        KitAction(label: sidecarText("bot_thr_restore")) { acts?.restore(row) }
    }

    // MARK: compute

    /// Where the money went: the charges are read once the list shows.
    static func showCharges(acts: ComputeSpendActs?) {
        acts?.setChargesShown(true)
    }

    static func setWindow(acts: ComputeSpendActs?) -> (String) -> Void {
        { acts?.setWindow($0) }
    }

    /// The yes to the web search's terms.
    static func acceptSearchTerms(_ terms: ComputeBalanceScreen.Terms, acts: ComputeSpendActs?) -> KitAction {
        KitAction(label: sidecarText("compute_search_accept"), isEnabled: acts != nil) { acts?.accept(terms) }
    }

    /// A spending limit of pay as you go, as it was typed.
    static func setSpendLimit(acts: ComputePaygoActs?) -> (_ limitId: String, _ text: String) -> Void {
        { acts?.setPaygoLimit($0, $1) }
    }

    static func buy(_ plan: ComputePlansScreen.Plan, acts: ComputeBuyActs?) -> () -> Void {
        { acts?.choose(plan) }
    }
}
