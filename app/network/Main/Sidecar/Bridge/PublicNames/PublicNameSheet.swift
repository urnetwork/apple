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
    let form: PublicNamesScreen.Form
    let controller: PublicNamesController?

    @State private var port: String
    @State private var name: String
    /// from then on the field has what the person typed
    @State private var hasTypedPort = false
    @State private var hasTypedName = false

    init(form: PublicNamesScreen.Form, controller: PublicNamesController?) {
        self.form = form
        self.controller = controller
        _port = State(initialValue: form.portText)
        _name = State(initialValue: form.name)
    }

    private var isIdle: Bool { controller != nil && !form.isWorking }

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
            KitSection {
                TeamField(
                    label: sidecarText("publish_name_field"), text: typedName, kind: .address,
                    error: PublicNamesWords.error(form.nameErrorId), isEnabled: isIdle
                )
                if !form.host.isEmpty {
                    KitNote(text: sidecarAddress(form.host))
                }
            }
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
                        KitOption(id: $0, label: BotWorkWords.duration(seconds: $0 / 1000), isEnabled: isIdle)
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
            KitSection {
                KitNote(text: sidecarText("publish_name_next"))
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
