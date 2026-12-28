//
//  ChangeToYearlySheet.swift
//  URnetwork
//
//  Change to yearly, in the direct-download build: what a monthly card plan
//  pays today for a year, and the button that pays it (see PlanChange). It
//  closes by itself when the plan is yearly, when its last payment failed (the
//  payment failed notice has the ways to pay), and when there is no monthly
//  card plan to change any more, for the plans.
//

#if DIRECT_DOWNLOAD

import SwiftUI
import URnetworkSdk

struct ChangeToYearlySheet: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    let close: (PlanChangeExit) -> Void

    @StateObject private var store: PlanChangeStore

    init(device: SdkDeviceRemote?, close: @escaping (PlanChangeExit) -> Void) {
        self.close = close
        _store = StateObject(wrappedValue: PlanChangeStore(device: device))
    }

    var body: some View {
        let state = store.state
        StatsSheetContainer(title: "Change to yearly") {
            ScrollView {
                VStack(alignment: .leading, spacing: KitSpace.m) {

                    ForEach(Array(PlanChangeText.lines(state).enumerated()), id: \.offset) { index, line in
                        Text(verbatim: line)
                            .font(index == 0 ? themeManager.currentTheme.secondaryTitleFont : themeManager.currentTheme.bodyFont)
                            .foregroundColor(index == 0 ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if state.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, KitSpace.xl)
                    }

                    if let message = PlanChangeText.message(state) {
                        Text(verbatim: message)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("acceptance.planChange.message")
                    }

                    Spacer().frame(height: KitSpace.xs)

                    if let pay = PlanChangeText.pay(state) {
                        UrButton(
                            text: LocalizedStringKey(pay),
                            action: {
                                if let confirmLink = state.confirmLink {
                                    openURL(confirmLink)
                                } else {
                                    store.pay()
                                }
                            },
                            enabled: state.canPay,
                            isProcessing: state.phase == SdkPlanChangePhasePaying,
                            accessibilityIdentifier: "acceptance.planChange.pay"
                        )
                    } else if state.phase == SdkPlanChangePhaseLoadFailed {
                        UrButton(text: "Try again", action: { store.open() })
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KitSpace.l)
                .padding(.bottom, KitSpace.l)
            }
        }
        .onChange(of: state.phase) { _ in
            follow(store.state)
        }
    }

    /// The bank's page, once, as it is asked for (the button opens it again);
    /// and the ends.
    private func follow(_ state: PlanChangeState) {
        if let confirmLink = state.confirmLink {
            openURL(confirmLink)
        }
        if let exit = state.exit {
            close(exit)
        }
    }
}

#endif
