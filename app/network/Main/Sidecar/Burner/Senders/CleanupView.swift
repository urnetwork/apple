//
//  CleanupView.swift
//  URnetwork
//
//  The Block Wizard (DESIGN-UI B23), one sender after another and then every
//  choice (B24), and Block sender for one message's (B26). Nothing is blocked
//  before Done, or before Block of one sender.
//

import SwiftUI
import URnetworkSdk

struct CleanupView: View {
    let place: CleanupPlace
    let open: SidecarOpen<BurnerRoute>

    var body: some View {
        SidecarScreen(open: { CleanupController($0, place: place) }) { screen, controller in
            CleanupPage(screen: screen, controller: controller, isOneSender: place.isOneSender, open: open)
        }
    }
}

private struct CleanupPage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let screen: CleanupScreen?
    let controller: CleanupController?
    let isOneSender: Bool
    let open: SidecarOpen<BurnerRoute>

    private var shown: KitShown { screen?.shown ?? .loading }

    private var history: KitAction {
        KitAction(label: sidecarText("burner_cleanup_history")) { open(.blocked) }
    }

    var body: some View {
        KitScreen(
            title: isOneSender ? sidecarText("burner_cleanup_sender") : sidecarText("burner_cleanup_title"),
            action: later,
            menu: isOneSender ? [] : [history]
        ) {
            if let said = screen.flatMap({ SenderWords.task($0.task) }) {
                KitNote(text: said)
                    .padding(.top, KitSpace.gap(.tight))
            }
            if shown.body == .empty {
                // for one sender: they are decided on already, or a cleanup
                // isn't finished
                nothing
            } else {
                KitRead(
                    shown: shown,
                    words: burnerReadWords(shown, empty: sidecarText("burner_cleanup_empty")),
                    onRetry: { controller?.retry() }
                ) {
                    if let screen {
                        content(screen)
                    }
                }
                .padding(.top, shown.body == .content ? 0 : KitSpace.gap(.block))
            }
        }
        .burnerFoot(isShown: shown.body == .content && hasFoot) {
            if let screen {
                foot(screen)
            }
        }
    }

    /// The third choice of a card, away from the two it is about.
    private var later: KitAction? {
        guard let screen, let card = screen.card, shown.body == .content,
              screen.page == SdkSidecarMailCleanupPageCard else { return nil }
        return choice(SdkSidecarMailCleanupLater, card, screen)
    }

    private var hasFoot: Bool {
        switch screen?.page {
        case SdkSidecarMailCleanupPageCard, SdkSidecarMailCleanupPageSender:
            return screen?.card != nil
        case SdkSidecarMailCleanupPageSummary, SdkSidecarMailCleanupPageDone:
            return true
        default:
            return false
        }
    }

    private var nothing: some View {
        KitSection {
            KitMessage(text: sidecarText("burner_cleanup_empty"), action: isOneSender ? history : nil)
        }
    }

    @ViewBuilder
    private func content(_ screen: CleanupScreen) -> some View {
        switch screen.page {
        case SdkSidecarMailCleanupPageCard, SdkSidecarMailCleanupPageSender:
            if let card = screen.card {
                CleanupCard(
                    card: card,
                    screen: screen,
                    isOneSender: screen.page == SdkSidecarMailCleanupPageSender
                )
                .id(card.id)
                .modifier(CleanupSwipes(isEnabled: !isOneSender && !screen.isBusy) { isKept in
                    controller?.choose(isKept ? SdkSidecarMailCleanupKeep : card.primary, for: card.id)
                })
            }
        case SdkSidecarMailCleanupPageSummary:
            summary(screen)
        case SdkSidecarMailCleanupPageDone:
            KitSection {
                KitMessage(
                    text: sidecarText("burner_cleanup_cleaned", screen.blockedCount.formatted()),
                    action: history
                )
            }
        default:
            nothing
        }
    }

    /// Every choice, to look at and change, before anything is blocked.
    @ViewBuilder
    private func summary(_ screen: CleanupScreen) -> some View {
        KitSection {
            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: sidecarText(
                    "burner_cleanup_summary",
                    screen.blockedCount.formatted(),
                    screen.keptCount.formatted(),
                    screen.laterCount.formatted()
                ))
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                if 0 < screen.unsubscribingCount {
                    KitNote(text: sidecarText("burner_cleanup_background", screen.unsubscribingCount.formatted()))
                }
                KitNote(text: sidecarText("burner_cleanup_refusal"))
            }
        }
        KitSection {
            KitRows(rows: screen.cards) { card in
                KitRow(
                    title: card.name,
                    end: .go(SenderWords.choice(card.choice)),
                    action: { controller?.edit(card.id) }
                )
            }
        }
    }

    /// The one step on from what shows, in reach of the thumb.
    @ViewBuilder
    private func foot(_ screen: CleanupScreen) -> some View {
        switch screen.page {
        case SdkSidecarMailCleanupPageCard:
            if let card = screen.card {
                VStack(spacing: KitSpace.xs) {
                    KitButtonPair(
                        secondary: choice(SdkSidecarMailCleanupKeep, card, screen),
                        primary: choice(card.primary, card, screen)
                    )
                    if screen.canGoBack {
                        KitButton(
                            action: KitAction(label: String(localized: "Back")) { controller?.back() },
                            weight: .text
                        )
                    }
                }
            }
        case SdkSidecarMailCleanupPageSender:
            if let card = screen.card {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { open.close() },
                    primary: KitAction(label: SenderWords.choice(card.primary), isEnabled: !screen.isBusy) {
                        controller?.blockSender(card.id)
                    },
                    isBusy: screen.task.isRunning
                )
            }
        case SdkSidecarMailCleanupPageSummary:
            KitButton(
                action: KitAction(
                    label: String(localized: "Done"),
                    isEnabled: screen.canFinish && !screen.isBusy
                ) {
                    controller?.finish(screen.review)
                },
                weight: .primary,
                isFullWidth: true,
                isBusy: screen.task.isRunning
            )
        default:
            KitButton(
                action: 0 < screen.leftCount
                    ? KitAction(label: sidecarText("burner_cleanup_more")) { controller?.more() }
                    : KitAction(label: String(localized: "Done")) { open.close() },
                weight: .primary,
                isFullWidth: true
            )
        }
    }

    private func choice(_ choice: String, _ card: CleanupScreen.Card, _ screen: CleanupScreen) -> KitAction {
        KitAction(label: SenderWords.choice(choice), isEnabled: !screen.isBusy) {
            controller?.choose(choice, for: card.id)
        }
    }
}

/// One sender: who they say they are, what came of them and how much of it was
/// opened, and why they are here.
private struct CleanupCard: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let card: CleanupScreen.Card
    let screen: CleanupScreen
    let isOneSender: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.m) {
            heading
            if screen.failedKey == card.id {
                KitMessage(text: sidecarText("burner_group_write_unknown"), isInCard: true)
            }
            KitGroup {
                KitRow(
                    title: card.name,
                    supporting: KitRules.facts([
                        card.source == card.name ? nil : burnerAddress(card.source),
                        SenderWords.kind(card.kind),
                        card.isVerified ? sidecarText("burner_cleanup_verified") : nil,
                    ])
                )
                KitRow(
                    title: sidecarText(
                        "burner_cleanup_stats",
                        card.messageCount.formatted(),
                        card.openedCount.formatted()
                    ),
                    supporting: KitRules.facts(reasons)
                )
                .kitSegment(.middle)
                KitRow(title: SenderWords.why(card.whyId))
                    .kitSegment(card.subjects.isEmpty ? .last : .middle)
                if !card.subjects.isEmpty {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        ForEach(Array(card.subjects.enumerated()), id: \.offset) { subject in
                            Text(verbatim: subject.element)
                                .font(themeManager.currentTheme.kitDetailFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                                .lineLimit(2)
                        }
                    }
                    .padding(.horizontal, KitSpace.edge)
                    .padding(.vertical, KitSpace.m)
                    .kitSegment(.last)
                }
            }
            if isOneSender {
                KitNote(text: sidecarText("burner_cleanup_refusal"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, KitSpace.gap(.block))
    }

    @ViewBuilder
    private var heading: some View {
        if isOneSender {
            Text(verbatim: sidecarText("burner_cleanup_question", card.name))
                .font(themeManager.currentTheme.kitHeadingFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        } else {
            KitNote(text: KitRules.facts([
                sidecarText(
                    "burner_cleanup_progress",
                    (screen.index + 1).formatted(),
                    screen.cards.count.formatted()
                ),
                screen.isResumed ? sidecarText("burner_cleanup_resume") : nil,
            ]) ?? "")
        }
    }

    /// Two ids may say the same.
    private var reasons: [String] {
        card.reasonIds.map(SenderWords.reason).reduce(into: []) { said, reason in
            if !said.contains(reason) {
                said.append(reason)
            }
        }
    }
}

/// A swipe chooses as the buttons under it do: to the right keeps, to the left
/// makes the main choice. On the Mac the buttons are enough.
private struct CleanupSwipes: ViewModifier {
    let isEnabled: Bool
    let onSwipe: (_ isKept: Bool) -> Void

    private static let distance: CGFloat = 96
    /// where the system's own swipe back begins
    private static let edge: CGFloat = 40

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24, coordinateSpace: .global)
                    .onEnded { drag in
                        let across = drag.translation.width
                        guard isEnabled, isInside(drag.startLocation.x), Self.distance <= abs(across),
                              2 * abs(drag.translation.height) < abs(across) else { return }
                        onSwipe(0 < across)
                    }
            )
        #else
        content
        #endif
    }

    #if os(iOS)
    // the system's swipe begins at the leading edge, on the right in some
    // languages, so both edges are left to it
    private func isInside(_ x: CGFloat) -> Bool {
        Self.edge < x && x < UIScreen.main.bounds.width - Self.edge
    }
    #endif
}
