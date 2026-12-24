//
//  BotFormParts.swift
//  URnetwork
//
//  What the forms of programs and templates are made of: a field, a time of
//  day, a day, and one of a few lengths of time.
//

import SwiftUI

/// One line whose text is the person's from its first letter on: what the
/// controller makes of it never moves the cursor. A note under it says what is
/// wrong with it.
struct BotFormField: View {
    enum Kind {
        case text
        case amount
        /// a branch, a site or an address: nothing in it is corrected
        case name
        /// one of them on each line
        case names
        /// sentences over several lines
        case words
        case secret
    }

    @EnvironmentObject private var themeManager: ThemeManager
    @State private var text: String

    let label: String
    let kind: Kind
    let note: String?
    /// what stands in it while it is empty: how a thing is written
    let hint: String
    let isEnabled: Bool
    let onChange: (String) -> Void

    init(
        label: String,
        value: String,
        kind: Kind = .text,
        note: String? = nil,
        hint: String = "",
        isEnabled: Bool = true,
        onChange: @escaping (String) -> Void
    ) {
        self.label = label
        self.kind = kind
        self.note = note
        self.hint = hint
        self.isEnabled = isEnabled
        self.onChange = onChange
        _text = State(initialValue: value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitDetailFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .accessibilityHidden(true)
            field
                .textFieldStyle(.plain)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(isEnabled ? ThemePalette.typedTextColor : themeManager.currentTheme.textMutedColor)
                .disabled(!isEnabled)
                .autocorrectionDisabled(!isWritten)
                #if os(iOS)
                .textInputAutocapitalization(isWritten ? .sentences : .never)
                .keyboardType(kind == .amount ? Self.amountKeyboard : .default)
                #endif
                .accessibilityLabel(Text(verbatim: label))
                .modifier(BotFieldShape())
            if let note {
                KitNote(text: note)
            }
        }
        .onChange(of: text, perform: onChange)
    }

    /// the person's own sentences, which the keyboard may help with
    private var isWritten: Bool { kind == .text || kind == .words }

    #if os(iOS)
    /// The sdk reads an amount with a point in every language, and the pad of
    /// numbers has the language's own sign alone.
    private static var amountKeyboard: UIKeyboardType {
        Locale.current.decimalSeparator ?? "." == "." ? .decimalPad : .numbersAndPunctuation
    }
    #endif

    @ViewBuilder
    private var field: some View {
        switch kind {
        case .secret:
            SecureField("", text: $text)
        case .names, .words:
            TextField("", text: $text, axis: .vertical)
                .lineLimit(1...6)
        case .text, .amount, .name:
            TextField("", text: $text, prompt: hint.isEmpty ? nil : Text(verbatim: hint))
        }
    }
}

/// A time of day, which is of no zone: the page says the zone beside it.
struct BotTimeSheet: View {
    @State private var at: Date

    let title: String
    let onTime: (_ hour: Int, _ minute: Int) -> Void

    init(title: String, hour: Int, minute: Int, onTime: @escaping (_ hour: Int, _ minute: Int) -> Void) {
        self.title = title
        self.onTime = onTime
        _at = State(initialValue: BotDayTime.date(hour: hour, minute: minute))
    }

    var body: some View {
        KitSheet(heading: title) {
            DatePicker(selection: $at, displayedComponents: .hourAndMinute) {
                Text(verbatim: title)
            }
            #if os(iOS)
            .datePickerStyle(.wheel)
            #else
            .datePickerStyle(.stepperField)
            #endif
            .labelsHidden()
            .environment(\.timeZone, BotDayTime.zone)
            .frame(maxWidth: .infinity)
            .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done")) {
                    let time = BotDayTime.time(at)
                    onTime(time.hour, time.minute)
                },
                weight: .primary, isFullWidth: true
            )
        }
    }
}

/// A day, answered as the calendar's own and no moment in some zone.
struct BotDaySheet: View {
    @State private var at: Date

    let title: String
    let onDay: (_ day: String) -> Void

    init(title: String, day: String, now: Date = Date(), onDay: @escaping (_ day: String) -> Void) {
        self.title = title
        self.onDay = onDay
        _at = State(initialValue: BotDayTime.date(day: day) ?? BotDayTime.today(now: now))
    }

    var body: some View {
        KitSheet(heading: title) {
            DatePicker(selection: $at, displayedComponents: .date) {
                Text(verbatim: title)
            }
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.timeZone, BotDayTime.zone)
            .padding(.top, KitSpace.gap(.block))
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done")) { onDay(BotDayTime.day(at)) },
                weight: .primary, isFullWidth: true
            )
        }
    }
}

/// One of a few, taken at the tap.
struct BotPickSheet<Choice: Hashable>: View {
    let title: String
    let choices: [Choice]
    let selected: Choice
    let words: (Choice) -> String
    let onPick: (Choice) -> Void

    var body: some View {
        KitSheet(heading: title) {
            KitSection {
                KitGroup {
                    ForEach(choices, id: \.self) { choice in
                        KitRow(title: words(choice), end: .choice(isChosen: choice == selected), isWhole: true) {
                            onPick(choice)
                        }
                    }
                }
            }
        } foot: {
            EmptyView()
        }
    }
}
