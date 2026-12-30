//
//  UrTextField.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/20.
//

import SwiftUI

struct UrTextField: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    @Binding var text: String
    @FocusState private var isFocused: Bool
    
    // text field label
    var label: LocalizedStringKey
    
    // placeholder text
    var placeholder: LocalizedStringKey
    
    // adds supporting text below the text field divider
    var supportingText: LocalizedStringKey?
    
    // field is enabled
    var isEnabled: Bool = true
    
    // input is correct
    var validationState: ValidationState?

    var onTextChange: ((String) -> Void)?

    #if os(iOS)
    // keyboard type
    var keyboardType: UIKeyboardType = .default
    #endif
    
    // submit label
    var submitLabel: SubmitLabel = .return

    var onSubmit: (() -> Void)?
    
    var isSecure: Bool = false
    
    var disableCapitalization: Bool = false

    var accessibilityIdentifier: String = ""

    // autocorrection off for input that is not prose, like a wallet address
    var disableAutocorrection: Bool = false
    
    #if os(iOS)
    private var autoCapitalization: TextInputAutocapitalization {
        
        if (disableCapitalization) {
            return .never
        } else {
            switch keyboardType {
            case .emailAddress:
                return .never
            default:
                return .sentences
            }
        }
    
    }
    #endif
    
    #if os(iOS)
    private var shouldDisableAutocorrection: Bool {
        if disableAutocorrection {
            return true
        }
        switch keyboardType {
        case .emailAddress:
            return true
        default:
            return false
        }
    }
    #endif
    
    private var foregroundSupportColor: Color {
        
        if (validationState != nil) {
            
            if validationState == .invalid {
                return themeManager.currentTheme.dangerColor
            }
            
            return themeManager.currentTheme.textMutedColor
            
        } else {
            return themeManager.currentTheme.textMutedColor
        }
        
    }

    var body: some View {
        VStack(alignment: .leading) {
            
            UrLabel(
                text: label,
                foregroundColor: foregroundSupportColor
            )
            
            // textfield row
            HStack {
                
                if isSecure {
                    
                    #if os(iOS)
                    
                    SecureField(
                        "",
                        text: $text,
                        prompt: Text(placeholder)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                    )
                    .tint(themeManager.currentTheme.textColor)
                    .submitLabel(submitLabel)
                    .onSubmit {
                        onSubmit?()
                    }
                    .keyboardType(keyboardType)
                    .textInputAutocapitalization(autoCapitalization)
                    .disableAutocorrection(shouldDisableAutocorrection)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .disabled(!isEnabled)
                    .focused($isFocused)
                    .onChange(of: text) { newValue in
                        onTextChange?(newValue)
                    }
                    .accessibilityIdentifier(accessibilityIdentifier)
                    
                    #else
                    
                    SecureField(
                        "",
                        text: $text,
                        prompt: Text(placeholder)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                    )
                    .textFieldStyle(.plain)
                    .padding(.horizontal, KitSpace.m)
                    .padding(.vertical, KitSpace.s)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(KitRadius.small)
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .stroke(
                                isFocused
                                ? ThemePalette.focusRingColor
                                : themeManager.currentTheme.borderEmphasisColor,
                                lineWidth: 1
                            )
                    )
                    .tint(themeManager.currentTheme.textColor)
                    .submitLabel(submitLabel)
                    .onSubmit {
                        onSubmit?()
                    }
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .disabled(!isEnabled)
                    .focused($isFocused)
                    .onChange(of: text) { newValue in
                        onTextChange?(newValue)
                    }
                    .accessibilityIdentifier(accessibilityIdentifier)
                    
                    #endif
                    
                } else {
                    
                    #if os(iOS)
                    
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(placeholder)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                    )
                    .tint(themeManager.currentTheme.textColor)
                    .submitLabel(submitLabel)
                    .onSubmit {
                        onSubmit?()
                    }
                    .keyboardType(keyboardType)
                    .textInputAutocapitalization(autoCapitalization)
                    .disableAutocorrection(shouldDisableAutocorrection)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .disabled(!isEnabled)
                    .focused($isFocused)
                    .onChange(of: text) { newValue in
                        onTextChange?(newValue)
                    }
                    .accessibilityIdentifier(accessibilityIdentifier)
                    
                    #elseif os(macOS)
                    
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(placeholder)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textFaintColor)
                    )
                    .textFieldStyle(.plain)
                    .padding(.horizontal, KitSpace.m)
                    .padding(.vertical, KitSpace.s)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(KitRadius.small)
                    .overlay(
                        RoundedRectangle(cornerRadius: KitRadius.small)
                            .stroke(
                                isFocused
                                ? ThemePalette.focusRingColor
                                : themeManager.currentTheme.borderEmphasisColor,
                                lineWidth: 1
                            )
                    )
                    .tint(themeManager.currentTheme.textColor)
                    .submitLabel(submitLabel)
                    .onSubmit {
                        onSubmit?()
                    }
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .disabled(!isEnabled)
                    .focused($isFocused)
                    .onChange(of: text) { newValue in
                        onTextChange?(newValue)
                    }
                    .accessibilityIdentifier(accessibilityIdentifier)
                    
                    #endif
                    
                }
                
                if (validationState != nil) {
                    
                    if validationState == .invalid {
                        Image("ur.symbols.warning")
                            .renderingMode(.template)
                            .foregroundColor(ThemePalette.connectFailedColor)
                    }
                    
                    if validationState == .validating {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                            .frame(height: KitSpace.icon)
                    }
                }
            }
            .font(themeManager.currentTheme.bodyFont)
            .frame(minHeight: KitSpace.icon)
        
            #if os(iOS)
            // divider
            if (isEnabled) {
                // the control outline at rest, where the system's Divider drew
                // its own gray
                Rectangle()
                    .fill(isFocused ? ThemePalette.focusRingColor : themeManager.currentTheme.borderEmphasisColor)
                    .frame(height: 1)
            }
            #endif
        
            // should we show supporting text if input is disabled?
            if let supportingText {
                Text(supportingText)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(foregroundSupportColor)
            }
        }
    }
}

private struct UrTextFieldPreview: View {
    @State private var emptyValue = ""
    @State private var sampleValue = "lorem@ipsum.com"
    
    private let themeManager = ThemeManager.shared
    
    var body: some View {
        VStack {
            // empty text field
            UrTextField(
                text: $emptyValue,
                label: "Your email",
                placeholder: "Placeholder"
            )

            Spacer()
                .frame(height: KitSpace.xxl)

            // populated
            UrTextField(
                text: $sampleValue,
                label: "Your email",
                placeholder: "Placeholder"
            )

            Spacer()
                .frame(height: KitSpace.xxl)

            // populated with supporting text
            UrTextField(
                text: $sampleValue,
                label: "Your email",
                placeholder: "Placeholder",
                supportingText: "Network names must be 6 characters or more"
            )

            Spacer()
                .frame(height: KitSpace.xxl)

            // error exists
            UrTextField(
                text: $sampleValue,
                label: "Your email",
                placeholder: "Placeholder",
                supportingText: "Network name is too short. Try one with at least 6 characters",
                validationState: ValidationState.invalid
            )

            Spacer()
                .frame(height: KitSpace.xxl)

            // disabled input
            UrTextField(
                text: $sampleValue,
                label: "Your email",
                placeholder: "Placeholder",
                isEnabled: false,
                validationState: ValidationState.valid
            )
        }
        .environmentObject(themeManager)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(KitSpace.l)
        .background(themeManager.currentTheme.backgroundColor)
    }
}

#Preview {
    UrTextFieldPreview()
}
