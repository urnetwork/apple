//
//  PaymentMethodRowView.swift
//  URnetwork
//
//  The method row (mmm/ZCASH-CONTRACT.md §6.1, mmm/BTCPAY.md §17.6): Card,
//  then the SDK's coin tabs (USDC on Solana, Zcash, Monero and More coins),
//  directly above a plan surface's buy button, with the list of coins a tab of
//  several coins opens, and the copy the button and its fine print take for a
//  coin. Direct-download build only: the App Store builds sell through
//  StoreKit with no method row and no crypto copy (ZCASH.md §0.1).
//

#if DIRECT_DOWNLOAD

import SwiftUI

extension PaymentMethod {

    /// The method's name on the row, in the button's {method} and on the
    /// invoice: Card, or the coin's name by its key in the localizations store
    /// (CryptoPayCopy.label).
    var title: String {
        if self == .card {
            return String(localized: "Card")
        }
        return CryptoPayCopy.label(key: sdkLabelKey, english: sdkLabel)
    }
}

/// The buy button and the fine print a coin shows in place of the card's.
enum CryptoPayCopy {

    /// "Pay with Monero".
    static func payButton(_ method: PaymentMethod) -> String {
        String(localized: "Pay with \(method.title)")
    }

    /// Under the button of a coin's yearly plan.
    static var finePrintYearly: String {
        String(localized: "A one-time payment for a year of Pro. It doesn't renew, and there's no free trial.")
    }

    /// The monthly plan's line while a coin is selected.
    static var monthlyCardOnly: String {
        String(localized: "Monthly is card only")
    }

    /// The success view's line once an invoice is paid, while the balance
    /// refresh confirms Pro (the line every non-store purchase shows).
    static var confirmingMessage: String {
        String(localized: "We're confirming your purchase. Your plan will update automatically.")
    }

    /// A coin's or a tab's name by its string id in the localizations store
    /// (the SDK's LabelKey), or the SDK's English (`english`) for an id this
    /// app has no string for: a coin is never shown under another coin's
    /// name. The catalog has one entry per English text, so the USDC tab reads
    /// the entry the USDC invoice's first line has.
    static func label(key: String, english: String) -> String {
        switch key {
        case "pay_method_usdc_solana":
            return String(localized: "USDC on Solana")
        case "pay_method_zcash":
            return String(localized: "Zcash")
        case "pay_method_monero":
            return String(localized: "Monero")
        case "pay_method_tao":
            return String(localized: "TAO")
        case "pay_method_bitcoin":
            return String(localized: "Bitcoin")
        case "pay_method_eth":
            return String(localized: "ETH")
        case "pay_method_sol":
            return String(localized: "SOL")
        case "pay_method_more_coins":
            return String(localized: "More coins")
        default:
            return english
        }
    }

    /// A tab of several coins for VoiceOver, by the coins behind it: "More
    /// coins: TAO, Bitcoin, ETH and SOL".
    static func moreCoinsAccessibilityLabel(_ coins: [String]) -> String {
        String(localized: "More coins: \(ListFormatter.localizedString(byJoining: coins))")
    }

    /// One of a coin's lines (the SDK's CryptoAssetLinesFor: the network line,
    /// the network-only warning, the no-payment-link note, and Bitcoin's
    /// confirmation note and awaiting-confirmation line) by its string id in
    /// the localizations store, or the SDK's English for an id this app has no
    /// string for; nil for a line the coin does not have. The catalog has one
    /// entry per English text, so each id reads the entry of its English.
    static func line(_ line: CryptoPayLine?) -> String? {
        guard let line else {
            return nil
        }
        switch line.key {
        case "crypto_network_usdc":
            return String(localized: "USDC on Solana")
        case "crypto_network_zcash":
            return String(localized: "Zcash, shielded")
        case "crypto_network_monero":
            return String(localized: "Monero")
        case "crypto_network_tao":
            return String(localized: "Bittensor network")
        case "crypto_network_bitcoin":
            return String(localized: "Bitcoin network")
        case "crypto_network_eth":
            return String(localized: "Ethereum mainnet")
        case "crypto_network_sol":
            return String(localized: "Solana (native SOL)")
        case "usdc_solana_network_only":
            // USDC exists on many chains: a transfer on the wrong one is lost
            return String(localized: "Send USDC on the Solana network only. USDC sent on any other network will not arrive.")
        case "crypto_invoice_tao_network_only":
            return String(localized: "Send only TAO on the Bittensor network to this address. TAO sent on any other network won't be credited.")
        case "crypto_invoice_bitcoin_network_only":
            return String(localized: "Send only Bitcoin on the Bitcoin network to this address. Bitcoin sent on any other network won't be credited.")
        case "crypto_invoice_eth_network_only":
            return String(localized: "Send only ETH on Ethereum mainnet to this address. Tokens and ETH on other networks, such as Base or Arbitrum, won't be credited.")
        case "crypto_invoice_sol_network_only":
            return String(localized: "Send only SOL on the Solana network to this address. Tokens, including USDC, won't be credited.")
        case "crypto_invoice_tao_no_payment_link":
            return String(localized: "TAO has no payment link, so this QR code holds only the address. Enter the exact amount in your wallet.")
        case "crypto_invoice_bitcoin_confirmation_time":
            // the server sees a Bitcoin payment only once it is mined, and
            // credits one sent in time at the quote's price (mmm/BTCPAY.md §16.8)
            return String(localized: "Bitcoin payments can take up to 3 hours to confirm. A payment sent before the quote expires is credited at this price.")
        case "crypto_invoice_bitcoin_awaiting_confirmation":
            return String(localized: "This quote expired. A payment you sent before it expired is credited at this price once it confirms, which can take up to 3 hours. If you didn't send one, pay another way.")
        default:
            return line.english.isEmpty ? nil : line.english
        }
    }
}

/// Card, then the SDK's coin tabs: USDC on Solana, Zcash, Monero and More
/// coins, whose TAO, Bitcoin, ETH and SOL marks are four separate marks with
/// space between them, never one badge. They are plain tabs, as on ur.io: no
/// box, a line under the row and a thicker one under the choice (owner,
/// 2026-12-23). The tabs wrap where the surface is narrow, so no way to pay is
/// out of sight. A tab of several coins (More coins) opens their list under the
/// row, each coin with the network it is sent on. The selected method's tab
/// is the SDK's CryptoPaymentTabId of it (`row.selectedTabId`, "" for Card),
/// and a tap on a tab chooses the SDK's CryptoPaymentTabCoin
/// (`row.tabChoices`: the coin last chosen in the tab, else the remembered
/// method's, else its first that can be paid with).
///
/// A tab or a coin that cannot be paid with now stays in its place, its name
/// greyed with "Temporarily unavailable", and cannot be chosen; its marks are
/// never dimmed. Hidden by its caller when no coin is listed.
struct PaymentMethodRowView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let row: PaymentMethodRowState
    let choose: (PaymentMethod) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            MethodTabRow {
                MethodTabButton(
                    isSelected: row.selectedTabId.isEmpty,
                    isAvailable: true,
                    action: { choose(.card) }
                ) {
                    MethodTabName(name: PaymentMethod.card.title, isSelected: row.selectedTabId.isEmpty, isAvailable: true)
                }

                ForEach(row.tabs, id: \.id) { tab in
                    tabButton(tab)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Pay with")
            .accessibilityIdentifier("acceptance.paymentMethod")

            // the list a tab of several coins opens
            if let tab = row.tabs.first(where: { $0.id == row.selectedTabId }), 1 < tab.coins.count {
                coinList(tab)
            }

            // the coin stays selectable for a retry
            if row.selectedUnavailable {
                Text("Temporarily unavailable")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
    }

    private func tabButton(_ tab: CryptoPayTab) -> some View {
        let marks = tab.iconKeys.compactMap { CryptoPaymentSdk.markImageName($0) }
        let coinNames = tab.coins.map { CryptoPayCopy.label(key: $0.labelKey, english: $0.label) }
        return MethodTabButton(
            isSelected: tab.id == row.selectedTabId,
            isAvailable: tab.available,
            accessibilityText: 1 < tab.coins.count ? CryptoPayCopy.moreCoinsAccessibilityLabel(coinNames) : nil,
            action: {
                if let method = row.tabChoices[tab.id] {
                    choose(method)
                }
            }
        ) {
            HStack(spacing: KitSpace.s) {
                if !marks.isEmpty {
                    // each mark on its own, with clear space around it
                    HStack(spacing: KitSpace.s) {
                        ForEach(marks, id: \.self) { mark in
                            CoinMark(imageName: mark, size: 14)
                        }
                    }
                }
                MethodTabName(
                    name: CryptoPayCopy.label(key: tab.labelKey, english: tab.label),
                    isSelected: tab.id == row.selectedTabId,
                    isAvailable: tab.available
                )
            }
        }
    }

    /// The coins of a tab of several coins, titled with the tab's name.
    private func coinList(_ tab: CryptoPayTab) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: CryptoPayCopy.label(key: tab.labelKey, english: tab.label))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            ForEach(tab.coins, id: \.asset) { coin in
                CoinChoiceRow(coin: coin, isSelected: coin.asset == row.selected.asset, choose: choose)
            }
        }
        .padding(.top, KitSpace.s)
    }
}

/// The tabs from the leading edge, on as few lines as their names need, the
/// room left in a line shared by its tabs. Every tab draws its own piece of
/// the line under it, so each line of tabs sits on a full one.
private struct MethodTabRow: Layout {

    /// The tabs of one line, by their index and the width each needs.
    private struct Line {
        var tabs: [(index: Int, width: CGFloat)] = []
        var width: CGFloat = 0
        // one height for the line, so its tabs' lines meet
        var height: CGFloat = 0
    }

    private func wrap(_ subviews: Subviews, rowWidth: CGFloat) -> [Line] {
        var lines: [Line] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let width = min(size.width, rowWidth)
            var line = Line()
            if let last = lines.last, last.width + width <= rowWidth {
                line = lines.removeLast()
            }
            line.tabs.append((index: index, width: width))
            line.width += width
            line.height = max(line.height, size.height)
            lines.append(line)
        }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rowWidth = proposal.width ?? .infinity
        let lines = wrap(subviews, rowWidth: rowWidth)
        return CGSize(
            width: rowWidth.isFinite ? rowWidth : lines.reduce(0) { max($0, $1.width) },
            height: lines.reduce(0) { $0 + $1.height }
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in wrap(subviews, rowWidth: bounds.width) {
            let share = max(0, bounds.width - line.width) / CGFloat(line.tabs.count)
            var x = bounds.minX
            for tab in line.tabs {
                let width = tab.width + share
                subviews[tab.index].place(
                    at: CGPoint(x: x, y: y),
                    proposal: ProposedViewSize(width: width, height: line.height)
                )
                x += width
            }
            y += line.height
        }
    }
}

/// One tab of the row: a hairline under it, a thicker line in the accent while
/// selected. One that cannot be chosen is no button at all, and nothing in it
/// is dimmer than its name.
private struct MethodTabButton<Label: View>: View {

    @EnvironmentObject var themeManager: ThemeManager

    let isSelected: Bool
    let isAvailable: Bool
    /// What VoiceOver reads for the tab instead of what it shows.
    var accessibilityText: String? = nil
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        tab
            .voiceOverLabel(accessibilityText)
    }

    @ViewBuilder
    private var tab: some View {
        let content = label()
            .padding(.horizontal, KitSpace.s)
            .padding(.vertical, KitSpace.s)
            // the tab fills its share of the line (MethodTabRow)
            .frame(maxWidth: .infinity, minHeight: 32, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(isSelected ? ThemePalette.accentMarkColor : themeManager.currentTheme.borderBaseColor)
                    .frame(height: isSelected ? 2 : 1)
            }
            .contentShape(Rectangle())
        if isAvailable {
            Button(action: action) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        } else {
            content
                .accessibilityElement(children: .combine)
        }
    }
}

/// A tab's name, brighter while selected, greyed with "Temporarily
/// unavailable" under it while none of its coins can be paid with.
private struct MethodTabName: View {

    @EnvironmentObject var themeManager: ThemeManager

    let name: String
    let isSelected: Bool
    let isAvailable: Bool

    private var color: Color {
        guard isAvailable else {
            return ThemePalette.faintDecorationColor
        }
        return isSelected ? themeManager.currentTheme.textColor : themeManager.currentTheme.textMutedColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: name)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(color)
                .lineLimit(1)

            if !isAvailable {
                Text("Temporarily unavailable")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
    }
}

/// A coin in the list a tab of several coins opens: its mark, its name, and
/// the network it is sent on. One that cannot be paid with now is greyed,
/// says "Temporarily unavailable", and cannot be chosen; its mark is the same.
private struct CoinChoiceRow: View {

    @EnvironmentObject var themeManager: ThemeManager

    let coin: CryptoPayCoin
    let isSelected: Bool
    let choose: (PaymentMethod) -> Void

    /// The network line ("Bittensor network", the SDK's), or the coin's name
    /// for a coin with no line.
    private var network: String {
        CryptoPayCopy.line(CryptoPaymentSdk.lines(coin.asset).networkLine)
            ?? CryptoPayCopy.label(key: coin.labelKey, english: coin.label)
    }

    var body: some View {
        if coin.available {
            Button(action: {
                if let method = PaymentMethod(asset: coin.asset) {
                    choose(method)
                }
            }) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
        } else {
            content
                .accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        HStack(spacing: KitSpace.s) {
            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                .foregroundColor(isSelected ? ThemePalette.accentMarkColor : themeManager.currentTheme.textFaintColor)
                .accessibilityHidden(true)

            if let mark = CryptoPaymentSdk.markImageName(coin.iconKey) {
                CoinMark(imageName: mark, size: 18)
            }

            VStack(alignment: .leading, spacing: KitSpace.xs) {
                Text(verbatim: CryptoPayCopy.label(key: coin.labelKey, english: coin.label))
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(coin.available ? themeManager.currentTheme.textColor : ThemePalette.faintDecorationColor)

                Text(verbatim: network)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)

                if !coin.available {
                    Text("Temporarily unavailable")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, KitSpace.xs)
        .contentShape(Rectangle())
    }
}

/// A coin's mark, a template image of the asset catalog, at full contrast:
/// white in a dark appearance and black in a light one, and never dimmed.
/// Solana's and Bittensor's brand rules allow their marks only so, and all
/// four marks are shown the same way (mmm/BTCPAY.md §17.6).
private struct CoinMark: View {

    @Environment(\.colorScheme) private var colorScheme

    let imageName: String
    let size: CGFloat

    var body: some View {
        Image(imageName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundColor(colorScheme == .dark ? Color.white : Color.black)
            .accessibilityHidden(true)
    }
}

private extension View {

    /// VoiceOver reads `text` for the view instead of its contents, when there is one.
    @ViewBuilder
    func voiceOverLabel(_ text: String?) -> some View {
        if let text {
            self.accessibilityLabel(text)
        } else {
            self
        }
    }
}

#endif
