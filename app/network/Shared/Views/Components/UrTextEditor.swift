//
//  UrTextEditor.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/17.
//

import SwiftUI

struct UrTextEditor: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    @Binding var text: String
    var height: CGFloat = 100
    var enabled: Bool = true
    
    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(
            text: $text
        )
        .padding(.horizontal, KitSpace.xs)
        .frame(height: height)
        .disabled(!enabled)
        .scrollContentBackground(.hidden) // otherwise background color doesn't work
        .focused($isFocused)
        .kitFieldBox(isFocused: isFocused)
        .font(themeManager.currentTheme.bodyFont)
        .foregroundColor(themeManager.currentTheme.textColor)
    }
}

#Preview {
    UrTextEditor(
        text: .constant("hello world")
    )
        .environmentObject(ThemeManager.shared)
}
