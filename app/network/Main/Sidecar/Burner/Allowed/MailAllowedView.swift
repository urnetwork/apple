//
//  MailAllowedView.swift
//  URnetwork
//
//  A domain whose mail server can't be authenticated: the question for how long
//  mail may go there, and the list of those that are allowed among Burner's
//  settings.
//

import SwiftUI
import URnetworkSdk

enum MailAllowedWords {
    static func until(_ endsAt: Date?) -> String {
        endsAt.map { sidecarText("burner_allowed_until", $0.formatted(date: .abbreviated, time: .shortened)) }
            ?? sidecarText("burner_allowed_no_end")
    }

    /// What the last act on a domain came to, nil for nothing to say. An answer
    /// that never came isn't a failure: the list says what stands.
    static func task(_ task: BurnerTask) -> String? {
        task.words(unknown: sidecarText("burner_group_write_unknown")) { errorId in
            errorId == SdkSidecarMailErrorAllowedFull ? sidecarText("burner_allowed_full") : burnerRefusal(errorId)
        }
    }

    /// Under a domain in the list.
    static func row(_ domain: MailAllowedScreen.Domain) -> String {
        [until(domain.endsAt), task(domain.task)].compactMap { $0 }.joined(separator: "\n")
    }
}

/// In Burner's settings: the domains that are allowed, each with its end. With
/// none nothing stands here. Where they couldn't be read it says so, since that
/// isn't none.
struct MailAllowedSection: View {
    /// how the page itself stands: it isn't locked twice
    let page: KitShown

    var body: some View {
        SidecarScreen(isPart: true, open: MailAllowedController.init) { screen, controller in
            // always there: a part without a view never appears, and its
            // controller would not start
            VStack(alignment: .leading, spacing: 0) {
                if let screen, Self.isDrawn(screen.shown, on: page) {
                    MailAllowedRows(screen: screen, controller: controller)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func isDrawn(_ shown: KitShown, on page: KitShown) -> Bool {
        switch shown.body {
        case .skeleton, .empty: return false
        case .locked, .notAllowed: return shown.body != page.body
        default: return true
        }
    }
}

private struct MailAllowedRows: View {
    let screen: MailAllowedScreen
    let controller: MailAllowedController?

    var body: some View {
        KitSection(
            title: sidecarText("burner_allowed_domains"),
            note: screen.shown.body == .content ? sidecarText("burner_allowed_domains_note") : nil
        ) {
            KitRead(
                shown: screen.shown,
                words: burnerReadWords(
                    screen.shown, empty: "",
                    unavailable: String(localized: "Couldn't load. Check your connection and try again.")
                ),
                isInCard: true,
                onRetry: { controller?.retry() }
            ) {
                KitRows(rows: screen.domains) { domain in
                    KitRow(
                        title: burnerAddress(domain.domain),
                        supporting: MailAllowedWords.row(domain),
                        end: domain.task.isRunning
                            ? .busy
                            : .act(KitAction(
                                label: sidecarText("burner_allowed_end"), isEnabled: domain.canEnd
                            ) { controller?.end(domain.domain) }),
                        isWhole: true
                    )
                }
            }
        }
    }
}

/// Under a domain that a message didn't go to: to allow it, or, once it is
/// allowed, to write to its people again.
struct MailAllowAct: View {
    let domain: String
    let isAllowed: Bool
    let onAsk: () -> Void
    let onWrite: () -> Void

    var body: some View {
        KitButton(
            action: isAllowed
                ? KitAction(label: sidecarText("burner_allow_domain_write", burnerAddress(domain)), run: onWrite)
                : KitAction(label: sidecarText("burner_allow_domain", burnerAddress(domain)), run: onAsk),
            weight: .text
        )
    }
}

/// For how long mail may go to a domain although its server can't be
/// authenticated. The days are the page's, so that a sheet opened anew after
/// the approval asks for the same.
struct MailAllowSheet: View {
    @Environment(\.dismiss) private var dismiss

    let domain: String
    let screen: MailAllowedScreen
    let controller: MailAllowedController?
    @Binding var days: Int64

    private var asked: MailAllowedScreen.Domain? {
        screen.asked.flatMap { $0.names(domain) ? $0 : nil }
    }

    private var said: String? { asked.flatMap { MailAllowedWords.task($0.task) } }

    var body: some View {
        let label = sidecarText("burner_allow_domain", burnerAddress(domain))
        KitSheet(heading: label, request: AnyHashable(domain)) {
            KitSection {
                KitPlainText(text: sidecarText("burner_allow_domain_body", burnerAddress(domain)))
            }
            // of now: it is the end of a day, and the sheet may stand over midnight
            KitSection(note: controller?.end(ofDays: days).map(MailAllowedWords.until)) {
                KitChoice(
                    label: String(localized: "Expires"),
                    options: MailAllowedController.days.map { KitOption(id: $0, label: TeamWords.days($0)) },
                    selected: days,
                    onSelect: { days = $0 }
                )
                .disabled(asked?.task.isRunning == true)
            }
        } foot: {
            VStack(spacing: KitSpace.s) {
                if let said {
                    BurnerLine(text: said, tone: .caution)
                } else if asked == nil, screen.shown.body != .skeleton, screen.shown.body != .content,
                          screen.shown.body != .empty {
                    // nothing can be allowed while this device's choices can't be reached
                    BurnerLine(text: sidecarText("burner_unavailable"), tone: .caution)
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { dismiss() },
                    primary: KitAction(
                        label: label, isEnabled: controller != nil && asked?.canAllow == true, needsAll: true
                    ) { controller?.allow(domain, days: days) },
                    isBusy: asked?.task.isRunning == true
                )
            }
        }
        .kitOnChange(of: said ?? "") { words in
            if !words.isEmpty {
                KitAnnouncement.say(words)
            }
        }
    }
}
