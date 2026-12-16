//
//  IdenticonView.swift
//  URnetwork
//
//  Created by Brien Colwell on 7/21/26.
//

import SwiftUI

#if os(iOS)
typealias IdenticonImage = UIImage
#elseif os(macOS)
typealias IdenticonImage = NSImage
#endif

/**
 * The one component that renders an identity key identicon.
 *
 * The raster is the canonical square png from the SDK
 * (`SdkPostQuantumIdentityViewController.getIdenticonPng`), pre-resampled at
 * 2x the point size for crispness, so no view-side interpolation adjustment
 * is wanted. The view just sizes it and clips the corners with the standard
 * slight rounding (proportional to size, consistent everywhere identicons
 * appear).
 *
 * Callers hold the platform image in their store
 * (`PostQuantumIdentityStore.identicon`), which the controller renders and
 * the store decodes off the main thread -- never render or decode per body
 * evaluation, nor on the main thread.
 */
struct IdenticonView: View {

    let image: IdenticonImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image = image {
                #if os(iOS)
                Image(uiImage: image)
                    .resizable()
                #elseif os(macOS)
                Image(nsImage: image)
                    .resizable()
                #endif
            } else {
                // key or raster not available yet: a quiet placeholder with
                // the same footprint, so the layout does not jump when it loads
                ThemePalette.borderBaseColor
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size / 6))
    }
}
