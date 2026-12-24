//
//  ComputeInvoiceView.swift
//  URnetwork
//
//  Credits paid by coin (DESIGN-UI T65): the ways to pay, and the invoice
//  exactly as it was given. Direct-download build only: the App Store builds
//  sell through StoreKit and have no crypto code or words.
//

#if DIRECT_DOWNLOAD

import SwiftUI
import URnetworkSdk

/// A choice when there is more than one way to pay.
struct ComputePayMethods: View {
    let credits: ComputePlansScreen.Credits
    let controller: ComputePlansController?

    var body: some View {
        if 1 < credits.methodIds.count {
            KitSection(title: String(localized: "Pay with")) {
                KitChoice(
                    label: String(localized: "Pay with"),
                    options: credits.methodIds.map { KitOption(id: $0, label: Self.words($0)) },
                    selected: credits.methodId,
                    onSelect: { controller?.setMethod($0) }
                )
            }
        }
    }

    static func words(_ methodId: String) -> String {
        switch methodId {
        case SdkCryptoAssetBtc: return String(localized: "Bitcoin")
        case SdkCryptoAssetEth: return String(localized: "ETH")
        case SdkCryptoAssetSol: return String(localized: "SOL")
        case SdkCryptoAssetXmr: return String(localized: "Monero")
        case SdkCryptoAssetZec: return String(localized: "Zcash")
        case SdkCryptoAssetTao: return String(localized: "TAO")
        case SdkCryptoAssetUsdcSolana: return String(localized: "USDC on Solana")
        default: return String(localized: "Card")
        }
    }
}

/// Each part copies, and none is rounded.
struct ComputeInvoiceView: View {
    @Environment(\.openURL) private var openURL
    @State private var copiedId = ""

    let invoice: ComputePlansScreen.Invoice

    private struct Part: Identifiable {
        let id: String
        let label: String
        let shown: String
        let copied: String
    }

    var body: some View {
        KitSection {
            KitPlainText(text: invoice.networkWarning)
        }
        // an address that expired takes no more payments
        if !invoice.isExpired, !invoice.qrText.isEmpty {
            KitSection {
                CryptoPaymentQrCode(text: invoice.qrText, size: 200)
                    .frame(maxWidth: .infinity)
            }
        }
        KitSection {
            KitGroup {
                ForEach(parts) { part in
                    KitRow(
                        title: part.label,
                        supporting: part.shown,
                        end: invoice.isExpired ? .none : .act(copy(part)),
                        isWhole: true
                    )
                }
                if !invoice.isExpired, let wallet = URL(string: invoice.walletUri), !invoice.walletUri.isEmpty {
                    KitRow(title: String(localized: "Open in wallet"), end: .go(), isWhole: true) { openURL(wallet) }
                }
            }
            left
                .padding(.top, KitSpace.s)
        }
    }

    private var parts: [Part] {
        [
            Part(
                id: "amount", label: String(localized: "Send exactly"),
                shown: invoice.amount + " " + invoice.assetId.uppercased(), copied: invoice.amount
            ),
            Part(
                id: "address", label: String(localized: "To this address"), shown: invoice.address,
                copied: invoice.address
            ),
            invoice.memo.isEmpty ? nil : Part(
                id: "memo", label: String(localized: "Memo, if you send by hand"), shown: invoice.memo,
                copied: invoice.memo
            ),
        ].compactMap { $0 }
    }

    private func copy(_ part: Part) -> KitAction {
        KitAction(label: copiedId == part.id ? String(localized: "Copied") : String(localized: "Copy")) {
            KitCopy.copy(part.copied)
            copiedId = part.id
        }
    }

    /// What is left of the quote, each second while it shows.
    @ViewBuilder
    private var left: some View {
        if !invoice.isExpired, let end = sidecarDate(millis: invoice.expiresMillis) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(0, Int(end.timeIntervalSince(context.date)))
                let time = Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
                KitNote(text: String(localized: "Quote expires in \(time)"))
            }
        } else {
            KitNote(text: String(localized: "This quote expired. Refresh it for a new amount."))
        }
    }
}

#endif
