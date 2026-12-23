//
//  KitFoot.swift
//  URnetwork
//
//  The foot of a page that has more to decide than its one primary: two
//  buttons, or one that is no step forward.
//

import SwiftUI

extension View {
    /// Keeps `foot` in view under the page, in its column.
    func kitFoot<Foot: View>(isShown: Bool = true, @ViewBuilder _ foot: @escaping () -> Foot) -> some View {
        modifier(KitPageFoot(isShown: isShown, foot: foot))
    }
}

private struct KitPageFoot<Foot: View>: ViewModifier {
    @EnvironmentObject private var themeManager: ThemeManager

    let isShown: Bool
    @ViewBuilder let foot: () -> Foot

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown {
                    foot()
                        .padding(KitSpace.edge)
                        .tabletReadableColumn()
                        .background(themeManager.currentTheme.backgroundColor)
                }
            }
    }
}
