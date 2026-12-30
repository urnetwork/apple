//
//  SeedphraseDisplayView.swift
//  URnetwork
//

import SwiftUI

private struct SeedWord: Identifiable {
    let id: Int
    let word: String
}

struct SeedphraseDisplayView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @Environment(\.isRegularWidth) private var isRegularWidth

    let seedphrase: String
    let onConfirmed: (_ jwt: String) -> Void

    @State private var hasCopied = false

    private let words: [SeedWord]

    init(seedphrase: String, onConfirmed: @escaping (String) -> Void) {
        // Normalize: trim whitespace and collapse multiple spaces
        let normalized = seedphrase
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        self.seedphrase = normalized
        self.onConfirmed = onConfirmed
        let tokens = normalized.components(separatedBy: " ")
        self.words = tokens.enumerated().map { SeedWord(id: $0.offset, word: $0.element) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .center) {

                    titleView
                    warningView
                    instructionsView

                    Spacer().frame(height: KitSpace.xxl)

                    wordGridView

                    Spacer().frame(height: KitSpace.xl)

                    copyButton
                    confirmationButton

                }
                .padding(KitSpace.l)
                // tablets: the 24-word grid needs three columns to fit a tablet mini
                // in landscape without pushing the buttons off-screen, and three
                // monospaced words need the readable column, not the form column
                .tabletReadableColumn()
            }
            .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
            // the phrase is shown once
            .sheetHeld(true)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Secure Your Account")
                        .font(themeManager.currentTheme.toolbarTitleFont)
                }
            }
        }
    }

    private var titleView: some View {
        Text("Your Seedphrase")
            .foregroundColor(.urWhite)
            .font(themeManager.currentTheme.secondaryTitleFont)
    }

    private var warningView: some View {
        Text("⚠️ This is the ONLY time you'll see this.")
            .foregroundColor(.urYellow)
            .font(themeManager.currentTheme.bodyBoldFont)
            .multilineTextAlignment(.center)
    }

    private var instructionsView: some View {
        Text("Write it down and store it somewhere safe. If you lose it, you'll lose access to your account.")
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .multilineTextAlignment(.center)
    }

    private var wordGridView: some View {
        // two columns in a compact window; three in a regular-width one, where
        // the readable column is wide enough and the short landscape height of
        // a tablet mini needs the eight-row grid so the confirm button stays
        // on screen
        let columnCount = isRegularWidth ? 3 : 2
        let columns = Array(repeating: GridItem(.flexible(), spacing: KitSpace.s), count: columnCount)
        return LazyVGrid(columns: columns, spacing: KitSpace.s) {
            ForEach(words) { seedWord in
                wordRowView(index: seedWord.id, word: seedWord.word)
            }
        }
        .padding(KitSpace.m)
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.small)
                .stroke(themeManager.currentTheme.textMutedColor.opacity(0.3), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(seedphrase)
        .accessibilityIdentifier("acceptance.instant.seedphrase")
    }

    private func wordRowView(index: Int, word: String) -> some View {
        HStack(spacing: KitSpace.xs) {
            Text(String(index + 1) + ".")
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .font(themeManager.currentTheme.kitCodeFont)
                .frame(width: 24, alignment: .trailing)
            Text(word)
                .foregroundColor(.urWhite)
                .font(themeManager.currentTheme.kitCodeFont)
                .lineLimit(1)
            Spacer()
        }
        .padding(.vertical, KitSpace.s)
        .padding(.horizontal, KitSpace.s)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.small)
    }

    private var copyButton: some View {
        UrButton(
            text: hasCopied ? "Copied!" : "Copy to Clipboard",
            action: {
                #if os(iOS)
                UIPasteboard.general.string = seedphrase
                #elseif os(macOS)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(seedphrase, forType: .string)
                #endif
                hasCopied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    hasCopied = false
                }
            },
            style: .secondary,
            enabled: !hasCopied,
            leadingSystemImage: hasCopied ? "checkmark" : "doc.on.doc",
            accessibilityIdentifier: "acceptance.instant.copy"
        )
    }

    private var confirmationButton: some View {
        UrButton(
            text: "I've Saved My Seedphrase",
            action: {
                onConfirmed(seedphrase)
            },
            enabled: true,
            isProcessing: false,
            accessibilityIdentifier: "acceptance.instant.continue"
        )
        .tint(.urGreen)
    }

}

#Preview {
    SeedphraseDisplayView(
        seedphrase: "abandon ability able about above absent absorb abstract absurd abuse access accident account accuse achieve acid acoustic acquire across act action actor active activity",
        onConfirmed: { _ in }
    )
    .environmentObject(ThemeManager.shared)
}
