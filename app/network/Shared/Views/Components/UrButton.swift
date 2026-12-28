//
//  UrButton.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/21.
//

import SwiftUI

enum UrButtonStyle {
    case primary
    case secondary
    case outlinePrimary
    case outlineSecondary
    /// deletes, stops or signs out: filled, and outlined
    case danger
    case outlineDanger
}

/// What a button of the sidecar's kit has of its own.
struct UrButtonLook {
    let font: Font
    let words: Color
    var edge: Color = .clear
    var radius: CGFloat
    var sides: CGFloat
    var washes = false
    var surface = false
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
    var height: CGFloat = 48
    // the sidecar's kit draws its own weights (mmm/DESIGNSTYLE.md "Buttons");
    // the screens from before it have nil, and keep theirs
    var look: UrButtonLook? = nil
    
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
                    HStack(spacing: 8) {
                        buttonText
                        
                        if isProcessing {
                            processingIndicator
                        }
                    }
                }
            }
            .frame(maxWidth: isFullWidth ? .infinity : nil)
            .frame(minHeight: height, maxHeight: look == nil ? height : nil)
            .padding(.horizontal, look?.sides ?? 32)
            .contentShape(Rectangle())
        }
        // a filled button's fill darkens under the pointer and while pressed,
        // under both appearances, and the one focus ring
        .buttonStyle(UrButtonFillStyle(
            fill: backgroundColor,
            hoverFill: ThemePalette.primaryHoverColor,
            pressedFill: ThemePalette.primaryPressedColor,
            darkens: style == .primary,
            radius: look?.radius ?? 8,
            washes: look?.washes ?? false,
            surface: look?.surface ?? false
        ))
        .overlay(
            RoundedRectangle(cornerRadius: look?.radius ?? 8)
                .stroke(look.map { $0.edge } ?? borderColor, lineWidth: borderWidth)
        )
        .opacity(opacity)
        .disabled(!enabled || isProcessing)
        .accessibilityIdentifier(accessibilityIdentifier)
    }
    
    private var buttonText: some View {
        HStack(spacing: 8) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(labelFont)
                    .foregroundColor(wordColor)
            }

            (words.map { Text(verbatim: $0) } ?? Text(text))
                .foregroundColor(wordColor)
                .font(labelFont)
            
            if let trailingIcon {
                Image(trailingIcon)
            }
        }
    }
    
    private var labelFont: Font {
        look?.font ?? themeManager.currentTheme.toolbarTitleFont.bold()
    }
    
    private var wordColor: Color {
        look?.words ?? foregroundColor
    }
    
    private var processingIndicator: some View {
        ProgressView()
            .tint(wordColor)
            .controlSize(.small)
            .frame(width: 18, height: 18)
    }
    
    private var backgroundColor: Color {
        switch style {
        case .primary:
            return themeManager.currentTheme.accentColor
        case .secondary:
            // white under the dark appearance; under the light one #F1F3F7
            // with the hairline: white is for other brands' buttons
            return ThemePalette.secondaryButtonColor
        case .danger:
            return themeManager.currentTheme.dangerColor
        case .outlinePrimary, .outlineSecondary, .outlineDanger:
            return Color.clear
        }
    }

    
    private var foregroundColor: Color {
        switch style {
        case .primary:
            return .white
        case .secondary:
            return ThemePalette.inkColor
        case .outlinePrimary:
            return ThemePalette.inkColor
        case .outlineSecondary:
            return themeManager.currentTheme.textMutedColor
        case .danger:
            return themeManager.currentTheme.backgroundColor
        case .outlineDanger:
            return themeManager.currentTheme.dangerColor
        }
    }
    
    private var borderWidth: CGFloat {
        if style == .outlinePrimary || style == .outlineSecondary || style == .outlineDanger || style == .secondary {
            return 1
        } else {
            return 0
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
    
    private var borderColor: Color {
        if style == .outlinePrimary {
            ThemePalette.inkColor
        } else if style == .outlineSecondary {
            themeManager.currentTheme.borderEmphasisColor
        } else if style == .outlineDanger {
            themeManager.currentTheme.dangerColor
        } else if style == .secondary {
            // the hairline under the light appearance; none under the dark
            ThemePalette.secondaryButtonBorderColor
        } else {
            .clear
        }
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
    
    let themeManager = ThemeManager.shared
    
    VStack {
        // primary
        UrButton(
            text: "Primary button",
            action: {}
        )
        
        Spacer()
            .frame(height: 32)
        
        // primary disabled
        UrButton(
            text: "Primary button disabled",
            action: {},
            enabled: false
        )
        
        Spacer()
            .frame(height: 32)
        
        // secondary
        UrButton(
            text: "Secondary button",
            action: {},
            style: UrButtonStyle.secondary
        )
        
        Spacer()
            .frame(height: 32)
        
        VStack {
            // outline primary
            // has a black border, so we add a background color for visibility
            UrButton(
                text: "Outline primary",
                action: {},
                style: UrButtonStyle.outlinePrimary
            )
            
            Spacer()
                .frame(height: 32)
            
            // disabled outline primary
            UrButton(
                text: "Outline primary disabled",
                action: {},
                style: UrButtonStyle.outlinePrimary,
                enabled: false
            )
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(.urGreen)
        
        Spacer()
            .frame(height: 32)
        
        // outline secondary
        UrButton(
            text: "Outline secondary",
            action: {},
            style: UrButtonStyle.outlineSecondary
        )
        
        Spacer()
            .frame(height: 32)
        
        // outline secondary - full width false
        UrButton(
            text: "Outline secondary",
            action: {},
            style: UrButtonStyle.outlineSecondary,
            isFullWidth: false
        )
        
        // is processing
        UrButton(
            text: "Processing",
            action: {},
            isProcessing: true
        )
    }
    .environmentObject(themeManager)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding()
    .background(themeManager.currentTheme.backgroundColor)
    
}
