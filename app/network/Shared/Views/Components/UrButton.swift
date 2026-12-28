//
//  UrButton.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import SwiftUI

/// The button's weight (mmm/DESIGNSTYLE.md "Buttons"): filled blue, or an
/// outline; and each as one that deletes, stops or signs out.
enum UrButtonStyle {
    case primary
    case secondary
    case danger
    case outlineDanger
}

struct UrButton: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    var text: LocalizedStringKey
    var action: () -> Void
    var style: UrButtonStyle = .primary
    var enabled: Bool = true
    var isFullWidth: Bool = true
    var trailingIcon: String?
    // an SF Symbol drawn before the label, for secondary actions like copy
    var leadingSystemImage: String? = nil
    var isProcessing: Bool = false
    var accessibilityIdentifier: String = ""
    // a label already in the person's language, drawn as it is in the place
    // of `text`
    var words: String? = nil
    /// the least it takes: it grows with its words
    var height: CGFloat = KitSpace.button
    
    var body: some View {
        
        Button(action: {
            action()
        }) {
            Group {
                if isFullWidth {
                    ZStack {
                        buttonText
                        
                        if isProcessing {
                            HStack {
                                Spacer()
                                processingIndicator
                            }
                        }
                    }
                } else {
                    HStack(spacing: KitSpace.s) {
                        buttonText
                        
                        if isProcessing {
                            processingIndicator
                        }
                    }
                }
            }
            .frame(maxWidth: isFullWidth ? .infinity : nil)
            .frame(minHeight: height)
            .padding(.horizontal, KitSpace.l)
            .contentShape(Rectangle())
        }
        // a filled button's fill darkens under the pointer and while pressed,
        // under both appearances, and the one focus ring
        .buttonStyle(UrButtonFillStyle(
            fill: backgroundColor,
            hoverFill: ThemePalette.primaryHoverColor,
            pressedFill: ThemePalette.primaryPressedColor,
            darkens: style == .primary,
            radius: KitRadius.group,
            washes: style == .danger,
            surface: isOutlined
        ))
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.group)
                .strokeBorder(
                    isOutlined ? themeManager.currentTheme.borderEmphasisColor : .clear,
                    lineWidth: KitSpace.hairline
                )
        )
        .opacity(opacity)
        .disabled(!enabled || isProcessing)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
    
    private var buttonText: some View {
        HStack(spacing: KitSpace.s) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(themeManager.currentTheme.kitButtonFont)
                    .foregroundColor(wordColor)
            }

            (words.map { Text(verbatim: $0) } ?? Text(text))
                .foregroundColor(wordColor)
                .font(themeManager.currentTheme.kitButtonFont)
                // a second line before a cut word
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            
            if let trailingIcon {
                Image(trailingIcon)
            }
        }
    }
    
    private var processingIndicator: some View {
        ProgressView()
            .tint(wordColor)
            .controlSize(.small)
            .frame(width: 18, height: 18)
    }
    
    private var isOutlined: Bool {
        style == .secondary || style == .outlineDanger
    }

    private var backgroundColor: Color {
        switch style {
        case .primary:
            return themeManager.currentTheme.accentColor
        case .danger:
            return themeManager.currentTheme.dangerColor
        case .secondary, .outlineDanger:
            return Color.clear
        }
    }

    private var wordColor: Color {
        switch style {
        case .primary:
            return ThemePalette.onBlueFillTextColor
        case .secondary:
            return themeManager.currentTheme.textColor
        case .danger:
            return themeManager.currentTheme.onAccentTextColor
        case .outlineDanger:
            return themeManager.currentTheme.dangerColor
        }
    }
    
    /// Disabled: 38% under both appearances.
    private var opacity: Double {
        if enabled || isProcessing {
            1
        } else {
            0.38
        }
    }
}

/// The same button for a control the system draws itself, such as ShareLink
/// and PhotosPicker: primary or secondary, as wide as its place.
struct UrSystemButtonStyle: ButtonStyle {

    var isPrimary = false

    func makeBody(configuration: Configuration) -> some View {
        UrSystemButtonBody(configuration: configuration, isPrimary: isPrimary)
    }
}

private struct UrSystemButtonBody: View {

    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.isEnabled) private var isEnabled

    let configuration: ButtonStyleConfiguration
    let isPrimary: Bool

    private var fill: Color {
        if isPrimary {
            return configuration.isPressed ? ThemePalette.primaryPressedColor : themeManager.currentTheme.accentColor
        }
        return configuration.isPressed ? ThemePalette.pressedSurfaceColor : .clear
    }

    var body: some View {
        configuration.label
            .font(themeManager.currentTheme.kitButtonFont)
            .foregroundColor(isPrimary ? ThemePalette.onBlueFillTextColor : themeManager.currentTheme.textColor)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(minHeight: KitSpace.button)
            .padding(.horizontal, KitSpace.l)
            .background(RoundedRectangle(cornerRadius: KitRadius.group).fill(fill))
            .overlay(
                RoundedRectangle(cornerRadius: KitRadius.group)
                    .strokeBorder(isPrimary ? .clear : themeManager.currentTheme.borderEmphasisColor, lineWidth: KitSpace.hairline)
            )
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.38)
    }
}

/// The button's fill, at rest, under the pointer and pressed, and the one
/// focus ring (owner, 2026-12-07, the light theme review: "2 px with a 2 px
/// gap: #0039DE in light, #D6E6F4 in dark"), which from iOS 17 and macOS 14
/// takes the place of the system's.
private struct UrButtonFillStyle: ButtonStyle {

    let fill: Color
    let hoverFill: Color
    let pressedFill: Color
    // a filled button: its fill darkens under the pointer and while pressed
    let darkens: Bool
    let radius: CGFloat
    // a filled danger button: the ink is laid over its fill
    let washes: Bool
    // an outlined button, which has no fill until it is under the pointer
    let surface: Bool

    func makeBody(configuration: Configuration) -> some View {
        UrButtonFillBody(
            configuration: configuration,
            fill: fill,
            hoverFill: hoverFill,
            pressedFill: pressedFill,
            darkens: darkens,
            radius: radius,
            washes: washes,
            surface: surface
        )
    }
}

private struct UrButtonFillBody: View {

    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    let configuration: ButtonStyleConfiguration
    let fill: Color
    let hoverFill: Color
    let pressedFill: Color
    let darkens: Bool
    let radius: CGFloat
    let washes: Bool
    let surface: Bool

    private var wash: Double {
        guard washes else {
            return 0
        }
        if configuration.isPressed {
            return KitColor.pressedWash
        }
        return isHovered ? KitColor.hoverWash : 0
    }

    private var currentFill: Color {
        if surface {
            if configuration.isPressed {
                return ThemePalette.pressedSurfaceColor
            }
            return isHovered ? ThemePalette.connectShapeHoverColor : fill
        }
        guard darkens else {
            return fill
        }
        if configuration.isPressed {
            return pressedFill
        }
        return isHovered ? hoverFill : fill
    }

    var body: some View {
        // 2 pt, 2 pt outside the button's edge
        // the ring is 4 rounder than the button
        let ring = RoundedRectangle(cornerRadius: radius + 4)
            .stroke(ThemePalette.focusRingColor, lineWidth: 2)
            .padding(-3)
            .opacity(isFocused ? 1 : 0)
        let label = configuration.label
            // a fill that does not darken still answers a press, as the
            // plain style did
            .opacity(configuration.isPressed && !darkens && !washes && !surface ? 0.7 : 1)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(currentFill)
                    .overlay(RoundedRectangle(cornerRadius: radius).fill(ThemePalette.inkColor).opacity(wash))
            )
            .onHover { hovering in
                isHovered = hovering
            }
        if #available(iOS 17.0, macOS 14.0, *) {
            label
                .focusEffectDisabled()
                .overlay(ring)
        } else {
            label
        }
    }
}

struct UrInlineErrorText: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let message: String?
    
    var body: some View {
        if let message, !message.isEmpty {
            HStack(alignment: .top) {
                Text(message)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
                    .fixedSize(horizontal: false, vertical: true)
                
                Spacer()
            }
        }
    }
}


#Preview {
    VStack(spacing: KitSpace.l) {
        UrButton(text: "Primary button", action: {})
        UrButton(text: "Primary button disabled", action: {}, enabled: false)
        UrButton(text: "Secondary button", action: {}, style: .secondary)
        UrButton(text: "Delete", action: {}, style: .danger)
        UrButton(text: "Sign out", action: {}, style: .outlineDanger)
        UrButton(text: "Processing", action: {}, isProcessing: true)
    }
    .padding(KitSpace.l)
    .environmentObject(ThemeManager.shared)
    .background(ThemeManager.shared.currentTheme.backgroundColor)
}
