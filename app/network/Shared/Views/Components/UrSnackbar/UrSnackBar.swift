//
//  UrSnackBar.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/07.
//

import SwiftUI

struct UrSnackBar: View {

    @EnvironmentObject var themeManager: ThemeManager

    var message: String
    var isVisible: Bool
    /// A tap on the message, to dismiss it early.
    var onTap: (() -> Void)? = nil

    var body: some View {

        VStack {
            Spacer()

            // the one snackbar: the navy with white text under the dark
            // appearance; #101010 with #E9EBEF text under the light one, a
            // floating surface with the hairline and the floating shadow
            Text(message)
                .padding(KitSpace.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ThemePalette.snackbarColor)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(ThemePalette.snackbarTextColor)
                .cornerRadius(KitRadius.small)
                .overlay(
                    RoundedRectangle(cornerRadius: KitRadius.small)
                        .stroke(themeManager.currentTheme.borderBaseColor, lineWidth: 1)
                )
                .floatingShadow(dark: .black.opacity(0.3), radius: 10, y: 5)
                .onTapGesture {
                    onTap?()
                }
                .offset(y: isVisible ? 48 : 180)
                .animation(.easeInOut(duration: 0.3), value: isVisible)
                .zIndex(10)
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .edgesIgnoringSafeArea(.bottom)

    }
}

#Preview {
    UrSnackBar(
        message: "Sample message",
        isVisible: true
    )
}
