//
//  NameReport.swift
//  URnetwork
//
//  "Report this name" (DESIGN-UI N6), wherever the name of another network is
//  shown: a sheet of its own. What was sent is thanked for alike for every name.
//

import SwiftUI
import URnetworkSdk

/// A name that the person saw, and where.
struct NameReportSubject: Identifiable, Equatable {
    /// "" to have it typed
    let name: String
    /// an SdkSidecarNameReportPlace*
    let placeId: String

    var id: String { placeId + " " + name }
}

struct NameReportScreen: SidecarScreenValue {
    var version: Int64 = 0
    /// an SdkSidecarNameForm*
    var stateId = SdkSidecarNameFormWriting
    var name = ""
    var isNameFixed = true
    /// SdkSidecarNameReport* values, and the one chosen
    var categoryIds: [String] = []
    var categoryId = ""
    var leftOver: Int64 = 0
    var fieldId = ""
    var fieldErrorId = ""
    var canSend = false
    var errorId = ""

    var isSending: Bool { stateId == SdkSidecarNameFormSending }
    var isSent: Bool { stateId == SdkSidecarNameFormSent }

    func error(of fieldId: String) -> String? {
        self.fieldId == fieldId ? NameWords.error(fieldErrorId) : nil
    }
}

final class NameReportController: SidecarScreenController {
    private let report: SdkSidecarNameReportViewController

    init?(_ api: SdkApi, subject: NameReportSubject) {
        guard let report = api.openSidecarNameReportViewController(
            subject.name, placeId: subject.placeId, locale: NameLocale.now
        ) else { return nil }
        self.report = report
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = report.add(NameReportChanges(changed))
        return { sub?.close() }
    }

    func start() { report.start() }
    func stop() { report.stop() }
    func close() { report.close() }

    func read(after held: NameReportScreen?) -> NameReportScreen? {
        sidecarRead(after: held, from: NameReportScreen(), since: report.getSnapshotSince) { next, snapshot in
            next = NameReportScreen(
                version: snapshot.version, stateId: snapshot.stateId, name: snapshot.name,
                isNameFixed: snapshot.nameFixed, categoryIds: snapshot.categoryIds.map(sidecarStrings) ?? [],
                categoryId: snapshot.categoryId, leftOver: snapshot.leftOver, fieldId: snapshot.fieldId,
                fieldErrorId: snapshot.fieldErrorId, canSend: snapshot.canSend, errorId: snapshot.errorId
            )
            return true
        }
    }

    func set(name: String) { report.setName(name) }
    func set(categoryId: String) { report.setCategory(categoryId) }
    func set(text: String, links: String, email: String, isAccepted: Bool) {
        report.setText(text, links: links, contactEmail: email, accepted: isAccepted)
    }
    func sendReport() { report.send() }
}

/// The controller's listener, on an sdk thread.
private final class NameReportChanges: NSObject, SdkSidecarNameReportViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func nameReportChanged() {
        changed()
    }
}

extension View {
    /// The sheet that reports `subject`, over the page that shows the name.
    func reportsName(_ subject: Binding<NameReportSubject?>) -> some View {
        modifier(NameReportPresentation(subject: subject))
    }

    /// The menu of a leaderboard's row, for a network's name that isn't the
    /// person's own.
    @ViewBuilder
    func reportsName(_ name: String, isOffered: Bool) -> some View {
        if isOffered {
            modifier(NameReportMenu(name: name))
        } else {
            self
        }
    }
}

private struct NameReportMenu: ViewModifier {
    let name: String

    @State private var subject: NameReportSubject?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .contextMenu {
                Button {
                    subject = NameReportSubject(name: name, placeId: SdkSidecarNameReportPlaceLeaderboard)
                } label: {
                    Label {
                        Text(verbatim: sidecarText("name_report"))
                    } icon: {
                        Image(systemName: "flag")
                    }
                }
            }
            .reportsName($subject)
    }
}

/// The quiet link of a page that shows a name and has no menu.
struct NameReportLink: View {
    let name: String
    /// an SdkSidecarNameReportPlace*
    let placeId: String

    @State private var subject: NameReportSubject?

    var body: some View {
        if !name.isEmpty {
            KitButton(
                action: KitAction(label: sidecarText("name_report")) {
                    subject = NameReportSubject(name: name, placeId: placeId)
                },
                weight: .text
            )
            .reportsName($subject)
        }
    }
}

private struct NameReportPresentation: ViewModifier {
    @Binding var subject: NameReportSubject?
    /// what the sheet shows while it slides away
    @State private var last: NameReportSubject?

    func body(content: Content) -> some View {
        content
            .kitOnChange(of: subject) { subject in
                if let subject {
                    last = subject
                }
            }
            .signedInSheet(isPresented: Binding(
                get: { subject != nil },
                set: { isPresented in
                    if !isPresented {
                        subject = nil
                    }
                }
            )) {
                if let shown = subject ?? last {
                    SidecarScreen(on: .signIn { NameReportController($0, subject: shown) }) { screen, controller in
                        NameReportSheet(
                            screen: screen ?? NameReportScreen(name: shown.name, isNameFixed: !shown.name.isEmpty),
                            controller: controller, close: { subject = nil }
                        )
                    }
                }
            }
    }
}

private struct NameReportSheet: View {
    let screen: NameReportScreen
    let controller: NameReportController?
    let close: () -> Void

    @State private var name = ""
    @State private var text = ""
    @State private var links = ""
    @State private var email = ""
    @State private var isAccepted = false

    private var isEnabled: Bool { !screen.isSending && controller != nil }

    var body: some View {
        KitSheet(heading: sidecarText("name_report")) {
            if screen.isSent {
                KitPlainText(text: sidecarText("name_report_sent"))
                    .padding(.top, KitSpace.gap(.block))
                    .onAppear { KitAnnouncement.say(sidecarText("name_report_sent")) }
            } else {
                form
            }
        } foot: {
            if screen.isSent {
                KitButton(
                    action: KitAction(label: String(localized: "Done"), run: close), weight: .primary, isFullWidth: true
                )
            } else {
                foot
            }
        }
        .onChange(of: name) { controller?.set(name: $0) }
        .kitOnChange(of: text) { _ in changed() }
        .kitOnChange(of: links) { _ in changed() }
        .kitOnChange(of: email) { _ in changed() }
        .kitOnChange(of: isAccepted) { _ in changed() }
    }

    @ViewBuilder
    private var form: some View {
        KitSection {
            if screen.isNameFixed {
                KitGroup { KitCardText(text: NameWords.name(screen.name), isLarge: true) }
            } else {
                NameField(
                    label: sidecarText("name_report_name"), text: $name, kind: .name, error: screen.error(of: "name"),
                    isEnabled: isEnabled
                )
            }
        }
        KitSection(title: sidecarText("name_report_what")) {
            KitGroup {
                ForEach(categories) { category in
                    KitRow(
                        title: category.label, end: .choice(isChosen: category.id == screen.categoryId),
                        isEnabled: isEnabled, isWhole: true, action: { controller?.set(categoryId: category.id) }
                    )
                }
            }
        }
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.m) {
                NameField(
                    label: sidecarText("name_report_text"), text: $text, kind: .sentences, isEnabled: isEnabled
                )
                NameLeftOver(count: screen.leftOver)
                NameField(
                    label: sidecarText("name_links"), text: $links, kind: .links, error: screen.error(of: "links"),
                    isEnabled: isEnabled
                )
                NameField(
                    label: sidecarText("name_report_email"), text: $email, kind: .email,
                    error: screen.error(of: "contact_email"), isEnabled: isEnabled
                )
            }
        }
        NameDisclosure(isAccepted: $isAccepted, isEnabled: isEnabled)
    }

    private var foot: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitNote(text: sidecarText("name_report_line"))
            if let error = NameWords.error(screen.errorId) {
                KitNote(text: error, tone: .caution)
                    .onAppear { KitAnnouncement.say(error) }
            }
            KitButtonPair(
                secondary: KitAction(label: String(localized: "Cancel"), run: close),
                primary: KitAction(
                    label: sidecarText("name_report_send"), isEnabled: screen.canSend && isEnabled
                ) { controller?.sendReport() },
                isBusy: screen.isSending
            )
        }
    }

    private var categories: [KitOption<String>] {
        screen.categoryIds.compactMap { id in NameWords.category(id).map { KitOption(id: id, label: $0) } }
    }

    private func changed() {
        controller?.set(text: text, links: links, email: email, isAccepted: isAccepted)
    }
}
