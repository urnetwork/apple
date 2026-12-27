//
//  ComputeQuestionParts.swift
//  URnetwork
//
//  What the questions of the compute balance are made of (DESIGN-UI T7): a
//  refund, and pay as you go.
//

import SwiftUI

/// What came of what was asked, or how something stands, in full.
struct ComputeNotice: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let text: String
    let isFailed: Bool

    var body: some View {
        Text(verbatim: text)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(isFailed ? KitTone.danger.textColor : themeManager.currentTheme.textColor)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Cancel and the act. With a keyboard the focus starts on Cancel, so that
/// Return alone does nothing.
struct ComputeQuestionButtons: View {
    let cancel: KitAction
    let send: KitAction
    let isSending: Bool

    #if os(macOS)
    @FocusState private var isCancelFocused: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            KitEqualColumns(gap: KitSpace.s) {
                cancelButton
                sendButton
            }
            VStack(spacing: KitSpace.s) {
                sendButton
                cancelButton
            }
        }
        .defaultFocus($isCancelFocused, true)
    }

    private var cancelButton: some View {
        KitButton(action: cancel, isFullWidth: true)
            .focused($isCancelFocused)
            .keyboardShortcut(.cancelAction)
    }

    private var sendButton: some View {
        KitButton(action: send, weight: .primary, isFullWidth: true, isBusy: isSending)
    }
    #else
    var body: some View {
        KitButtonPair(secondary: cancel, primary: send, isBusy: isSending)
    }
    #endif
}
