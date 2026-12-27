//
//  DeepLinkRouter.swift
//  URnetwork
//
//  Holds a widget tap's destination until the view that can show it is on
//  screen: the tab view switches to the connect tab as soon as one is
//  pending, and the connect view presents the sheet (provider details or
//  client contracts) and consumes it. Pending survives the welcome animation
//  and a tab that is not yet mounted, so a cold launch from a widget lands on
//  the right screen too.
//

import Combine
import Foundation

@MainActor
final class DeepLinkRouter: ObservableObject {

    @Published private(set) var pending: WidgetDestination? = nil

    /// A tap on a widget's compute balance bar, until the tab view is there and
    /// knows whether this account has one (SidecarLinkLanding). It isn't
    /// `pending`, which the connect view takes.
    @Published private(set) var pendingComputeBalance = false

    /// An onboarding email link's destination, until the tab view routes it.
    @Published private(set) var pendingOnboarding: OnboardingDestination? = nil
    /// A page the account tab should push once it is on screen.
    @Published private(set) var pendingAccountPath: AccountNavigationPath? = nil
    /// What the feedback screen should start with once it is on screen.
    @Published private(set) var pendingFeedback: FeedbackPrefill? = nil
    /// A Stripe checkout return (urnetwork://pay/done, urnetwork://checkout?...)
    /// from the browser, until the direct-download build's store takes it.
    @Published private(set) var pendingBilling: BillingDeepLink? = nil
    /// A Google or Apple browser sign-in return (urnetwork://oauth/<provider>)
    /// from the api's callback, until the login screen or the add sign-in
    /// method sheet checks it against the attempt it started.
    @Published private(set) var pendingBrowserSso: BrowserSso.Return? = nil
    /// A Microsoft or X browser sign-in return (urnetwork://oauth/microsoft,
    /// urnetwork://oauth/x) from the api's callback (direct-download build),
    /// until the login screen or the add sign-in method sheet finishes the
    /// attempt it started with it (ApiBrowserSignInAttempts). The attempt
    /// tells its own provider's return from another's.
    @Published private(set) var pendingApiBrowserSignIn: URL? = nil
    /// A return from X for a claim on a network name (urnetwork://oauth/x-name)
    /// from the default browser (direct-download build), until the page Name
    /// reads it: Account opens that page, where it isn't.
    @Published private(set) var pendingNameReturn: TeamSecret? = nil
    /// A Top 200 sign link (urnetwork://top200/sign?binding=...) from the
    /// ur.io page, until the tab view opens Account > Sign fleet binding.
    @Published private(set) var pendingTop200Sign: Top200SignDestination? = nil
    /// The Protocol leaderboard's Claim on Earnings, until the tab view
    /// switches to the account tab (apple/LEADERTOP.md §5).
    @Published private(set) var pendingEarningsTop200 = false
    /// The Earnings screen scrolls to its Top 200 tile once the tile shows.
    @Published private(set) var pendingEarningsTop200Scroll = false
    /// The Earnings screen scrolls to its payout card once it is on screen.
    @Published private(set) var pendingEarningsPayoutScroll = false
    /// The Earnings Top 200 tile's "See the Protocol leaderboard", until the
    /// tab view switches to the leaderboard.
    @Published private(set) var pendingProtocolLeaderboard = false
    /// The leaderboard selects its Protocol tab once it is on screen.
    @Published private(set) var pendingLeaderboardProtocol = false
    /// Back up first, or the key reminder's notification, until the tab view
    /// switches to the account tab (apple/BTEASY.md, Edge cases).
    @Published private(set) var pendingEarningsKey = false
    /// The Earnings screen opens its Key screen once it is on screen.
    @Published private(set) var pendingEarningsKeyScreen = false
    /// The product-updates prompt's Open Settings: Settings scrolls to its
    /// product-updates row once it is on screen, and a tick turned on in
    /// that visit counts as turned on from the prompt.
    @Published private(set) var pendingProductUpdatesRow = false
    /// A link to one of the sidecar's screens, until the tab view lands it
    /// (SidecarLinkLanding).
    @Published private(set) var pendingSidecarLink: SidecarLink? = nil
    /// The section a link opens the app at, an SdkSidecarShellTab… name, until
    /// the tab view is there and knows its tabs (SidecarLinkLanding): signed
    /// out, it waits for the sign-in. It is kept nowhere else, so it goes with
    /// the app.
    @Published private(set) var pendingSection: String? = nil
    /// Account's whole path, for a link that lands on more than one page of it.
    @Published private(set) var pendingAccountLanding: [AccountNavigationPath]? = nil

    func open(_ destination: WidgetDestination) {
        if destination == .compute {
            pendingComputeBalance = true
        } else {
            pending = destination
        }
    }

    func open(_ destination: OnboardingDestination) {
        pendingOnboarding = destination
    }

    func open(_ link: BillingDeepLink) {
        pendingBilling = link
    }

    func open(_ ssoReturn: BrowserSso.Return) {
        pendingBrowserSso = ssoReturn
    }

    func openApiBrowserSignIn(_ returnUrl: URL) {
        pendingApiBrowserSignIn = returnUrl
    }

    func openNameReturn(_ returnUrl: URL) {
        pendingNameReturn = TeamSecret(returnUrl.absoluteString)
    }

    func open(_ link: Top200SignDestination) {
        pendingTop200Sign = link
    }

    func pushAccount(_ path: AccountNavigationPath) {
        pendingAccountPath = path
    }

    func open(_ link: SidecarLink) {
        pendingSidecarLink = link
    }

    /// The newest one counts, where another still waits.
    func openSection(_ sectionId: String) {
        pendingSection = sectionId
    }

    /// Account with these pages over its list, in place of what it showed.
    func landAccount(_ paths: [AccountNavigationPath]) {
        pendingAccountLanding = paths
    }

    /// Account › Earnings, scrolled to its Top 200 tile.
    func openEarningsTop200() {
        pendingEarningsTop200 = true
    }

    /// Account › Earnings at its payout card, for the Top 200 screen's Set up
    /// payouts; the account tab shows already.
    func openEarningsPayoutCard() {
        pendingAccountPath = .earnings
        pendingEarningsPayoutScroll = true
    }

    /// The leaderboard on its Protocol tab.
    func openProtocolLeaderboard() {
        pendingProtocolLeaderboard = true
    }

    /// Account › Earnings with the payout key's Key screen open.
    func openEarningsKeyScreen() {
        pendingEarningsKey = true
    }

    /// Account › Settings at the product-updates row, for the
    /// product-updates prompt's Open Settings; the caller shows the account
    /// tab.
    func openProductUpdatesSettings() {
        pendingAccountPath = .settings
        pendingProductUpdatesRow = true
    }

    func prefillFeedback(_ prefill: FeedbackPrefill) {
        pendingFeedback = prefill
    }

    // Every consume below writes only when there is something to take: see consume().

    /// The tab view takes the compute balance: true when there was one.
    func consumeComputeBalance() -> Bool {
        guard pendingComputeBalance else { return false }
        pendingComputeBalance = false
        return true
    }

    func consumeSidecarLink() -> SidecarLink? {
        guard let link = pendingSidecarLink else { return nil }
        pendingSidecarLink = nil
        return link
    }

    func consumeSection() -> String? {
        guard let sectionId = pendingSection else { return nil }
        pendingSection = nil
        return sectionId
    }

    func consumeAccountLanding() -> [AccountNavigationPath]? {
        guard let paths = pendingAccountLanding else { return nil }
        pendingAccountLanding = nil
        return paths
    }

    func consumeOnboarding() -> OnboardingDestination? {
        guard let destination = pendingOnboarding else { return nil }
        pendingOnboarding = nil
        return destination
    }

    func consumeBilling() -> BillingDeepLink? {
        guard let link = pendingBilling else { return nil }
        pendingBilling = nil
        return link
    }

    func consumeBrowserSso() -> BrowserSso.Return? {
        guard let ssoReturn = pendingBrowserSso else { return nil }
        pendingBrowserSso = nil
        return ssoReturn
    }

    func consumeApiBrowserSignIn() -> URL? {
        guard let returnUrl = pendingApiBrowserSignIn else { return nil }
        pendingApiBrowserSignIn = nil
        return returnUrl
    }

    func consumeNameReturn() -> TeamSecret? {
        guard let returned = pendingNameReturn else { return nil }
        pendingNameReturn = nil
        return returned
    }

    func consumeTop200Sign() -> Top200SignDestination? {
        guard let link = pendingTop200Sign else { return nil }
        pendingTop200Sign = nil
        return link
    }

    /**
     * The tab view takes Claim on Earnings: true when there was one, and
     * the tab view then shows the account tab. The account tab is handed
     * Earnings to open, and Earnings the scroll to its Top 200 tile.
     */
    func consumeEarningsTop200() -> Bool {
        guard pendingEarningsTop200 else { return false }
        pendingEarningsTop200 = false
        pendingAccountPath = .earnings
        pendingEarningsTop200Scroll = true
        return true
    }

    /// The tab view takes the Key screen: true when there was one, and the tab
    /// view then shows the account tab, which is handed Earnings to open, and
    /// Earnings the Key screen.
    func consumeEarningsKey() -> Bool {
        guard pendingEarningsKey else { return false }
        pendingEarningsKey = false
        pendingAccountPath = .earnings
        pendingEarningsKeyScreen = true
        return true
    }

    /// The Earnings screen takes the Key screen.
    func consumeEarningsKeyScreen() -> Bool {
        guard pendingEarningsKeyScreen else { return false }
        pendingEarningsKeyScreen = false
        return true
    }

    /// Settings takes the product-updates row.
    func consumeProductUpdatesRow() -> Bool {
        guard pendingProductUpdatesRow else { return false }
        pendingProductUpdatesRow = false
        return true
    }

    /// The Earnings screen takes the scroll to its Top 200 tile.
    func consumeEarningsTop200Scroll() -> Bool {
        guard pendingEarningsTop200Scroll else { return false }
        pendingEarningsTop200Scroll = false
        return true
    }

    /// The Earnings screen takes the scroll to its payout card.
    func consumeEarningsPayoutScroll() -> Bool {
        guard pendingEarningsPayoutScroll else { return false }
        pendingEarningsPayoutScroll = false
        return true
    }

    /// The Earnings screen left before its Top 200 tile showed: the scroll
    /// is dropped, so a later visit does not jump.
    func cancelEarningsTop200Scroll() {
        if pendingEarningsTop200Scroll {
            pendingEarningsTop200Scroll = false
        }
    }

    /// The tab view takes "See the Protocol leaderboard": true when there
    /// was one, and the tab view then shows the leaderboard, which is handed
    /// its Protocol tab to select.
    func consumeProtocolLeaderboard() -> Bool {
        guard pendingProtocolLeaderboard else { return false }
        pendingProtocolLeaderboard = false
        pendingLeaderboardProtocol = true
        return true
    }

    /// The leaderboard takes its Protocol tab.
    func consumeLeaderboardProtocol() -> Bool {
        guard pendingLeaderboardProtocol else { return false }
        pendingLeaderboardProtocol = false
        return true
    }

    func consumeAccountPath() -> AccountNavigationPath? {
        guard let path = pendingAccountPath else { return nil }
        pendingAccountPath = nil
        return path
    }

    func consumeFeedback() -> FeedbackPrefill? {
        guard let prefill = pendingFeedback else { return nil }
        pendingFeedback = nil
        return prefill
    }

    /// Takes the pending destination, if any.
    ///
    /// Writes `pending` only when there is something to take. The connect
    /// view calls this from `.onReceive(deepLinkRouter.$pending)`, and a
    /// `@Published` property publishes on every assignment, nil to nil
    /// included: an unconditional `pending = nil` here re-published, which
    /// re-ran that closure, which consumed again, forever. That livelock
    /// pinned the main thread (blank screens after sign-in) until the
    /// watchdog killed the app (0x8BADF00D, "failed to terminate gracefully").
    func consume() -> WidgetDestination? {
        guard let destination = pending else { return nil }
        pending = nil
        return destination
    }
}
