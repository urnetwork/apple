//
//  ExactTextField.swift
//  URnetwork
//
//  A field for a name that has to be typed exactly before something is deleted:
//  the keyboard corrects, capitalizes and offers nothing, and quotes stay as they
//  are typed. It is in any script, so the keyboard is the person's own.
//

import SwiftUI

struct ExactTextField: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    @Binding var text: String
    var isEnabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            ExactTextInput(label: label, text: $text)
                .modifier(BotFieldShape())
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : KitColor.disabledOpacity)
        }
    }
}

#if os(iOS)
private struct ExactTextInput: UIViewRepresentable {
    let label: String
    @Binding var text: String

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        BittensorKeyWordField.quiet(field)
        field.keyboardType = .default
        field.returnKeyType = .done
        field.font = KitTextFace.body.font(at: context.environment.dynamicTypeSize)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(ThemePalette.typedTextColor)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        if field.text != text {
            field.text = text
        }
        field.isEnabled = context.environment.isEnabled
        field.accessibilityLabel = label
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        @objc func changed(_ field: UITextField) {
            text.wrappedValue = field.text ?? ""
        }

        /// Return only puts the keyboard away: it never deletes.
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return true
        }
    }
}
#else
private struct ExactTextInput: NSViewRepresentable {
    let label: String
    @Binding var text: String

    func makeNSView(context: Context) -> BittensorKeyWordTextField {
        // which quiets its editor as soon as it is typed in
        let field = BittensorKeyWordTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isAutomaticTextCompletionEnabled = false
        field.font = KitTextFace.body.font(at: context.environment.dynamicTypeSize)
        field.textColor = NSColor(ThemePalette.typedTextColor)
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: BittensorKeyWordTextField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text {
            field.stringValue = text
        }
        field.isEnabled = context.environment.isEnabled
        field.setAccessibilityLabel(label)
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            text.wrappedValue = field.stringValue
        }
    }
}
#endif
