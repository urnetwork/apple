//
//  BotRunHead.swift
//  URnetwork
//
//  T1's head: the session, which opens the others (DESIGN-UI T9), and under
//  it the harness, the model, the agents, the balance and what is left open;
//  all of it on one line in a low window that is wide enough for both.
//

import SwiftUI
import URnetworkSdk

/// Where T1 leads.
struct BotRunWays {
    let sessions: () -> Void
    let harnesses: () -> Void
    let models: () -> Void
    /// the person's own plans at other companies
    let plans: () -> Void
    let agents: () -> Void
    let balance: () -> Void
    let programs: () -> Void
    let leftOpen: () -> Void
    /// the folders with unsaved work (T85)
    let unsavedWork: () -> Void
    /// what an agent has beside its model (T31), "" the default's
    let amplifiers: (String) -> Void
    /// another model for where the next session's own fails
    let fallback: () -> Void
    /// the run whole, and before there is one what the next starts with
    let details: () -> Void
    /// what the record holds of the session, nil while there is none
    let erase: (() -> Void)?
}

struct BotRunHead: View {
    @EnvironmentObject private var themeManager: ThemeManager

    @ObservedObject var run: BotHolder<BotRunController>
    @ObservedObject var leftOpen: BotHolder<BotLeftOpenCountController>
    let room: BotRoom
    let ways: BotRunWays
    let onCommand: (String) -> Void

    private var session: BotRunScreen.Session? { run.screen?.session }

    var body: some View {
        if room.isOneLine {
            HStack(spacing: KitSpace.s) {
                BotAtMost(width: room.width / 3) { name }
                pills
                menu
            }
        } else {
            HStack(spacing: 0) {
                name
                    .frame(maxWidth: .infinity, alignment: .leading)
                menu
            }
            pills
        }
    }

    private var name: some View {
        Button(action: ways.sessions) {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: session.flatMap { $0.name.isEmpty ? nil : $0.name } ?? sidecarText("bot_run_new_session"))
                    .font(themeManager.currentTheme.kitBodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .lineLimit(1)
                if let session, 0 < session.contextWindow {
                    Text(verbatim: sidecarText("bot_run_context_percent", session.contextPercent))
                        .font(themeManager.currentTheme.kitDetailFont)
                        .foregroundColor(
                            session.isContextNearFull
                                ? KitTone.caution.textColor : themeManager.currentTheme.textMutedColor
                        )
                        .fixedSize()
                }
                Image(systemName: "chevron.down")
                    .font(themeManager.currentTheme.kitChevronFont)
                    .foregroundColor(themeManager.currentTheme.textFaintColor)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: KitSpace.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(Text(verbatim: sidecarText("bot_sessions_title")))
    }

    private var pills: some View {
        BotRunPills(
            run: run.screen,
            leftOpen: leftOpen.screen.flatMap { counts in
                BotRunWords.leftOpen(counts).map { (parts: $0.parts, short: $0.short, isAmber: counts.isAmber) }
            },
            kept: leftOpen.screen.flatMap { BotRunWords.kept($0.keptId) },
            isWide: room.isWide,
            ways: ways
        )
    }

    private var menu: some View {
        KitMenuButton(actions: acts, label: sidecarText("burner_more"))
    }

    private var acts: [KitAction] {
        let programs = KitAction(label: sidecarText("bot_programs_title"), run: ways.programs)
        guard let session else {
            return [programs, KitAction(label: sidecarText("amp_title"), run: ways.details)]
        }
        return [
            KitAction(label: sidecarText("bot_run_new_session")) { onCommand(SdkSidecarBotCommandNew) },
            KitAction(label: sidecarText("bot_run_compact")) { onCommand(SdkSidecarBotCommandCompact) },
            programs,
            KitAction(label: sidecarText("burner_details"), run: ways.details),
            KitAction(label: sidecarText("amp_title")) { ways.amplifiers(session.agentId) },
        ] + [ways.erase.map { KitAction(label: sidecarText("record_erase_menu"), isDanger: true, run: $0) }].compactMap { $0 }
    }
}

/// Each keeps its words. What is left open has its parts by name where the
/// whole row then fits on one line, else one count; where that doesn't fit
/// either the row scrolls, and only a name wider than half of it is cut. It
/// opens at its start, fades where it goes on, and one that takes the
/// keyboard's focus is scrolled into view. All are as high as the highest word
/// among them: an Arabic one needs a higher line than a model's Latin name.
private struct BotRunPills: View {
    @Environment(\.displayScale) private var displayScale

    private enum Pill: Hashable {
        case harness, model, plan, agents, balance, leftOpen, kept
    }

    @FocusState private var focused: Pill?
    @State private var width: CGFloat = 0
    @State private var height: CGFloat = 0
    /// where the pills begin and end, in the row
    @State private var span: ClosedRange<CGFloat> = 0...0

    let run: BotRunScreen?
    let leftOpen: (parts: String, short: String, isAmber: Bool)?
    /// said beside it, whatever became of its read
    let kept: String?
    let isWide: Bool
    let ways: BotRunWays

    var body: some View {
        ViewThatFits(in: .horizontal) {
            pills(leftOpenText: leftOpen?.parts, widest: .infinity)
            ScrollViewReader { scroll in
                ScrollView(.horizontal, showsIndicators: false) {
                    pills(leftOpenText: leftOpen?.short, widest: 0 < width ? width / 2 : .infinity)
                        .background(
                            GeometryReader { pills in
                                let frame = pills.frame(in: .named(Self.row))
                                Color.clear
                                    .onAppear { span = frame.minX...frame.maxX }
                                    .onChange(of: frame) { span = $0.minX...$0.maxX }
                            }
                        )
                }
                .coordinateSpace(name: Self.row)
                .modifier(BotFading(isLeft: span.lowerBound < -1, isRight: 0 < width && width + 1 < span.upperBound))
                .onChange(of: focused) { focused in
                    if let focused {
                        scroll.scrollTo(focused)
                    }
                }
            }
        }
        .onPreferenceChange(BotPillHeight.self) { height = $0 }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { row in
                Color.clear
                    .onAppear { width = row.size.width }
                    .onChange(of: row.size.width) { width = $0 }
            }
        )
    }

    private static let row = "pills"

    private func pills(leftOpenText: String?, widest: CGFloat) -> some View {
        HStack(spacing: isWide ? KitSpace.s : KitSpace.xs) {
            pill(.harness, sidecarText("bot_run_this_device"), widest: widest, action: ways.harnesses)
            pill(
                .model,
                run?.model?.shortName ?? sidecarText("models_title"),
                spoken: run?.model.flatMap { KitRules.facts([$0.name, BotRunWords.seen($0)]) },
                widest: widest,
                action: ways.models
            )
            if let planName = run?.model?.planName, !planName.isEmpty {
                pill(.plan, sidecarText("plans_using", sidecarName(planName)), widest: widest, action: ways.plans)
            }
            agents(widest: widest)
            if let balance = run?.balanceNanoUsd {
                pill(.balance, KitMoney.text(nanoUsd: balance, form: .balance), widest: widest, action: ways.balance)
            }
            if let leftOpen, let leftOpenText {
                pill(
                    .leftOpen, leftOpenText, isAmber: leftOpen.isAmber, spoken: leftOpen.parts, widest: widest,
                    action: ways.leftOpen
                )
            }
            if let kept {
                // the app's own words, never cut
                pill(.kept, kept, widest: .infinity, action: ways.unsavedWork)
            }
        }
    }

    /// A number alone says nothing: it has its word where there is room, and
    /// the Bot's own mark where there isn't.
    @ViewBuilder
    private func agents(widest: CGFloat) -> some View {
        if let run, let count = run.agentCount {
            pill(
                .agents,
                isWide ? sidecarText("bot_harnesses_sessions", count) : count.formatted(),
                icon: isWide ? nil : MainNavigationTabIcon.name(.bot, width: KitSpace.l, scale: displayScale),
                isAmber: run.agentsWait,
                spoken: run.agentsWait
                    ? sidecarText("bot_run_agents_waiting", count) : sidecarText("bot_run_agents_active", count),
                widest: widest,
                action: ways.agents
            )
        } else {
            pill(.agents, sidecarText("bot_feed_title"), widest: widest, action: ways.agents)
        }
    }

    private func pill(
        _ id: Pill,
        _ text: String,
        icon: String? = nil,
        isAmber: Bool = false,
        spoken: String? = nil,
        widest: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        BotPill(
            text: text, icon: icon, isAmber: isAmber, spoken: spoken,
            side: isWide ? KitSpace.m : KitSpace.s, widest: widest, height: height, action: action
        )
        .focused($focused, equals: id)
        .id(id)
    }
}

/// A short fact with its page behind it.
private struct BotPill: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    let icon: String?
    let isAmber: Bool
    let spoken: String?
    let side: CGFloat
    let widest: CGFloat
    /// the highest one's words, for all of them
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        let color = isAmber ? KitTone.caution.textColor : themeManager.currentTheme.textColor
        Button(action: action) {
            BotAtMost(width: widest) {
                HStack(spacing: KitSpace.xs) {
                    if let icon {
                        Image(icon)
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: KitSpace.l, height: KitSpace.l)
                    }
                    Text(verbatim: text)
                        .font(themeManager.currentTheme.kitDetailFont)
                        .lineLimit(1)
                }
                .background(
                    GeometryReader { words in
                        Color.clear.preference(key: BotPillHeight.self, value: words.size.height)
                    }
                )
                .frame(minHeight: height)
                .foregroundColor(color)
                .padding(.horizontal, side)
                .padding(.vertical, KitSpace.xs)
                .overlay(
                    Capsule().strokeBorder(themeManager.currentTheme.borderBaseColor, lineWidth: KitSpace.hairline)
                )
            }
            .frame(minHeight: KitSpace.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spoken ?? text))
    }
}

private struct BotPillHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// A row that goes on fades into the page at that end. With more contrast the
/// edge cuts it: half a word in half its colour says nothing then.
private struct BotFading: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.layoutDirection) private var direction

    let isLeft: Bool
    let isRight: Bool

    func body(content: Content) -> some View {
        let isTurned = direction == .rightToLeft
        content.mask(
            HStack(spacing: 0) {
                edge(isTurned ? isRight : isLeft, from: .leading, to: .trailing)
                shown
                edge(isTurned ? isLeft : isRight, from: .trailing, to: .leading)
            }
        )
    }

    /// any colour that hides nothing
    private var shown: Color { themeManager.currentTheme.backgroundColor }

    private func edge(_ goesOn: Bool, from: UnitPoint, to: UnitPoint) -> some View {
        LinearGradient(
            colors: [goesOn && contrast != .increased ? .clear : shown, shown], startPoint: from, endPoint: to
        )
        .frame(width: KitSpace.xl)
    }
}
