//
//  ProviderKeysView.swift
//  URnetwork
//
//  The person's own provider keys: their part of Account › Plans, and a key's
//  page with its month, its models, what may use it and what it was used for.
//

import SwiftUI
import URnetworkSdk

/// The keys under the plans: a row for each provider, and one that adds an
/// address.
struct ProviderKeysSection: View {
    @Environment(\.sidecarBesideId) private var besideId

    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?
    let onOpen: (_ keyId: String) -> Void

    private var isFree: Bool { controller != nil && screen.step == nil }

    var body: some View {
        KitSection(title: sidecarText("provider_keys_title"), note: sidecarText("provider_keys_about")) {
            // a key's own page beside it says them
            if besideId == nil || besideId == SdkSidecarPersonalPlanGoogle {
                ProviderKeyNotices(screen: screen, controller: controller)
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("provider_keys_failed"), failed: sidecarText("provider_keys_failed")),
                skeletonCount: 5,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {}
            if screen.shown.body == .content {
                KitGroup {
                    ForEach(screen.keys, content: row)
                    if screen.canAddAddress {
                        KitRow(title: sidecarText("provider_keys_add_address"), end: .go(), isEnabled: isFree) {
                            controller?.addAddress()
                        }
                    }
                }
            }
        }
    }

    private func row(_ key: ProviderKeysScreen.Key) -> some View {
        KitRow(
            title: sidecarName(key.name),
            supporting: ProviderKeysWords.row(key),
            end: key.canConnect
                ? .act(KitAction(label: sidecarText("plans_connect"), isEnabled: isFree) { controller?.connect(key) })
                : ProviderKeysWords.needsPerson(key) ? .goStatus(.caution, "") : .go(),
            isSelected: key.id == besideId,
            isEnabled: isFree,
            pill: ModelTierWords.pill(key.tierId),
            action: key.canConnect ? nil : { onOpen(key.id) }
        )
    }
}

/// What the last act came to, until the person has read it: why it wasn't
/// done, or that a key that went still works.
private struct ProviderKeyNotices: View {
    @Environment(\.openURL) private var openURL

    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?

    var body: some View {
        if let removed = screen.removed {
            let words = sidecarText("provider_keys_removed", sidecarName(removed.name))
            KitMessage(text: words, action: action(removed), isInCard: true)
                .onAppear { KitAnnouncement.say(words) }
        }
        if let failed = screen.failed {
            let name = screen.keys.first { $0.id == failed.keyId }?.name ?? ""
            let words = ProviderKeysWords.error(failed.id, name: name, most: screen.mostAddressCount)
            KitMessage(
                text: words,
                action: KitAction(label: String(localized: "Got it")) { controller?.clearError() },
                isInCard: true
            )
            .onAppear { KitAnnouncement.say(words) }
            ProviderSaid(name: name, text: failed.providerText)
                .padding(.top, KitSpace.s)
        }
    }

    /// The provider's own page of keys, where the person can delete it.
    private func action(_ removed: ProviderKeysScreen.Removed) -> KitAction {
        guard let page = URL(string: removed.keyPageUrl), page.scheme == "https" else {
            return KitAction(label: String(localized: "Got it")) { controller?.clearError() }
        }
        return KitAction(label: sidecarText("provider_key_open", sidecarName(removed.name))) {
            openURL(page)
            controller?.clearError()
        }
    }
}

/// A key's page by itself, for what leads to one key: the models, or a run
/// that stopped at it.
struct ProviderKeyView: View {
    let keyId: String
    let onExits: (_ keyId: String) -> Void

    var body: some View {
        SidecarScreen(open: { ProviderKeysController($0) }) { screen, controller in
            ProviderKeyPage(
                keyId: keyId, screen: screen ?? ProviderKeysScreen(), controller: controller, onExits: onExits
            )
            .modifier(ProviderKeyStepping(screen: screen, controller: controller))
        }
        // its controller has this key open, and another page's another
        .environment(\.sidecarPages, nil)
    }
}

struct ProviderKeyPage: View {
    @State private var isAllTime = false

    let keyId: String
    let screen: ProviderKeysScreen
    let controller: ProviderKeysController?
    let onExits: (_ keyId: String) -> Void

    /// The controller that is to open the key: it opens one that it has read,
    /// and one that opened after a time away has none open.
    private var opening: ObjectIdentifier? {
        screen.shown.body == .content && listed != nil ? controller.map { ObjectIdentifier($0) } : nil
    }

    private var isFree: Bool { controller != nil && screen.step == nil }
    private var page: ProviderKeysScreen.Page? { screen.page?.key.id == keyId ? screen.page : nil }
    /// As the list has it, also while none is connected.
    private var listed: ProviderKeysScreen.Key? { screen.keys.first { $0.id == keyId } }
    private var name: String { page?.key.name ?? listed?.name ?? screen.removed?.name ?? "" }

    var body: some View {
        KitScreen(
            title: name.isEmpty
                ? sidecarText("provider_keys_title") : sidecarText("provider_key_title", sidecarName(name)),
            menu: page.map { menu($0.key) } ?? []
        ) {
            if screen.failed != nil || screen.removed != nil {
                KitSection { ProviderKeyNotices(screen: screen, controller: controller) }
            }
            KitRead(
                shown: screen.shown,
                words: .page(empty: sidecarText("provider_keys_failed"), failed: sidecarText("provider_keys_failed")),
                onRetry: { controller?.refresh() }
            ) {}
                .padding(.top, KitSpace.gap(.block))
            if screen.shown.body == .content {
                if let page {
                    content(page)
                } else if let listed, listed.canConnect {
                    KitPageNote(sidecarText("provider_keys_about"))
                    KitButton(
                        action: KitAction(label: sidecarText("plans_connect"), isEnabled: isFree) {
                            controller?.connect(listed)
                        },
                        weight: .primary, isFullWidth: true
                    )
                    .padding(.top, KitSpace.gap(.block))
                } else if listed == nil, screen.removed == nil {
                    KitSection { KitMessage(text: sidecarText("picker_group_gone"), isInCard: true) }
                }
            }
        }
        .task(id: opening) {
            if opening != nil, page == nil {
                controller?.openKey(keyId)
            }
        }
    }

    private func menu(_ key: ProviderKeysScreen.Key) -> [KitAction] {
        [
            key.canReplace
                ? KitAction(label: sidecarText("plans_replace"), isEnabled: isFree) { controller?.replace(key) } : nil,
            key.canCheck
                ? KitAction(label: sidecarText("compute_pay_check"), isEnabled: isFree) { controller?.checkAgain(key) }
                : nil,
            key.canRemove
                ? KitAction(label: String(localized: "Remove"), isDanger: true, isEnabled: isFree) {
                    controller?.remove(key)
                } : nil,
        ].compactMap { $0 }
    }

    @ViewBuilder
    private func content(_ page: ProviderKeysScreen.Page) -> some View {
        let key = page.key
        ForEach(key.noticeIds, id: \.self) { noticeId in
            KitSection {
                ProviderKeyNotice(noticeId: noticeId, key: key, isFree: isFree, controller: controller)
            }
        }
        month(key)
        if !page.models.isEmpty {
            KitSection(
                title: sidecarText("models_title"),
                action: key.canChoose
                    ? KitAction(label: sidecarText("provider_key_choose"), isEnabled: isFree) { controller?.choose(key) }
                    : nil
            ) {
                KitGroup {
                    ForEach(page.models) {
                        KitRow(title: $0.title, supporting: ProviderKeysWords.price($0.price), isWhole: true)
                    }
                }
            }
        }
        if !page.apps.isEmpty {
            let needsLimit = page.apps.contains { $0.isHere && !$0.isAllowed && !$0.canAllow }
            KitSection(
                title: sidecarText("programs_section_other"),
                note: needsLimit
                    ? sidecarText("provider_key_error_needs_limit") : sidecarText("provider_key_apps_note")
            ) {
                KitGroup {
                    ForEach(page.apps) { app($0, of: key) }
                }
            }
        }
        usage(page)
        KitSection {
            KitGroup {
                KitRow(title: sidecarText("models_exits_title"), end: .go()) { onExits(key.id) }
                KitRow(title: sidecarText("provider_key_sees", sidecarName(key.name)), end: .go(), isEnabled: isFree) {
                    controller?.readTerms(key)
                }
            }
        }
    }

    private func month(_ key: ProviderKeysScreen.Key) -> some View {
        let limit = key.isUnlimited ? String(localized: "No limit") : ProviderKeysWords.money(key.limitNanoUsd)
        return KitSection {
            KitGroup {
                KitRow(
                    title: sidecarText("skills_spent"),
                    end: .value(key.spentNanoUsd.map(ProviderKeysWords.about) ?? sidecarText("provider_key_unknown"))
                )
                KitRow(
                    title: sidecarText("skills_limit"),
                    end: key.canChoose ? .go(limit) : .value(limit),
                    isEnabled: isFree,
                    action: key.canChoose ? { controller?.choose(key) } : nil
                )
            }
            if key.unsettledNanoUsd != 0 {
                KitNote(text: sidecarText("provider_key_unsettled", ProviderKeysWords.money(key.unsettledNanoUsd)))
            }
            if !key.isUnlimited {
                KitNote(text: sidecarText("provider_key_limit_exact", sidecarName(key.name)))
            }
        }
    }

    /// Another computer's switch is turned there.
    private func app(_ app: ProviderKeysScreen.App, of key: ProviderKeysScreen.Key) -> some View {
        KitRow(
            title: ProviderKeysWords.app(app),
            end: app.isHere
                ? .toggle(isOn: app.isAllowed) { controller?.setAllowed(key, app, $0) }
                : .value(app.isAllowed ? String(localized: "On") : String(localized: "Off")),
            isEnabled: !app.isHere || isFree && (app.isAllowed || app.canAllow),
            isWhole: true
        )
    }

    /// One that couldn't be read isn't "Not used yet".
    private func usage(_ page: ProviderKeysScreen.Page) -> some View {
        KitSection(title: sidecarText("provider_key_usage")) {
            KitRead(
                shown: page.usageShown,
                words: .page(
                    empty: sidecarText("provider_key_usage_none"), failed: sidecarText("provider_key_usage_failed")
                ),
                skeletonCount: 2,
                isInCard: true,
                onRetry: { controller?.refresh() }
            ) {}
            if page.usageShown.body == .content {
                KitChoice(
                    label: sidecarText("provider_key_usage"),
                    options: [
                        KitOption(id: false, label: sidecarText("provider_key_this_month")),
                        KitOption(id: true, label: sidecarText("compute_window_all")),
                    ],
                    selected: isAllTime
                ) { isAllTime = $0 }
                KitGroup {
                    ForEach(page.usage) { usage in
                        let use = isAllTime ? usage.allTime : usage.month
                        KitRow(
                            title: usage.name,
                            supporting: ProviderKeysWords.tokens(use, notReportedCount: usage.notReportedCount),
                            end: .value(ProviderKeysWords.about(use.nanoUsd)),
                            isWhole: true
                        )
                    }
                }
            }
        }
    }
}

/// One thing that the person is to know of a key, with what they can do about
/// it.
struct ProviderKeyNotice: View {
    let noticeId: String
    let key: ProviderKeysScreen.Key
    let isFree: Bool
    let controller: ProviderKeysController?

    var body: some View {
        switch noticeId {
        case SdkSidecarProviderKeyNoticeTypeAgain:
            KitAttention(title: sidecarText("provider_key_type_again"), actions: [replace])
        case SdkSidecarProviderKeyNoticeRefused:
            KitAttention(title: sidecarText("provider_key_refused", sidecarName(key.name)), actions: [replace])
        case SdkSidecarProviderKeyNoticeChoices:
            KitAttention(
                title: sidecarText("provider_key_choices"), message: Self.unconfirmed(key), actions: [keepChoices],
                refuse: KitAction(label: sidecarText("provider_key_choices_strict"), isEnabled: isFree) {
                    controller?.answerChoices(key, keeps: false)
                }
            )
        case SdkSidecarProviderKeyNoticeFormer:
            KitAttention(
                title: sidecarText("provider_key_former", sidecarName(key.name)),
                actions: [
                    replace,
                    KitAction(label: sidecarText("provider_key_former_keep"), isEnabled: isFree) { controller?.keep(key) },
                ]
            )
        case SdkSidecarProviderKeyNoticeWaiting:
            KitMessage(text: sidecarText("plans_waiting_for_copy"), isInCard: true)
        case SdkSidecarProviderKeyNoticeUnchecked:
            KitMessage(
                text: sidecarText("provider_key_unchecked"),
                action: key.canCheck
                    ? KitAction(label: sidecarText("compute_pay_check"), isEnabled: isFree) { controller?.checkAgain(key) }
                    : nil,
                isInCard: true
            )
        case SdkSidecarProviderKeyNoticeOpen:
            KitMessage(text: sidecarText("provider_key_open_address"), isInCard: true)
        case SdkSidecarProviderKeyNoticeUnpriced:
            KitMessage(
                text: sidecarText("provider_key_unpriced"),
                action: key.canChoose
                    ? KitAction(label: sidecarText("provider_key_choose"), isEnabled: isFree) { controller?.choose(key) }
                    : nil,
                isInCard: true
            )
        default:
            EmptyView()
        }
    }

    private var replace: KitAction {
        KitAction(label: sidecarText("plans_replace"), isEnabled: isFree && key.canReplace) { controller?.replace(key) }
    }

    /// What a device that was removed wrote counts from then on, so that it is
    /// read first.
    var keepChoices: KitAction {
        KitAction(label: sidecarText("provider_key_choices_keep"), isEnabled: isFree, needsAll: true) {
            controller?.answerChoices(key, keeps: true)
        }
    }

    static func unconfirmed(_ key: ProviderKeysScreen.Key) -> String? {
        KitRules.facts([
            ProviderKeysWords.limit(isUnlimited: key.isUnconfirmedUnlimited, nanoUsd: key.unconfirmedLimitNanoUsd),
            sidecarText("models_allow_some", key.unconfirmedModelCount),
        ])
    }
}
