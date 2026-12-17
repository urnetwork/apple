//
//  StillWorkingText.swift
//  URnetwork
//
//  "Still working…" beside a keyed call's progress, once the call has run
//  about 10 s (owner decision 8, as on android, windows, linux and ur.io).
//  The sdk's deadline is the call's only cut-off: nothing here ends it.
//

import SwiftUI

struct StillWorkingText: View {

    @EnvironmentObject var themeManager: ThemeManager

    /// the call is in flight
    let active: Bool

    @State private var shown = false

    var body: some View {
        // a container that is always there, so the timer runs while the line
        // is hidden
        VStack(alignment: .leading, spacing: 0) {
            if active && shown {
                Text(verbatim: ApiStillWorking.text)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: active) {
            shown = false
            guard active else {
                return
            }
            try? await Task.sleep(nanoseconds: ApiStillWorking.afterSeconds * 1_000_000_000)
            if !Task.isCancelled {
                shown = true
            }
        }
    }
}
