//
//  PublicNameSheet.swift
//  URnetwork
//
//  Giving a port a public name, and the question before one ends. The yes names
//  what was on the screen (its digest), so nothing newer is published.
//

import SwiftUI
import URnetworkSdk

struct PublicNameSheet: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.sidecarSignIn) private var signIn

    let form: PublicNamesScreen.Form
    let controller: PublicNamesController?
    /// the page that adds a domain of the network's own
    let openDomains: () -> Void
    /// signing out ends no name, so the sheet can offer a new sign-in
    let canSignOut: Bool
    /// whose program a name of an enclave leads to, nil for another computer
    let cloudNote: String?

    @State private var confirmation: KitConfirmation?
    @State private var port: String
    @State private var name: String
    /// from then on the field has what the person typed
    @State private var hasTypedPort = false
    @State private var hasTypedName = false

    init(
        form: PublicNamesScreen.Form, controller: PublicNamesController?, canSignOut: Bool, cloudNote: String?,
        openDomains: @escaping () -> Void
    ) {
        self.form = form
        self.controller = controller
        self.canSignOut = canSignOut
        self.cloudNote = cloudNote
        self.openDomains = openDomains
        _port = State(initialValue: form.portText)
        _name = State(initialValue: form.name)
    }

    private var isIdle: Bool { controller != nil && !form.isWorking }
    private var isOwn: Bool { !form.domain.isEmpty }

    var body: some View {
        KitSheet(heading: sidecarText("publish_name_give"), request: PublicNamesWords.asked(form)) {
            KitSection {
                if form.isPortFixed {
                    KitGroup {
                        KitFacts(facts: [KitFact(
                            label: sidecarText("publish_name_port"),
                            value: KitRules.facts([
                                sidecarAddress(form.portText), PublicNamesWords.service(form.service),
                            ]) ?? form.portText
                        )])
                    }
                    if let error = PublicNamesWords.portError(form.portErrorId) {
                        KitNote(text: error)
                    }
                } else {
                    TeamField(
                        label: sidecarText("publish_name_port"), text: typedPort, kind: .number,
                        error: PublicNamesWords.portError(form.portErrorId), isEnabled: isIdle
                    )
                    if !form.portText.isEmpty, form.portErrorId.isEmpty, !form.isReading {
                        KitNote(text: PublicNamesWords.service(form.service))
                    }
                }
            }
            domain
            KitSection {
                TeamField(
                    label: sidecarText("publish_name_field"), text: typedName, kind: .address,
                    error: PublicNamesWords.error(form.nameErrorId), isEnabled: isIdle
                )
                if !form.host.isEmpty {
                    KitNote(text: sidecarAddress(form.host))
                }
                if isOwn, !form.alsoHost.isEmpty {
                    KitNote(text: sidecarText("publish_name_also", sidecarAddress(form.alsoHost)))
                }
            }
            if isOwn {
                way
            }
            KitPageNote(cloudNote)
            KitSection(title: sidecarText("go_app_publish_who")) {
                KitChoice(
                    label: sidecarText("go_app_publish_who"),
                    options: form.audienceIds.map {
                        KitOption(id: $0, label: PublicNamesWords.audience($0), isEnabled: isIdle)
                    },
                    selected: form.audienceId
                ) { controller?.set(audienceId: $0, durationMillis: form.durationMillis) }
            }
            KitSection(title: sidecarText("go_app_publish_long")) {
                KitChoice(
                    label: sidecarText("go_app_publish_long"),
                    options: form.durationsMillis.map {
                        KitOption(id: $0, label: PublicNamesWords.duration($0), isEnabled: isIdle)
                    },
                    selected: form.durationMillis
                ) { controller?.set(audienceId: form.audienceId, durationMillis: $0) }
            }
            if form.isForStrangers {
                KitSection {
                    KitNote(text: sidecarText("publish_name_strangers"), tone: .caution)
                }
            }
            if form.showsNetwork {
                KitSection {
                    KitNote(text: sidecarText("publish_name_network_shown", sidecarAddress(form.networkHost)))
                }
            }
            if isOwn {
                shown
            }
            KitSection {
                KitNote(text: PublicNamesWords.next(form))
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                KitOutcome(PublicNamesWords.outcome(form))
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !form.isWorking) {
                        controller?.closeForm()
                    },
                    primary: KitAction(
                        label: sidecarText("go_app_publish"), isEnabled: form.canPublish && isIdle, needsAll: true
                    ) { controller?.publish(form) },
                    isBusy: form.isWorking
                )
            }
        }
        .interactiveDismissDisabled(form.isWorking)
        .kitConfirmation($confirmation)
        // what the sdk filled in, until the person types
        .kitOnChange(of: form.portText) { text in
            if !hasTypedPort {
                port = text
            }
        }
        .kitOnChange(of: form.name) { text in
            if !hasTypedName {
                name = text
            }
        }
    }

    /// A name of ours, or one of the network's own domains.
    @ViewBuilder
    private var domain: some View {
        if !form.domains.isEmpty {
            KitSection(title: sidecarText("publish_name_domain")) {
                KitChoice(
                    label: sidecarText("publish_name_domain"),
                    options: [KitOption(id: "", label: sidecarAddress(form.networkHost), isEnabled: isIdle)]
                        + form.domains.map { KitOption(id: $0, label: sidecarAddress($0), isEnabled: isIdle) },
                    selected: form.domain
                ) {
                    // the name begins anew with it
                    hasTypedName = false
                    controller?.set(domain: $0)
                }
            }
        } else if PublicNamesWords.addsDomain(form) {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("publish_name_domain_add"),
                        end: .go(),
                        isEnabled: isIdle,
                        action: {
                            controller?.closeForm()
                            openDomains()
                        }
                    )
                }
            }
        } else if let reason = PublicNamesWords.noDomains(form) {
            KitSection {
                KitNote(text: reason)
                if form.domainsReasonId == SdkSidecarPublishNameDomainsUnread {
                    KitButton(
                        action: KitAction(label: String(localized: "Retry"), isEnabled: isIdle) {
                            controller?.refresh()
                        },
                        weight: .text
                    )
                } else if form.domainsReasonId == SdkSidecarPublishNameDomainsSignIn, canSignOut, let signIn {
                    // the new sign-in opens every page anew, and this sheet reads the domains then
                    KitButton(
                        action: KitAction(label: String(localized: "Sign in"), isEnabled: isIdle) {
                            confirmation = signIn.again
                        },
                        weight: .text
                    )
                }
            }
        }
    }

    /// How the domain's DNS leads here, and who can get certificates then. The note
    /// always shows: with one of the two it is a caution.
    private var way: some View {
        KitSection(title: sidecarText("publish_name_way")) {
            if 1 < form.wayIds.count {
                KitChoice(
                    label: sidecarText("publish_name_way"),
                    options: form.wayIds.map {
                        KitOption(id: $0, label: PublicNamesWords.way($0), isEnabled: isIdle)
                    },
                    selected: form.wayId
                ) { controller?.set(wayId: $0) }
            } else {
                KitGroup {
                    KitRow(title: PublicNamesWords.way(form.wayId), isWhole: true)
                }
            }
            if let note = PublicNamesWords.wayNote(form) {
                KitNote(text: note.text, tone: note.tone)
            }
        }
    }

    /// What of an own address stays public for good, and whose terms Publish agrees
    /// to. Only the person agrees to them.
    @ViewBuilder
    private var shown: some View {
        if !form.host.isEmpty {
            KitSection {
                KitNote(text: sidecarText("publish_name_own_shown", sidecarAddress(form.host)))
            }
        }
        if !form.termsUrl.isEmpty {
            KitSection {
                KitNote(text: sidecarText("publish_name_own_terms"))
                if let terms = PublicNamesWords.terms(form) {
                    KitButton(action: KitAction(label: terms.label) { openURL(terms.url) }, weight: .text)
                } else {
                    KitNote(text: sidecarAddress(form.termsUrl))
                }
            }
        }
    }

    private var typedPort: Binding<String> {
        Binding(get: { port }, set: { text in
            guard text != port else { return }
            hasTypedPort = true
            port = text
            controller?.setPort(text)
        })
    }

    private var typedName: Binding<String> {
        Binding(get: { name }, set: { text in
            guard text != name else { return }
            hasTypedName = true
            name = text
            controller?.setName(text)
        })
    }
}

/// What ends at once for whoever uses a name: the name itself, or its link.
enum PublicNameAct {
    case stop
    case newLink

    func isOffered(for name: PublicNamesScreen.Name) -> Bool {
        switch self {
        case .stop: return name.canStop
        case .newLink: return name.canNewLink
        }
    }

    func title(_ name: PublicNamesScreen.Name) -> String {
        switch self {
        case .stop: return sidecarText("publish_name_stop_title", sidecarAddress(name.host))
        case .newLink: return sidecarText("publish_name_new_link_title", sidecarAddress(name.host))
        }
    }

    var line: String {
        switch self {
        case .stop: return sidecarText("publish_name_stop_line")
        case .newLink: return sidecarText("publish_name_new_link_line")
        }
    }

    var label: String {
        switch self {
        case .stop: return sidecarText("publish_name_stop")
        case .newLink: return sidecarText("publish_name_new_link")
        }
    }
}

/// Asks before it: neither needs an approval, and neither can be taken back.
struct PublicNameQuestionSheet: View {
    let name: PublicNamesScreen.Name
    let act: PublicNameAct
    let controller: PublicNamesController?
    let onClose: () -> Void

    var body: some View {
        KitSheet(heading: act.title(name), request: AnyHashable("\(act):\(name.id)")) {
            KitSection {
                KitPlainText(text: act.line)
            }
        } foot: {
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: onClose),
                primary: KitAction(
                    label: act.label, isDanger: act == .stop,
                    isEnabled: controller != nil && act.isOffered(for: name), needsAll: true
                ) {
                    switch act {
                    case .stop: controller?.stop(name)
                    case .newLink: controller?.newLink(name)
                    }
                    onClose()
                }
            )
        }
        .presentationDetents([.medium, .large])
    }
}
