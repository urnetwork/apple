//
//  KitStates.swift
//  URnetwork
//
//  What a read shows, as its controller decided: rows on their way, the
//  content with the line that dates it, or one sentence in its place. And what
//  waits on the person.
//

import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// What a read's states say, in the screen's own words (DESIGN-UI "Opening and
/// retry"): each names its content, and none is a general "Something went
/// wrong". `unavailable` and `notAllowed` stay apart from `empty`.
struct KitReadWords {
    /// "No sessions yet. Start a new one on this device."
    let empty: String
    /// "Sessions couldn’t be read."
    let failed: String
    let unavailable: String
    let notAllowed: String
    /// "Unlock to see your passwords."
    let locked: String
    /// over content kept from an earlier read, dated: "Offline · Updated 3 hr. ago"
    let stale: (KitShown) -> String
    /// the one thing to do about an empty list, where the page has no button
    /// for it
    let emptyAction: KitAction?
    let unlock: KitAction?

    init(
        empty: String,
        failed: String,
        unavailable: String? = nil,
        notAllowed: String? = nil,
        locked: String? = nil,
        stale: @escaping (KitShown) -> String = KitReadWords.stale,
        emptyAction: KitAction? = nil,
        unlock: KitAction? = nil
    ) {
        self.empty = empty
        self.failed = failed
        self.unavailable = unavailable ?? failed
        self.notAllowed = notAllowed ?? unavailable ?? failed
        self.locked = locked ?? unavailable ?? failed
        self.stale = stale
        self.emptyAction = emptyAction
        self.unlock = unlock
    }

    /// "Offline · 3 hr. ago", or the time alone where a refresh failed.
    static func stale(_ shown: KitShown) -> String {
        let when = shown.updatedAt.map { $0.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)) }
        return KitRules.facts([shown.stale == .offline ? String(localized: "Offline") : nil, when]) ?? ""
    }
}

/// A read in the content's place. Everything it needs is in `shown`, which its
/// controller decided. `isInCard` is for one part of a page: the sentence then
/// takes the part's card.
struct KitRead<Content: View>: View {
    let shown: KitShown
    let words: KitReadWords
    /// the rows of the outline, as many as the content most likely has
    var skeletonCount = 4
    var isInCard = false
    let onRetry: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        switch shown.body {
        case .skeleton:
            KitSkeleton(count: skeletonCount)
        case .content:
            if shown.stale != .none {
                KitStaleLine(text: words.stale(shown), onRetry: shown.canRetry ? onRetry : nil)
            }
            content
        case .empty:
            message(words.empty, words.emptyAction)
        case .failed:
            message(cause ?? words.failed, shown.canRetry ? retry : nil)
        case .locked:
            message(words.locked, words.unlock)
        case .unavailable:
            message(cause ?? words.unavailable, shown.canRetry ? retry : nil)
        case .notAllowed:
            message(words.notAllowed, nil)
        }
    }

    /// The person's storage isn't ready, or the program behind the app is older,
    /// which says more than the page's own words.
    private var cause: String? {
        StorageWords.notReady(shown.errorId, deviceName: shown.errorDeviceName) ?? sidecarOlderUr(shown.errorId)
    }

    private var retry: KitAction {
        KitAction(label: String(localized: "Retry"), run: onRetry)
    }

    private func message(_ text: String, _ action: KitAction?) -> some View {
        KitMessage(text: text, action: action, isInCard: isInCard)
            // it came in the place of rows a screen reader was on
            .onAppear { KitAnnouncement.say(text) }
    }
}

/// Rows on their way: a card of `count` rows, each the size of a KitRow, so
/// nothing moves when the answer lands. The shimmer is the shipped one and
/// stands still under Reduce Motion.
struct KitSkeleton: View {
    let count: Int
    var hasSupporting = true

    var body: some View {
        KitGroup {
            ForEach(0..<count, id: \.self) { index in
                KitSkeletonRow(index: index, hasSupporting: hasSupporting)
            }
        }
        .skeletonGroup("Loading...")
    }
}

/// One of them, for a card whose other rows are known: the card says that it
/// loads (skeletonGroup).
struct KitSkeletonRow: View {
    var index = 0
    var hasSupporting = true

    @ScaledMetric(relativeTo: .body) private var titleHeight: CGFloat = 14
    @ScaledMetric(relativeTo: .subheadline) private var supportingHeight: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            // of different lengths, so they read as rows and not as a block
            Skeleton(width: index.isMultiple(of: 2) ? 180 : 140, height: titleHeight)
            if hasSupporting {
                Skeleton(width: index.isMultiple(of: 2) ? 100 : 130, height: supportingHeight)
            }
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
        .frame(maxWidth: .infinity, minHeight: KitSpace.row, alignment: .leading)
    }
}

/// A sentence in the place of content, and at most one action: an empty list,
/// a read that failed with its Retry, a thing this device or person can't
/// have.
struct KitMessage: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var action: KitAction?
    /// the second thing that can be done about it, on the page and not in a card
    var other: KitAction?
    var isInCard = false

    var body: some View {
        if isInCard {
            KitGroup {
                HStack(spacing: KitSpace.s) {
                    Text(verbatim: text)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .padding(.vertical, KitSpace.s)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let action {
                        KitButton(action: action, weight: .text)
                    }
                }
                .padding(.leading, KitSpace.edge)
                .padding(.trailing, action == nil ? KitSpace.edge : KitSpace.s)
                .frame(minHeight: KitSpace.row)
            }
        } else {
            VStack(spacing: KitSpace.s) {
                Text(verbatim: text)
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .multilineTextAlignment(.center)
                if let action {
                    KitButton(action: action, weight: .text)
                }
                if let other {
                    KitButton(action: other, weight: .text)
                }
            }
            .padding(.vertical, KitSpace.xxl)
            .frame(maxWidth: .infinity)
        }
    }
}

/// The quiet line over content kept from an earlier read: why it is old, and
/// when it is from.
struct KitStaleLine: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var onRetry: (() -> Void)?

    var body: some View {
        HStack(spacing: KitSpace.s) {
            Text(verbatim: text)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onRetry {
                KitButton(action: KitAction(label: String(localized: "Retry"), run: onRetry), weight: .text)
            }
        }
        .padding(.leading, KitSpace.edge)
    }
}

/// Something waits on the person: the only outlined surface, at the top of its
/// page or where the wait is. `command` is shown exactly and whole, in the
/// code face, and never cut. The first of `actions` is its button; no more
/// than two show. Where the page says how high it may be (kitCardRoom) they
/// stand, and the rest scrolls over them: what approves it then waits for its
/// end (KitAction.needsAll). A thing that only went wrong is a KitMessage.
struct KitAttention: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let title: String
    var message: String?
    var command: String?
    let actions: [KitAction]
    /// the no of a question whose yes is the first action, which has no others
    /// (KitDecision)
    var refuse: KitAction?

    var body: some View {
        KitAttentionCard(title: title, request: AnyHashable([title, message ?? "", command ?? ""])) {
            if let message {
                Text(verbatim: message)
                    .font(themeManager.currentTheme.kitDetailFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
            if let command {
                KitCode(text: command)
            }
        } acts: {
            if let refuse, let accept = actions.first {
                KitDecision(refuse: refuse, accept: accept)
            } else if !actions.isEmpty {
                KitActions(actions: actions, menuLabel: title)
            }
        }
    }
}

/// The same card round words of any kind. `request` is all that `acts` decide:
/// it is another request as this changes.
struct KitAttentionCard<Words: View, Acts: View>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let title: String
    let request: AnyHashable
    @ViewBuilder let words: Words
    @ViewBuilder let acts: Acts

    var body: some View {
        KitPinned(name: title, request: request, around: 2 * KitSpace.m) {
            Text(verbatim: title)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(KitTone.caution.textColor)
                .accessibilityAddTraits(.isHeader)
            words
        } acts: {
            acts
        }
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            themeManager.currentTheme.tintedBackgroundBase,
            in: RoundedRectangle(cornerRadius: KitRadius.group)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .strokeBorder(KitTone.caution.textColor, lineWidth: KitSpace.hairline)
        )
    }
}

/// A command, a path or a key, exactly: selectable, wrapped as KitCodeText has
/// it and never cut, and left to right in every language. `isWords` is for what
/// someone wrote, such as a mail, which keeps its own direction.
struct KitCode: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    var isWords = false
    var selectionAction: KitSelectionAction?

    var body: some View {
        KitCodeText(text: text, isWords: isWords, selectionAction: selectionAction)
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(themeManager.currentTheme.panelColor, in: RoundedRectangle(cornerRadius: KitRadius.small))
    }
}

/// Says a change to a screen reader, once it has finished what it is saying.
@MainActor
enum KitAnnouncement {
    static func say(_ text: String) {
        #if os(iOS)
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
        #elseif os(macOS)
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = NSApp.mainWindow else { return }
        NSAccessibility.post(
            element: window,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue]
        )
        #endif
    }
}
