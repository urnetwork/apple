//
//  BetaView.swift
//  URnetwork
//
//  Account › Beta in the Burner and Bot beta's TestFlight build (the beta
//  handoff's §4.6 and §5; mmm/SIDECAR-BETA.md §4's "Beta build" column; the
//  mockup design/sidecar-beta/index.html). It shows only where BetaCard says
//  so: never in the App Store build (Q15), and nowhere while the server has
//  not opened the program (Q3).
//
//  Copy: mmm/SIDECAR-BETA.md §5, through localizations' beta_* keys. The
//  owner set Join the beta, Request beta, the channel line (SB-4) and the
//  place-in-line lines (SB-3); every other line here is a DRAFT until the
//  owner approves the exact English (G13), and stays English until then.
//  Runtime values (the network name, the date, the place, the number
//  waiting, the daily number, the pause's reason) come from the plan read
//  and are never typed into the copy.
//

import SwiftUI

struct BetaView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.openURL) private var openURL

    @ObservedObject var viewModel: BetaViewModel

    /// The card for this build and account (BetaCard.card).
    let card: BetaCard
    let networkName: String
    let urApiService: UrApiServiceProtocol

    @State private var isPresentedFeedback = false
    @State private var isPresentedCreateAccount = false

    var body: some View {
        let shown = viewModel.shownCard(card)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch shown {
                case .hidden:
                    EmptyView()
                case .guest:
                    guestCard
                case .request:
                    requestCard(dailyAdmit: shown.ruleCount)
                case .waiting(let waiting):
                    waitingCard(waiting)
                case .member(let member):
                    memberCard(member)
                }

                if viewModel.failed {
                    Text("Couldn't save. Check your connection and try again.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.dangerColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .tabletReadableColumn()
        }
        .onAppear {
            viewModel.cardShown(shown)
        }
        .onChange(of: shown) { next in
            viewModel.confirmingLeave = false
            viewModel.cardShown(next)
        }
        .alert(leaveConfirmation(shown), isPresented: $viewModel.confirmingLeave) {
            Button(leaveTitle(shown), role: .destructive) {
                Task {
                    await viewModel.leave(from: shown)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        // Send feedback: the existing support channel
        .signedInSheet(isPresented: $isPresentedFeedback) {
            FeedbackView(urApiService: urApiService)
        }
        // a guest adds a sign-in method to this network first (Q18)
        .signedInSheet(isPresented: $isPresentedCreateAccount) {
            GuestConversionSheet(urApiService: urApiService) {
                Task { await viewModel.signInMethodAdded() }
            }
        }
    }

    // MARK: the states

    /// Signed in, not on the list: what the beta is, how people get in, and
    /// one tap.
    private func requestCard(dailyAdmit: Int?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Join the beta")
            bodyText("Burner and Bot are in testing. Join the beta to turn them on in the apps and in ur.io/app.")
            productLine(name: "Burner", line: "Encrypted email whose mail server runs on your own device. Fully searchable, a fresh address for every site, and a password manager that keeps each one's login.")
            productLine(name: "Bot", line: "A private bot that remembers, on local models or models in a TEE, with every agent's work in view.")
            // the daily number only as the server sends it
            if let dailyAdmit {
                VStack(alignment: .leading, spacing: 6) {
                    label("How people get in")
                    bodyText("We add people from the waitlist every day, \(dailyAdmit) a day, in the order they asked, with a small share picked at random. The beta is free. Getting in doesn't depend on your plan, a payment or inviting anyone.")
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(themeManager.currentTheme.tintedBackgroundBase)
                .cornerRadius(12)
            }
            UrButton(
                text: "Request beta",
                action: {
                    Task {
                        await viewModel.request()
                    }
                },
                enabled: !viewModel.inFlight,
                isProcessing: viewModel.inFlight,
                accessibilityIdentifier: "acceptance.beta.request"
            )
            muted("Beta builds come through TestFlight on iPhone, iPad and Mac, and Google Play testing on Android, and the web.")
            muted("Burner and Bot are new and haven't been audited yet. Cure53's November 2026 audit covered URnetwork's connect protocol, data plane, session encryption and peer identity, with 9 findings fixed and verified.")
        }
    }

    /// On the waitlist, or paused: the place in line and the number waiting
    /// (SB-3), never a countdown or a date (G2).
    private func waitingCard(_ waiting: BetaWaiting) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title("You're on the waitlist")
            if let pause = waiting.pause {
                bodyText("We've paused adding people to the beta \(pauseReasonLine(pause)). You stay on the waitlist, and adding starts again once that's done.")
            } else if !waiting.paused && waiting.dailySelections {
                bodyText("We add people every day. When you're in, this card shows your beta links, and the apps and ur.io/app turn on Burner and Bot.")
            }
            facts(requestTime: waiting.requestTime)
            if let place = waiting.place {
                placeBox(place, dailySelections: waiting.dailySelections)
            }
            Button {
                viewModel.confirmingLeave = true
            } label: {
                Text("Leave the waitlist")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .underline()
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.inFlight)
            .accessibilityIdentifier("acceptance.beta.leaveWaitlist")
        }
    }

    /// In the beta: the links for the account's other devices, Send
    /// feedback and Leave the beta.
    private func memberCard(_ member: BetaMember) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title("You're in the beta")
            bodyText("Burner and Bot are on for \(networkName). Install the beta build on each device where you want them.")
            ForEach(member.links, id: \.platform) { link in
                linkRow(link)
            }
            // this page is TestFlight's alone (BetaChannel), so it names no
            // place to buy outside the App Store
            muted("Pro you already have stays with your account. Purchases in a TestFlight build are only tests, so buy or renew Pro in the App Store app.")
            HStack(spacing: 20) {
                Button {
                    isPresentedFeedback = true
                } label: {
                    Text("Send feedback")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .underline()
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .buttonStyle(.plain)
                Button {
                    viewModel.confirmingLeave = true
                } label: {
                    Text("Leave the beta")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .underline()
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.inFlight)
                .accessibilityIdentifier("acceptance.beta.leaveBeta")
            }
        }
    }

    /// A guest can't request: create an account first (Q18).
    private var guestCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Join the beta")
            bodyText("You're signed in as a guest. Guest accounts can't join the beta, because the beta stays with your account across devices. Create an account with an email, a phone, Apple, Google or a wallet, then request the beta.")
            UrButton(
                text: "Create an account",
                action: {
                    isPresentedCreateAccount = true
                }
            )
        }
    }

    // MARK: parts

    /// "Account {network name} · Asked on {date}".
    private func facts(requestTime: Date?) -> some View {
        HStack(spacing: 16) {
            if !networkName.isEmpty {
                muted("Account \(networkName)")
            }
            if let requestTime {
                muted("Asked on \(requestTime.formatted(date: .abbreviated, time: .omitted))")
            }
        }
    }

    /// The two figures, the bar from the front of the line to the newest
    /// request with this account's marker, and the note (handoff §5).
    private func placeBox(_ place: BetaPlace, dailySelections: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                figure(place.position, label: "Your place in line", own: true)
                figure(place.waiting, label: "On the waitlist", own: false)
            }
            GeometryReader { geometry in
                let marker = geometry.size.width * place.barFraction
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(themeManager.currentTheme.textFaintColor.opacity(0.25))
                        .frame(height: 8)
                    Capsule()
                        .fill(themeManager.currentTheme.textMutedColor.opacity(0.5))
                        .frame(width: marker, height: 8)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ThemePalette.accentMarkColor)
                        .frame(width: 4, height: 18)
                        .offset(x: min(max(marker - 2, 0), max(geometry.size.width - 4, 0)))
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            .accessibilityHidden(true)
            HStack {
                Text("Front of the line")
                Spacer()
                Text("Newest request")
            }
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
            .accessibilityHidden(true)
            if dailySelections {
                muted("Your place moves up as people ahead of you get in. Each day a few people are picked at random, so you could get in sooner.")
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(12)
    }

    private func figure(_ count: Int, label: LocalizedStringKey, own: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // the server's count as it is: grouped for reading, never rounded
            Text(count, format: .number)
                .font(themeManager.currentTheme.titleCondensedFont)
                .foregroundColor(own ? ThemePalette.accentMarkColor : themeManager.currentTheme.textColor)
            Text(label)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// A member's row for another device: its name, how to install, and its
    /// link. The TestFlight and Play links come only from the server.
    private func linkRow(_ link: BetaLink) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                switch link.platform {
                case .ios:
                    Text("iPhone, iPad and Mac")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    // Apple's product name
                    muted(verbatim: "TestFlight")
                case .android:
                    Text("Android")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    muted("Google Play testing")
                case .web:
                    Text(verbatim: "ur.io/app")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    muted("Beta mode is on")
                }
            }
            switch link.platform {
            case .ios:
                bodyText("Get TestFlight from the App Store, then open this link on the device and tap Install. The beta build replaces the App Store app, and you stay signed in.")
            case .android:
                bodyText("Open the link signed in to the Google account on your phone, tap Become a tester, then update URnetwork in Google Play.")
            case .web:
                bodyText("Burner and Bot are in the sidebar. Nothing to install.")
            }
            UrButton(
                text: linkOpenTitle(link.platform),
                action: {
                    viewModel.openLink(link) { openURL($0) }
                },
                style: link.platform == .web ? .outlineSecondary : .primary,
                isFullWidth: false
            )
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(12)
    }

    private func linkOpenTitle(_ platform: BetaLinkPlatform) -> LocalizedStringKey {
        switch platform {
        case .ios: return "Open in TestFlight"
        case .android: return "Open Play testing"
        case .web: return "Open ur.io/app"
        }
    }

    /// The pause's reason clause, one of the approved keys (spec §3).
    private func pauseReasonLine(_ reason: EarlyAccessPauseReason) -> String {
        switch reason {
        case .capacity: return String(localized: "while we add capacity")
        case .fixing: return String(localized: "while we fix a problem in the beta")
        case .review: return String(localized: "while a new beta build is in review")
        }
    }

    private func leaveTitle(_ card: BetaCard) -> LocalizedStringKey {
        if case .member = card {
            return "Leave the beta"
        }
        return "Leave the waitlist"
    }

    private func leaveConfirmation(_ card: BetaCard) -> LocalizedStringKey {
        if case .member = card {
            return "Leave the beta? Burner and Bot turn off for this account in every app and in ur.io/app. Mail and logins already on your devices stay on them. To go back to the store build, reinstall URnetwork from the App Store or Google Play."
        }
        return "Leave the waitlist? You can ask again any time. A new request joins the list on the day you make it."
    }

    // MARK: text styles

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.titleCondensedFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func bodyText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.bodyFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }

    private func muted(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func muted(verbatim text: String) -> some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
    }

    /// A product's line on the request card: its name, then what it is.
    private func productLine(name: String, line: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // product names, never translated
            Text(verbatim: name)
                .font(themeManager.currentTheme.bodyFont)
                .bold()
                .foregroundColor(themeManager.currentTheme.textColor)
                .frame(width: 56, alignment: .leading)
            Text(line)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
