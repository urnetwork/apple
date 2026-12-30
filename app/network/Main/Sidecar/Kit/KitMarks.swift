//
//  KitMarks.swift
//  URnetwork
//
//  The one look of each control on iPhone, iPad and Mac (DESIGNSTYLE.md,
//  "Controls: one look for each kind"): the switch, the check box, the check
//  of a chosen row, the segmented control, the slider, the field's box and the
//  spinner. A state changes a colour or a position, never a shape, and what
//  can't be used now is the same control at 38%.
//

import SwiftUI

/// What the pointer or a press lays over a control's part: 8% or 12%.
private struct KitControlWashKey: EnvironmentKey {
    static let defaultValue: Double = 0
}

extension EnvironmentValues {
    var kitControlWash: Double {
        get { self[KitControlWashKey.self] }
        set { self[KitControlWashKey.self] = newValue }
    }
}

/// Holds the look still and tells the control's mark that it is under the
/// pointer or pressed.
struct KitControlButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        KitControlPress(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct KitControlPress<Label: View>: View {
    @State private var isHovered = false

    let isPressed: Bool
    @ViewBuilder let label: Label

    var body: some View {
        label
            .environment(\.kitControlWash, isPressed ? KitColor.pressedWash : isHovered ? KitColor.hoverWash : 0)
            .onHover { isHovered = $0 }
    }
}

/// The switch as it is drawn. It takes no press of its own. While a change is
/// on its way for over a second a spinner stands in the drawing's place; what
/// holds the focus and is read aloud is the same element before and after.
struct KitSwitchMark: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.kitControlWash) private var wash
    @State private var isSlow = false

    let isOn: Bool
    var isBusy = false

    var body: some View {
        Capsule()
            .fill(isOn ? ThemePalette.accentMarkColor : ThemePalette.controlOffColor)
            // a blue part gets darker, an off one takes the text's color
            .overlay(Capsule().fill((isOn ? KitColor.darken : ThemePalette.textColor).opacity(wash)))
            // leading and trailing change places in a right-to-left language
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(ThemePalette.switchThumbColor)
                    .frame(width: KitControlSize.switchThumb, height: KitControlSize.switchThumb)
                    .padding(.horizontal, KitControlSize.switchInset)
            }
            .opacity(isSlow ? 0 : isEnabled ? 1 : KitColor.disabledOpacity)
            .overlay {
                if isSlow {
                    KitSpinner(isInline: true)
                }
            }
            .frame(width: KitControlSize.switchWidth, height: KitControlSize.switchHeight)
            .animation(.easeInOut(duration: 0.2), value: isOn)
            .task(id: isBusy) {
                isSlow = false
                guard isBusy,
                      (try? await Task.sleep(nanoseconds: KitControlSize.busyNanoseconds)) != nil else { return }
                isSlow = true
            }
            .accessibilityHidden(true)
    }
}

/// The box of a check box, drawn.
struct KitBoxMark: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.kitControlWash) private var wash
    @EnvironmentObject private var themeManager: ThemeManager

    let isOn: Bool

    var body: some View {
        let box = RoundedRectangle(cornerRadius: KitControlSize.boxRadius)
        ZStack {
            if isOn {
                box.fill(ThemePalette.accentMarkColor)
                    .overlay(box.fill(KitColor.darken.opacity(wash)))
                Image(systemName: "checkmark")
                    .font(KitControlSize.boxCheckFont)
                    .foregroundColor(themeManager.currentTheme.onAccentTextColor)
            } else {
                box.fill(ThemePalette.textColor.opacity(wash))
                box.strokeBorder(ThemePalette.controlOffColor, lineWidth: KitControlSize.boxEdge)
            }
        }
        .frame(width: KitControlSize.box, height: KitControlSize.box)
        .opacity(isEnabled ? 1 : KitColor.disabledOpacity)
        .accessibilityHidden(true)
    }
}

/// Several of a list, or "I agree", before a button acts: the box stands at
/// the start of its row, and the whole row turns it.
struct KitCheckBoxStyle: ToggleStyle {
    /// false where the label has a press of its own, such as a link: then
    /// only the box is pressed
    var takesLabel = true
    /// a save is on its way: no press is taken and the look stays
    var isBusy = false

    func makeBody(configuration: Configuration) -> some View {
        let turn = {
            if !isBusy {
                configuration.isOn.toggle()
            }
        }
        return Group {
            if takesLabel {
                Button {
                    turn()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: KitSpace.m) {
                        KitBoxMark(isOn: configuration.isOn)
                        configuration.label
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: KitSpace.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(KitControlButtonStyle())
            } else {
                HStack(spacing: KitSpace.xs) {
                    Button {
                        turn()
                    } label: {
                        KitBoxMark(isOn: configuration.isOn)
                            .frame(minWidth: KitSpace.target, minHeight: KitSpace.target)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KitControlButtonStyle())
                    configuration.label
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        // a screen reader hears "check box, checked" on the Mac
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { configuration.isOn }, set: { _ in turn() })) {
                configuration.label
            }
            #if os(macOS)
            .toggleStyle(.checkbox)
            #else
            .toggleStyle(.switch)
            #endif
        }
    }
}

struct KitCheckBox<Label: View>: View {
    @Binding var isOn: Bool
    var isEnabled = true
    var isBusy = false
    var takesLabel = true
    @ViewBuilder var label: () -> Label

    var body: some View {
        Toggle(isOn: $isOn) {
            label()
        }
        .toggleStyle(KitCheckBoxStyle(takesLabel: takesLabel, isBusy: isBusy))
        .disabled(!isEnabled)
    }
}

/// The check at the end of the chosen row. Where nothing is chosen its space
/// stays.
struct KitCheck: View {
    @Environment(\.isEnabled) private var isEnabled

    let isChosen: Bool

    var body: some View {
        Image(systemName: "checkmark")
            .font(KitControlSize.rowCheckFont)
            .foregroundColor(ThemePalette.accentTextColor)
            .frame(width: KitControlSize.check, height: KitControlSize.check)
            .opacity(isChosen ? (isEnabled ? 1 : KitColor.disabledOpacity) : 0)
            .accessibilityHidden(true)
    }
}

/// One of two to four, each a word or two.
struct KitSegmented<ID: Hashable>: View {
    @EnvironmentObject private var themeManager: ThemeManager

    /// names the choice to a screen reader
    let label: String
    let options: [KitOption<ID>]
    let selected: ID
    let onSelect: (ID) -> Void

    var body: some View {
        // each segment as wide as the widest label asks
        KitEqualColumns(gap: 0) {
            ForEach(options) { option in
                segment(option)
            }
        }
        .padding(KitSpace.xs)
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.small)
                .strokeBorder(themeManager.currentTheme.borderEmphasisColor, lineWidth: KitSpace.hairline)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: label))
    }

    private func segment(_ option: KitOption<ID>) -> some View {
        let isChosen = option.id == selected
        return Button {
            // one on the chosen segment is told too
            onSelect(option.id)
        } label: {
            HStack(spacing: KitSpace.xs) {
                if isChosen {
                    Image(systemName: "checkmark")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                Text(verbatim: option.label)
                    .lineLimit(1)
            }
            .font(themeManager.currentTheme.kitDetailFont)
            .foregroundColor(ThemePalette.textColor)
            .frame(maxWidth: .infinity, minHeight: KitControlSize.chip)
            .padding(.horizontal, KitSpace.s)
            .background(
                isChosen ? ThemePalette.chosenColor : .clear,
                in: RoundedRectangle(cornerRadius: KitControlSize.boxRadius)
            )
            .modifier(KitHoverFill(isOn: !isChosen, radius: KitControlSize.boxRadius))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!option.isEnabled)
        .opacity(option.isEnabled ? 1 : KitColor.disabledOpacity)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension KitSegmented {
    /// For a setting: a press on the chosen word writes nothing.
    init(label: String, options: [KitOption<ID>], selection: Binding<ID>) {
        self.init(label: label, options: options, selected: selection.wrappedValue) { next in
            if next != selection.wrappedValue {
                selection.wrappedValue = next
            }
        }
    }
}

/// The fill of a chip or a segment under the pointer.
struct KitHoverFill: ViewModifier {
    @State private var isHovered = false

    let isOn: Bool
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .background(
                isOn && isHovered ? ThemePalette.connectShapeHoverColor : .clear,
                in: RoundedRectangle(cornerRadius: radius)
            )
            .onHover { isHovered = $0 }
    }
}

/// About how much. The system's slider lies over the drawing and takes the
/// drag, the keys and the screen reader.
struct KitSlider: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var direction

    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>

    private var part: CGFloat {
        let span = range.upperBound - range.lowerBound
        return 0 < span ? min(max((value - range.lowerBound) / span, 0), 1) : 0
    }

    var body: some View {
        GeometryReader { held in
            let thumb = KitControlSize.sliderThumb
            let at = max(held.size.width - thumb, 0) * part
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(ThemePalette.controlOffColor)
                    .frame(height: KitControlSize.sliderTrack)
                Capsule()
                    .fill(ThemePalette.accentMarkColor)
                    .frame(width: at + thumb / 2, height: KitControlSize.sliderTrack)
                Circle()
                    .fill(ThemePalette.accentMarkColor)
                    .frame(width: thumb, height: thumb)
                    .offset(x: direction == .rightToLeft ? -at : at)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: KitSpace.target)
        .opacity(isEnabled ? 1 : KitColor.disabledOpacity)
        .accessibilityHidden(true)
        // nearly clear, and still the one that is touched
        .overlay {
            Slider(value: $value, in: range)
                .opacity(KitColor.unseen)
        }
    }
}

/// A ring that turns: 16 beside words and in a button, 24 alone.
struct KitSpinner: View {
    @Environment(\.accessibilityReduceMotion) private var isReduced
    @State private var isTurned = false

    var label: Text?
    var isInline = false
    /// the color of a button's words, in one
    var color: Color?

    private var size: CGFloat { isInline ? KitControlSize.spinnerInline : KitControlSize.spinnerAlone }

    var body: some View {
        VStack(spacing: KitSpace.s) {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(
                    color ?? ThemePalette.textMutedColor,
                    style: StrokeStyle(lineWidth: KitControlSize.spinnerLine, lineCap: .round)
                )
                .padding(KitControlSize.spinnerInset)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(isTurned ? 360 : 0))
                .onAppear {
                    guard !isReduced else { return }
                    withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                        isTurned = true
                    }
                }
            if let label {
                label
                    .foregroundColor(ThemePalette.textMutedColor)
            }
        }
        // a screen reader hears it as the system's
        .accessibilityRepresentation {
            if let label {
                ProgressView { label }
            } else {
                ProgressView()
            }
        }
    }
}

/// The one field: radius 8, all four edges, no fill. A search field is round.
struct KitFieldBox: ViewModifier {
    var isFocused = false
    var isWrong = false
    var isSearch = false

    func body(content: Content) -> some View {
        let edge = isWrong
            ? ThemePalette.dangerColor
            : isFocused ? ThemePalette.accentMarkColor : ThemePalette.borderEmphasisColor
        let radius = isSearch ? KitSpace.row / 2 : KitRadius.small
        return content
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(edge, lineWidth: KitSpace.hairline)
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    func kitFieldBox(isFocused: Bool = false, isWrong: Bool = false, isSearch: Bool = false) -> some View {
        modifier(KitFieldBox(isFocused: isFocused, isWrong: isWrong, isSearch: isSearch))
    }

    /// A field of a screen that had the system's rounded one, or a filled or
    /// bare one: its box, and the edge in blue while it has the focus.
    func kitBoxedField(isWrong: Bool = false, isSearch: Bool = false) -> some View {
        modifier(KitBoxedField(isWrong: isWrong, isSearch: isSearch))
    }
}

private struct KitBoxedField: ViewModifier {
    @FocusState private var isFocused: Bool

    var isWrong = false
    var isSearch = false

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, KitSpace.m)
            .padding(.vertical, KitSpace.s)
            .frame(maxWidth: .infinity, minHeight: KitSpace.target, alignment: .leading)
            .contentShape(Rectangle())
            .kitFieldBox(isFocused: isFocused, isWrong: isWrong, isSearch: isSearch)
    }
}

/// Every control in its states, for the eye in both themes.
#Preview("Controls") {
    VStack(alignment: .leading, spacing: KitSpace.m) {
        ForEach([true, false], id: \.self) { isEnabled in
            HStack(spacing: KitSpace.m) {
                KitSwitchMark(isOn: false)
                KitSwitchMark(isOn: true)
                KitSwitchMark(isOn: true, isBusy: true)
                KitBoxMark(isOn: false)
                KitBoxMark(isOn: true)
                KitCheck(isChosen: true)
                KitSpinner(isInline: true)
                KitSpinner()
            }
            .disabled(!isEnabled)
            KitSegmented(
                label: "", options: [KitOption(id: 0, label: "One"), KitOption(id: 1, label: "Two")],
                selected: 0, onSelect: { _ in }
            )
            .disabled(!isEnabled)
            KitSlider(value: .constant(0.4), range: 0...1)
                .disabled(!isEnabled)
            Text(verbatim: "Field")
                .padding(KitSpace.m)
                .kitFieldBox()
            Text(verbatim: "Search")
                .padding(KitSpace.m)
                .kitFieldBox(isFocused: true, isSearch: true)
        }
    }
    .padding(KitSpace.l)
    .environmentObject(ThemeManager.shared)
}
