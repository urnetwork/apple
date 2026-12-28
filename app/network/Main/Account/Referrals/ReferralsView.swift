//
//  ReferralsView.swift
//  URnetwork
//
//  Account › Referrals ("Invite friends"). Everything about referring lives
//  here, top to bottom: the gold king-frog panel (the code, share, the
//  progress toward the code's cap and the crown once a friend has joined), the
//  totals (friends joined, points from referrals), and the referral network
//  this network signed up with. The order matches the Android screen. It used
//  to be spread over the account root (a refer sheet), Settings (code +
//  referral network) and Earnings.
//
//  The code, its counts and the referral network are the sdk's
//  (ReferralCodeViewController, through the app-wide ReferralLinkViewModel):
//  each card draws its load state, so a count that was not read is never
//  shown as 0, and a failed lookup is never "no referral network".
//

import SwiftUI
import URnetworkSdk

struct ReferralsView: View {

    @EnvironmentObject var themeManager: ThemeManager

    @ObservedObject var referralLinkViewModel: ReferralLinkViewModel
    @ObservedObject var accountPointsStore: AccountPointsStore
    @State private var presentUpdateReferralNetworkSheet = false

    init(
        referralLinkViewModel: ReferralLinkViewModel,
        accountPointsStore: AccountPointsStore
    ) {
        self.referralLinkViewModel = referralLinkViewModel
        self.accountPointsStore = accountPointsStore
    }

    var body: some View {
        ScrollView {
            VStack(spacing: KitSpace.l) {

                referralCard

                statsCard

                referralNetworkCard
            }
            .padding(.horizontal, KitSpace.l)
            .padding(.vertical, KitSpace.l)
            .tabletReadableColumn()
        }
        .refreshable {
            await refresh()
        }
        .task {
            await refresh()
        }
        .sheetOffTheFold(isPresented: $presentUpdateReferralNetworkSheet) {
            UpdateReferralNetworkSheet(
                referralLinkViewModel: referralLinkViewModel,
                onSuccess: {
                    // the sdk reads the referral network and the counts again
                    presentUpdateReferralNetworkSheet = false
                },
                dismiss: {
                    presentUpdateReferralNetworkSheet = false
                }
            )
            .environmentObject(ThemeManager.sheet)
            #if os(iOS)
            .presentationDetents([.height(268)])
            .presentationDragIndicator(.visible)
            #endif
        }
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: {
                    Task {
                        await refresh()
                    }
                }) {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(referralLinkViewModel.load == .loading)
            }
        }
        #endif
    }

    /**
     * The gold king-frog panel with the code, share, the progress bar toward
     * the code's cap and the crown once a friend has joined, exactly as the
     * Android screen shows it. The bonus figures come from the server's
     * referral terms, never a literal.
     */
    private var referralCard: some View {
        ReferralGoldPanel(
            referralCode: referralLinkViewModel.referralCode ?? "",
            totalReferrals: referralLinkViewModel.totalReferrals,
            earnedGiBPerDay: referralLinkViewModel.earnedGiBPerDay,
            terms: referralLinkViewModel.terms,
            load: referralLinkViewModel.load,
            onRetry: {
                referralLinkViewModel.retry()
            }
        )
    }

    /**
     * Friends joined (paid up to the cap) and the points referrals earned.
     * The count and its "joined/cap" wait for the read: a spinner while it is
     * out, the failure with Try again once it failed.
     */
    private var statsCard: some View {
        VStack(alignment: .leading, spacing: 0) {

            HStack(alignment: .firstTextBaseline) {
                UrLabel(text: "Total referrals")

                Spacer()

                if referralLinkViewModel.load == .loaded {
                    Text(verbatim: "\(referralLinkViewModel.totalReferrals)/\(referralLinkViewModel.terms.maxReferrals)")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }

            Spacer().frame(height: KitSpace.xs)

            switch referralLinkViewModel.load {
            case .loaded:
                Text(verbatim: "\(referralLinkViewModel.totalReferrals)")
                    .font(themeManager.currentTheme.titleCondensedFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            case .loading:
                HStack {
                    ProgressView()
                    Spacer()
                }
            case .failed:
                SectionLoadFailedView(retry: {
                    referralLinkViewModel.retry()
                })
            }

            Divider()
                .background(themeManager.currentTheme.borderBaseColor)
                .padding(.vertical, KitSpace.l)

            HStack {
                UrLabel(text: "Points earned")
                Spacer()
            }

            Spacer().frame(height: KitSpace.xs)

            switch accountPointsStore.load {
            case .loaded:
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: SnAlpha.formatPoints(accountPointsStore.referralPoints))
                        .font(themeManager.currentTheme.titleCondensedFont)
                        .foregroundColor(themeManager.currentTheme.textColor)

                    Spacer()

                    UrLabel(text: "Referral")
                }
            case .loading:
                HStack {
                    ProgressView()
                    Spacer()
                }
            case .failed:
                SectionLoadFailedView(retry: {
                    Task {
                        await accountPointsStore.fetchAccountPoints()
                    }
                })
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    /**
     * The referral network this network signed up with, and the editor to
     * link or unlink one (moved here from Settings). With none yet, the card
     * is the code entry itself: a friend who missed the field at sign-up adds
     * the code here (support inbox 1698). A lookup that failed offers neither
     * the code entry nor Update, only Try again.
     */
    private var referralNetworkCard: some View {
        VStack(alignment: .leading, spacing: 0) {

            HStack {
                UrLabel(text: "Referral network")
                Spacer()
            }

            Spacer().frame(height: KitSpace.s)

            switch referralLinkViewModel.referralNetwork {
            case .notLinked:
                UrButton(
                    text: "Add referral code",
                    action: {
                        presentUpdateReferralNetworkSheet = true
                    },
                    accessibilityIdentifier: "acceptance.referrals.addCode"
                )
            case .linked(let name):
                HStack {
                    Text(name)
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)

                    Spacer()

                    Button(action: {
                        presentUpdateReferralNetworkSheet = true
                    }) {
                        Text("Update")
                    }
                }
            case .loading:
                HStack {
                    ProgressView()
                    Spacer()
                }
            case .failed:
                SectionLoadFailedView(retry: {
                    referralLinkViewModel.refreshReferralNetwork()
                })
            }
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }

    /// Reads the code, its counts and the referral network again (the sdk's
    /// reads), and the referral points.
    private func refresh() async {
        referralLinkViewModel.refreshReferralNetwork()
        referralLinkViewModel.retry()
        await accountPointsStore.fetchAccountPoints()
    }
}
