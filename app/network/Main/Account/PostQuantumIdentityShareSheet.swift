//
//  PostQuantumIdentityShareSheet.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/22/26.
//

import SwiftUI
import CoreTransferable

/**
 * The identity share dialog: a share-size identicon (4x the panel) with the
 * full grouped key hash and client id beneath, laid out for an easy
 * screenshot — the identicon + hash + id are the complete side-channel
 * verification payload, like a QR code dialog. The share affordance shares
 * the canonical identicon png together with the hash and client id as text.
 *
 * The share-size raster and its png are the presenting store's (the
 * controller's raster, rendered and decoded off the main thread): Share waits
 * for the raster, and sends the png the controller rendered.
 */
struct PostQuantumIdentityShareSheet: View {

    @EnvironmentObject var themeManager: ThemeManager

    // the presenting view's store, which holds the identicons
    @ObservedObject var store: PostQuantumIdentityStore

    let row: ProviderIdentityRow

    var body: some View {

        // nil until the controller rendered it; the ask queues the render
        let shareIdenticon = store.identicon(
            key: row.publicKey,
            hash: row.publicKeyHash,
            size: PostQuantumIdentityStore.shareIdenticonSize
        )
        let sharePng = store.identiconPng(
            hash: row.publicKeyHash,
            size: PostQuantumIdentityStore.shareIdenticonSize
        )

        VStack(spacing: 0) {

            Spacer().frame(height: KitSpace.xxl)

            Text("Identity key")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            Spacer().frame(height: KitSpace.xl)

            IdenticonView(
                image: shareIdenticon,
                size: PostQuantumIdentityStore.shareIdenticonSize
            )

            Spacer().frame(height: KitSpace.xl)

            // the full grouped hash: the share view is for reading and
            // screenshots, so nothing is truncated
            Text(row.groupedHash)
                .font(themeManager.currentTheme.kitCodeFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer().frame(height: KitSpace.s)

            Text(row.clientId)
                .font(themeManager.currentTheme.kitCodeFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .multilineTextAlignment(.center)

            Spacer().frame(height: KitSpace.xxl)

            if let sharePng {
                ShareLink(
                    item: IdentityIdenticonTransferable(png: sharePng),
                    message: Text(verbatim: "\(row.publicKeyHash)\n\(row.clientId)"),
                    preview: SharePreview(Text("Identity key"))
                ) {
                    shareLabel
                }
                .buttonStyle(UrSystemButtonStyle(isPrimary: true))
            } else {
                // the png is here once the raster shows
                Button(action: {}) {
                    shareLabel
                }
                .buttonStyle(UrSystemButtonStyle(isPrimary: true))
                .disabled(true)
            }

            Spacer().frame(height: KitSpace.xxl)

        }
        .padding(.horizontal, KitSpace.xl)
        #if os(macOS)
        .frame(minWidth: KitSpace.dialog, minHeight: 560)
        #endif

    }

    private var shareLabel: some View {
        HStack(spacing: KitSpace.s) {
            Image(systemName: "square.and.arrow.up")
            Text("Share")
        }
    }

}

/**
 * ShareLink payload: the canonical identicon png of the raw public identity
 * key at share size (`png`, the controller's raster) — the same bytes every
 * platform produces for this key, so shared icons compare exactly.
 */
struct IdentityIdenticonTransferable: Transferable {

    let png: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            item.png
        }
    }

}
