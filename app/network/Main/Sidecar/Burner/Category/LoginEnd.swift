//
//  LoginEnd.swift
//  URnetwork
//
//  "Done with this login" (DESIGN-UI D-UI-165, from B6): the site's lists are
//  left, the address is burned and the login goes to Trash, in one act that
//  says from the start what it will do. A login in Trash can be put back.
//

import SwiftUI
import URnetworkSdk

/// The whole act, before the person says so and while it runs. It is about
/// someone's login, so it is never printed.
struct LoginEnd: CustomStringConvertible, CustomReflectable {
    let loginId: String
    /// what the button agrees to
    let version: Int64
    let shown: KitShown
    let site: String
    /// its page, "" for none to open
    let siteUrl: String
    let address: String
    /// the logins that still use the address, which then stays
    let keptFor: [String]
    let canEnd: Bool
    // an SdkSidecarMailEnd* each: what there is to do, then how far it is
    let unsubscribe: String
    let burn: String
    let trash: String
    /// an SdkSidecarMailEndReason*, why the lists weren't left
    let reasonId: String
    let task: BurnerTask

    var isBurning: Bool { burn != SdkSidecarMailEndSkipped }

    var description: String { "LoginEnd" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension LoginEnd {
    init(_ end: SdkSidecarMailLoginEnd) {
        self.init(
            loginId: end.entryId,
            version: end.version,
            shown: KitShown(end.read),
            site: end.site,
            siteUrl: end.siteUrl,
            address: end.address,
            keptFor: end.keptFor.map(sidecarStrings) ?? [],
            canEnd: end.canEnd,
            unsubscribe: end.unsubscribe,
            burn: end.burn,
            trash: end.delete,
            reasonId: end.unsubscribeReasonId,
            task: BurnerTask(end.task)
        )
    }
}

/// A login that was deleted, for the days that it can still be put back.
struct TrashedLogin: Identifiable, CustomStringConvertible, CustomReflectable {
    let id: String
    let name: String
    let address: String
    let endsAt: Date?
    let canPutBack: Bool

    var description: String { "TrashedLogin" }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension TrashedLogin {
    init(_ login: SdkSidecarMailTrashedLogin) {
        self.init(
            id: login.key,
            name: login.name,
            address: login.address,
            endsAt: sidecarDate(millis: login.endsMillis),
            canPutBack: login.canPutBack
        )
    }
}

/// What will happen, and the same lines as each is done.
struct LoginEndSheet: View {
    let end: LoginEnd
    let onEnd: () -> Void
    let onRetry: () -> Void
    let onClose: () -> Void

    @State private var link: BurnerLink?

    private var isDone: Bool { end.task.state == SdkSidecarMailTaskDone }

    var body: some View {
        KitSheet(
            heading: end.site.isEmpty
                ? sidecarText("burner_login_done") : sidecarText("burner_login_done_title", sidecarName(end.site))
        ) {
            KitRead(
                shown: end.shown,
                words: burnerReadWords(
                    end.shown,
                    empty: sidecarText("burner_category_login_unavailable"),
                    unavailable: BurnerSecretWords.unavailable
                ),
                skeletonCount: 3,
                isInCard: true,
                onRetry: onRetry
            ) {
                content
            }
            .padding(.top, KitSpace.gap(.section))
        } foot: {
            if isDone {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: onClose),
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                BurnerSaid(words: end.task.words(
                    unknown: sidecarText("burner_category_write_unknown"),
                    refused: CategoryWords.loginRefusal
                )) {
                    KitButton(
                        action: KitAction(label: LoginEndWords.button(end), isDanger: true, isEnabled: end.canEnd, run: onEnd),
                        weight: .primary,
                        isFullWidth: true,
                        isBusy: end.task.isRunning
                    )
                }
            }
        }
        .burnerSheet(link, onClose: { link = nil }) { BurnerLinkSheet(link: $0) }
    }

    @ViewBuilder
    private var content: some View {
        KitGroup {
            step(end.unsubscribe, LoginEndWords.unsubscribe(end))
            step(end.burn, LoginEndWords.burn(end))
            step(end.trash, LoginEndWords.trash)
        }
        VStack(alignment: .leading, spacing: KitSpace.s) {
            if !end.keptFor.isEmpty {
                KitNote(text: LoginEndWords.kept(end))
            }
            if end.isBurning {
                KitNote(text: sidecarText("burner_address_bounces"))
            }
        }
        .padding(.top, KitSpace.s)
        // the site keeps its own account of the person, which only they can end
        KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("burner_end_account", sidecarName(end.site)),
                    end: end.siteUrl.isEmpty
                        ? .none
                        : .act(KitAction(label: sidecarText("burner_end_open")) {
                            link = BurnerLink(url: end.siteUrl, host: "")
                        }),
                    isWhole: true
                )
            }
        }
    }

    /// One of the three: what it will do, that it does it, and that it is done
    /// or why not. One with nothing to do has no line.
    @ViewBuilder
    private func step(_ state: String, _ words: LoginEndWords.Step) -> some View {
        switch state {
        case SdkSidecarMailEndSkipped:
            EmptyView()
        case SdkSidecarMailEndWorking:
            KitRow(title: words.todo, end: .busy, isWhole: true)
        case SdkSidecarMailEndDone:
            KitRow(title: words.done, end: .choice(isChosen: true), isWhole: true)
        case SdkSidecarMailEndFailed:
            KitRow(title: words.todo, supporting: words.failed, isWhole: true)
        default:
            KitRow(title: words.todo, isWhole: true)
        }
    }
}

enum LoginEndWords {
    struct Step {
        let todo: String
        let done: String
        let failed: String
    }

    static func unsubscribe(_ end: LoginEnd) -> Step {
        .init(
            todo: sidecarText("burner_end_unsubscribe", sidecarName(end.site)),
            done: sidecarText("burner_cleanup_unsubscribed"),
            failed: failure(end.reasonId)
        )
    }

    /// Why the lists weren't left. The address is burned all the same.
    static func failure(_ reasonId: String) -> String {
        switch reasonId {
        case SdkSidecarMailEndReasonNoAnswer:
            return sidecarText("burner_end_unsubscribe_no_answer")
        case SdkSidecarMailEndReasonOffline:
            return sidecarText("burner_end_unsubscribe_offline")
        default:
            return sidecarText("burner_end_unsubscribe_refused")
        }
    }

    static func burn(_ end: LoginEnd) -> Step {
        .init(
            todo: sidecarText("burner_end_burn", burnerAddress(end.address)),
            done: sidecarText("burner_end_burned"),
            failed: sidecarText("burner_end_burn_failed")
        )
    }

    static var trash: Step {
        .init(
            todo: sidecarText("burner_end_delete"),
            done: sidecarText("burner_end_deleted"),
            failed: sidecarText("burner_end_delete_failed")
        )
    }

    /// The address stays, and for which logins.
    static func kept(_ end: LoginEnd) -> String {
        sidecarText(
            "burner_end_kept",
            burnerAddress(end.address),
            end.keptFor.map(sidecarName).formatted(.list(type: .and))
        )
    }

    /// The whole act, only its last part where the address stays, or what is
    /// left of one that stopped.
    static func button(_ end: LoginEnd) -> String {
        if end.task.state != SdkSidecarMailTaskNone, !end.task.isRunning {
            return String(localized: "Try again")
        }
        return end.isBurning ? sidecarText("burner_end_confirm") : sidecarText("burner_end_confirm_kept")
    }
}

/// The logins that were deleted in the last days, folded away.
struct LoginTrash: View {
    let logins: [TrashedLogin]
    let task: BurnerTask
    let onPutBack: (TrashedLogin) -> Void

    @State private var isOpen = false

    var body: some View {
        if !logins.isEmpty {
            KitFold(title: sidecarText("burner_in_trash"), count: logins.count, isOpen: $isOpen) {
                KitRows(rows: logins) { login in
                    KitRow(
                        title: login.name.isEmpty ? burnerAddress(login.address) : login.name,
                        supporting: KitRules.facts([
                            login.name.isEmpty || login.address.isEmpty ? nil : burnerAddress(login.address),
                            login.endsAt.map { sidecarText("burner_login_trash_ends", CategoryWords.date($0)) },
                        ]),
                        end: .act(KitAction(
                            label: sidecarText("burner_put_back"),
                            isEnabled: login.canPutBack && !task.isRunning
                        ) { onPutBack(login) })
                    )
                }
            }
        }
    }
}
