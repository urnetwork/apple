//
//  TeamSeatsView.swift
//  URnetwork
//
//  The seats of a Team that has its plan (DESIGN-UI TM1): how many are taken,
//  who waits for one, who bills them, and more or fewer of them. What a change costs is asked
//  first, and only the change that was shown is made.
//

import SwiftUI
import URnetworkSdk

struct TeamSeatsView: View {
    let screen: TeamPlanScreen
    let controller: TeamPlanController?

    /// the seats that the person set, nil for those of the next period
    @State private var chosen: Int64?

    var body: some View {
        if let seats = screen.seats {
            let lines = TeamPlanWords.seats(seats, screen.subscriptions)
            KitSection(title: sidecarText("team_seats_title")) {
                KitGroup {
                    KitRow(
                        title: lines.first ?? "",
                        supporting: lines.count < 2 ? nil : lines.dropFirst().joined(separator: "\n"),
                        isWhole: true
                    )
                    if let range = seats.range {
                        TeamSeatsStepper(
                            seats: chosen ?? seats.next, range: range, isEnabled: !isAsking && controller != nil
                        ) { chosen = $0 }
                    }
                }
                ForEach(TeamPlanWords.reasons(seats), id: \.self) { reason in
                    KitNote(text: reason)
                        .padding(.top, KitSpace.s)
                }
                acts(seats)
            }
            .kitOnChange(of: seats.next) { _ in chosen = nil }
            waiting(seats)
        }
        bills
    }

    /// Those who joined while every seat was taken, the longest first.
    @ViewBuilder
    private func waiting(_ seats: TeamPlanScreen.Seats) -> some View {
        if !seats.waiting.isEmpty {
            KitSection(title: sidecarText("team_seat_waiting")) {
                KitRows(rows: seats.waiting) { person in
                    KitRow(
                        title: TeamWords.person(person.email),
                        supporting: TeamPlanWords.waiting(person), isWhole: true
                    )
                }
            }
            .privacySensitive()
        }
    }

    private var isAsking: Bool { screen.change.stateId == SdkSidecarTeamStepChecking || screen.change.isSending }

    @ViewBuilder
    private func acts(_ seats: TeamPlanScreen.Seats) -> some View {
        if seats.addReasonId == SdkSidecarTeamReasonPaymentDue {
            KitGroup {
                KitRow(
                    title: String(localized: "Update payment method"), supporting: sidecarText("team_plan_payment_due"),
                    end: .go(), isWhole: true
                ) { controller?.manageRenewal("stripe") }
            }
            .padding(.top, KitSpace.s)
        }
        if let chosen, chosen != seats.next {
            KitButton(
                action: KitAction(
                    label: seats.next < chosen ? sidecarText("team_seats_add") : sidecarText("team_seats_remove"),
                    isEnabled: controller != nil
                ) { controller?.ask(seats: chosen) },
                weight: .secondary,
                isBusy: isAsking
            )
            .padding(.top, KitSpace.s)
        } else if seats.canSeatEverybody {
            KitButton(
                action: KitAction(label: sidecarText("team_seats_for_waiting"), isEnabled: controller != nil) {
                    controller?.ask(seats: seats.neededSeats)
                },
                weight: .secondary,
                isBusy: isAsking
            )
            .padding(.top, KitSpace.s)
        }
    }

    /// Who bills the plan, and where that is changed.
    @ViewBuilder
    private var bills: some View {
        if !screen.subscriptions.isEmpty {
            KitSection {
                KitGroup {
                    ForEach(Array(screen.subscriptions.enumerated()), id: \.offset) { _, subscription in
                        let market = TeamPlanWords.market(subscription.marketId)
                        let isOpening = market != nil && ComputePlanWords.opens(subscription.marketId)
                        KitRow(
                            title: TeamPlanWords.term(subscription.termId),
                            supporting: [TeamPlanWords.end(of: subscription), market].compactMap { $0 }
                                .joined(separator: "\n"),
                            end: isOpening ? .go() : .none,
                            isWhole: true,
                            action: isOpening ? { controller?.manageRenewal(subscription.marketId) } : nil
                        )
                    }
                }
            }
        }
    }
}

extension TeamPlanScreen.Seats {
    /// Between what the seats can be set here, nil where they can't.
    var range: ClosedRange<Int64>? {
        let fewest = removeReasonId.isEmpty ? min(least, next) : next
        let greatest = addReasonId.isEmpty ? max(most, next) : next
        return fewest < greatest ? fewest...greatest : nil
    }

    /// More seats are for sale here, and enough for all who wait.
    var canSeatEverybody: Bool {
        0 < waitingCount && addReasonId.isEmpty && next < neededSeats && neededSeats <= most
    }
}

/// How many seats: one more or one fewer, or more of them while it is held.
struct TeamSeatsStepper: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let seats: Int64
    let range: ClosedRange<Int64>
    let isEnabled: Bool
    let set: (Int64) -> Void

    /// what the person set, ahead of what was read
    @State private var ahead: Int64?

    var body: some View {
        let shown = min(max(ahead ?? seats, range.lowerBound), range.upperBound)
        Stepper(
            value: Binding(
                get: { shown },
                set: { next in
                    ahead = next
                    set(next)
                }
            ),
            in: range
        ) {
            HStack(spacing: KitSpace.s) {
                Text(verbatim: sidecarText("team_seats_title"))
                Spacer(minLength: KitSpace.s)
                Text(verbatim: shown.formatted())
                    .monospacedDigit()
            }
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
        }
        .disabled(!isEnabled)
        .padding(.horizontal, KitSpace.edge)
        .padding(.vertical, KitSpace.s)
        .onChange(of: seats) { seats in
            if seats == ahead {
                ahead = nil
            }
        }
        .kitOnChange(of: isEnabled) { _ in ahead = nil }
    }
}

/// What a change of the seats does and costs, asked once, and then what became
/// of it.
struct TeamSeatsSheet: View {
    let change: TeamPlanScreen.Change
    let usedSeats: Int64
    let controller: TeamPlanController?

    private var isOver: Bool {
        change.stateId == SdkSidecarTeamStepDone || change.stateId == SdkSidecarTeamStepFailed
    }

    var body: some View {
        let lines = TeamPlanWords.change(change, usedSeats: usedSeats)
        KitSheet(
            heading: sidecarText("team_seats_title"), request: isOver ? nil : AnyHashable([change.quoteId] + lines)
        ) {
            KitSection {
                VStack(alignment: .leading, spacing: KitSpace.m) {
                    ForEach(lines, id: \.self) { KitPlainText(text: $0) }
                }
            }
        } foot: {
            if isOver {
                TeamDone { controller?.closeChange() }
            } else {
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel"), isEnabled: !change.isSending) {
                        controller?.closeChange()
                    },
                    primary: KitAction(
                        label: TeamPlanWords.confirm(change),
                        isEnabled: controller != nil && TeamPlanWords.isPriced(change), needsAll: true
                    ) { controller?.confirm(change) },
                    isBusy: change.isSending
                )
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(change.isSending)
        // what became of it comes in place of the question
        .onChange(of: lines) { KitAnnouncement.say($0.joined(separator: " ")) }
    }
}
