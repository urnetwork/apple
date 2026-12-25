//
//  ConnectPillStack.swift
//  URnetwork
//
//  The connect screen's pill stack (owner, 2026-12-21; the design is mmm
//  design/pro-quality-speed-pill.html): every status pill of the connect
//  screen in one stack in its top right corner, square corners, aligned right
//  on one shared right edge, 6 pt apart. The slow internet pill keeps its own
//  rule (apple/DELAY.md §5.2) and sits above the stack on iOS, a toolbar item
//  on the Mac.
//
//  The sdk's view controller decides the stack
//  (ConnectPillStackViewController, connect_pill_stack_view_controller.go):
//  which pills show, in which order, with which words, tag, icons and
//  accessibility label, and the mode pill's switch between Auto and Speed with
//  its toast. ConnectViewModel holds the controller and publishes its snapshot
//  (ConnectPillStack); this file only draws it, by each pill's tone, with the
//  app's strings for its keys (ConnectPillText) and the app's icons for its
//  icon ids. The kill switch and system stop notices are two of its pills, in
//  the notice box they had before.
//

import SwiftUI
import URnetworkSdk

/// One pill of the stack, as the sdk made it to draw (ConnectPill): the
/// localization keys of its words, the ids of its icons, its tone and whether
/// a tap switches the mode.
struct ConnectPillItem: Identifiable, Equatable {
    // a SdkConnectPillKind* value: one pill of each kind
    let kind: String
    let labelKey: String
    // "" for no tag
    let tagKey: String
    // SdkConnectPillIcon* values, "" for none
    let iconId: String
    let trailingIconId: String
    let accessibilityLabelKey: String
    let tappable: Bool
    // a SdkConnectPillTone* value
    let tone: String

    var id: String { kind }
}

/// The stack, as the sdk's controller decides it (ConnectPillStackSnapshot):
/// the pills that show, top to bottom, and the mode switch's toast. Empty with
/// no controller.
struct ConnectPillStack: Equatable {
    // the snapshot's; 0 for none, as the sdk's start at 1
    var version: Int64 = 0
    var pills: [ConnectPillItem] = []
    // the toast's localization key, "" for none, and the tap it is for: a new
    // one for each tap, so the same words show again
    var toastKey = ""
    var toastId: Int64 = 0
}

extension ConnectPillStack {

    /// Reads the sdk's snapshot, on any thread: the pills whose Visible is
    /// true, in its order.
    init(_ snapshot: SdkConnectPillStackSnapshot) {
        var pills: [ConnectPillItem] = []
        if let list = snapshot.pills {
            for i in 0..<list.len() {
                guard let pill = list.get(i), pill.visible else {
                    continue
                }
                pills.append(ConnectPillItem(
                    kind: pill.kind,
                    labelKey: pill.labelKey,
                    tagKey: pill.tagKey,
                    iconId: pill.iconId,
                    trailingIconId: pill.trailingIconId,
                    accessibilityLabelKey: pill.accessibilityLabelKey,
                    tappable: pill.tappable,
                    tone: pill.tone
                ))
            }
        }
        self.init(
            version: snapshot.version,
            pills: pills,
            toastKey: snapshot.toastKey,
            toastId: snapshot.toastId
        )
    }

    /// The window type a tap on the mode pill switched to (ToggleMode), as
    /// the connect drawer picks it; nil for "" (nothing switched) and any
    /// other.
    static func windowType(_ sdkWindowType: String) -> WindowType? {
        switch sdkWindowType {
        case SdkWindowTypeSpeed:
            return .speed
        case SdkWindowTypeAuto:
            return .auto
        default:
            return nil
        }
    }
}

/// The words of the stack's localization keys (the sdk names them by key, the
/// localizations repo's keys/), in the app's string catalog by their English
/// source. Nil for a key this app does not know, whose pill is not drawn.
enum ConnectPillText {
    static func string(_ key: String) -> String? {
        switch key {
        case "connect_pill_quality":
            return String(localized: "Quality")
        case "connect_pill_speed":
            return String(localized: "Speed")
        case "window_type_auto":
            return String(localized: "Auto")
        case "connect_pill_auto_accessibility":
            return String(localized: "Connection mode Auto, using Quality providers. Switch to Speed.")
        case "connect_pill_speed_accessibility":
            return String(localized: "Connection mode Speed. Switch back to Auto, which uses Quality.")
        case "connect_pill_post_quantum":
            return String(localized: "Post-quantum")
        case "connect_pill_toast_speed":
            return String(localized: "Speed: connects to more providers for the fastest setup. Tap again for Auto.")
        case "connect_pill_toast_auto":
            return String(localized: "Auto: as a Pro member, Auto uses Quality providers.")
        case "kill_switch_notice":
            return String(localized: "Kill switch is on")
        case "system_stop_notice_outside_app":
            return String(localized: "VPN turned off outside the app")
        case "system_stop_notice_outside_app_accessibility":
            return String(localized: "VPN turned off outside the app. Connect to turn it back on.")
        default:
            return nil
        }
    }
}

/// The stack, top right of the connect screen: each pill the sdk shows, top
/// to bottom, on one right edge, 6 pt apart. A pill fades in and out over the
/// slow internet pill's durations (TunnelMotion), sliding unless Reduce
/// Motion is on.
struct ConnectPillStackView: View {
    let stack: ConnectPillStack
    // the screen's more severe state has the top (iOS: ConnectPillStackOverlay)
    var hidden = false
    // a tap on the mode pill (ConnectViewModel.toggleConnectPillMode)
    let toggleMode: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pills = hidden ? [] : stack.pills
        VStack(alignment: .trailing, spacing: 6) {
            ForEach(pills) { pill in
                ConnectPillView(pill: pill, toggleMode: toggleMode)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))
            }
        }
        .animation(.easeOut(duration: TunnelMotion.fadeInDuration), value: pills)
    }
}

#if os(iOS)
/// The stack on iOS, under the slow internet pill. Hidden while the
/// can't-reach banner, or the device clock message in its place, shows, as
/// the pill is: the banner is the more severe state and sits at the top too.
struct ConnectPillStackOverlay: View {
    @ObservedObject private var cantReachPrompt = CantReachUrnetworkPrompt.shared
    @ObservedObject private var deviceClock = DeviceClockMessage.shared
    let stack: ConnectPillStack
    let toggleMode: () -> Void

    var body: some View {
        ConnectPillStackView(
            stack: stack,
            hidden: cantReachPrompt.visible || deviceClock.state.style == .prominent,
            toggleMode: toggleMode
        )
    }
}
#endif

/// One pill, drawn by its tone: the mode pill (control), the post-quantum
/// readout (status), or the notice box (notice). A pill whose words this app
/// does not know is not drawn.
struct ConnectPillView: View {
    let pill: ConnectPillItem
    let toggleMode: () -> Void

    var body: some View {
        if let label = ConnectPillText.string(pill.labelKey) {
            let accessibilityLabel = ConnectPillText.string(pill.accessibilityLabelKey) ?? label
            switch pill.tone {
            case SdkConnectPillToneControl:
                ConnectModePill(pill: pill, label: label, accessibilityLabel: accessibilityLabel, toggleMode: toggleMode)
            case SdkConnectPillToneStatus:
                ConnectStatusPill(pill: pill, label: label, accessibilityLabel: accessibilityLabel)
            default:
                ConnectPillNotice(label: label, accessibilityLabel: accessibilityLabel)
            }
        }
    }
}

/// The mode pill (tone control): the card with the hairline, at least 44 pt
/// tall (a touch target). The mode's icon in its colour, the words, the tag
/// set off by a hairline on its left in the muted colour ("Auto"), then the
/// two arrows. A button, one element, its label the sdk's; a tap switches the
/// mode.
struct ConnectModePill: View {
    let pill: ConnectPillItem
    let label: String
    let accessibilityLabel: String
    let toggleMode: () -> Void

    // scaled with Dynamic Type
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14
    @ScaledMetric(relativeTo: .caption) private var tagSize: CGFloat = 12
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 18
    @ScaledMetric(relativeTo: .caption) private var trailingIconSize: CGFloat = 14

    var body: some View {
        if pill.tappable {
            Button(action: toggleMode) {
                content
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(accessibilityLabel))
            .help(Text(accessibilityLabel))
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(accessibilityLabel))
        }
    }

    private var content: some View {
        HStack(spacing: 8) {
            ConnectPillIcon(iconId: pill.iconId, size: iconSize)
            Text(label)
                .font(.system(size: labelSize, weight: .semibold))
                .foregroundColor(ThemePalette.textColor)
                .lineLimit(1)
            if let tag = ConnectPillText.string(pill.tagKey) {
                Text(tag)
                    .font(.system(size: tagSize, weight: .medium))
                    .foregroundColor(ThemePalette.textMutedColor)
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(ThemePalette.borderBaseColor)
                            .frame(width: 1)
                    }
            }
            ConnectPillIcon(iconId: pill.trailingIconId, size: trailingIconSize)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(ThemePalette.raisedColor)
        .overlay(Rectangle().strokeBorder(ThemePalette.borderBaseColor, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// The post-quantum pill (tone status): the card with the hairline, smaller
/// words in the muted colour after the lock, at least 32 pt tall. A readout,
/// one element.
struct ConnectStatusPill: View {
    let pill: ConnectPillItem
    let label: String
    let accessibilityLabel: String

    // scaled with Dynamic Type
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption) private var iconSize: CGFloat = 14

    var body: some View {
        HStack(spacing: 6) {
            ConnectPillIcon(iconId: pill.iconId, size: iconSize)
            Text(label)
                .font(.system(size: labelSize))
                .foregroundColor(ThemePalette.textMutedColor)
                .lineLimit(1)
            ConnectPillIcon(iconId: pill.trailingIconId, size: iconSize)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(ThemePalette.raisedColor)
        .overlay(Rectangle().strokeBorder(ThemePalette.borderBaseColor, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
    }
}

/// The kill switch and system stop notices (tone notice), in the slow
/// internet pill's container: a black rectangle with square corners in the
/// 35% amber outline (under the light appearance the raised #E9EBEF, its
/// amber the light amber: ThemePalette.noticeBoxColor), at least 30 pt tall,
/// the words in amber on one line. A readout like the pill, not a button:
/// nothing opens from it, and it reads as one element.
/// - "Kill switch is on" (owner, 2026-12-07), while the kill switch is on and
///   the network is disconnected. It says only that the switch is on: what
///   the switch blocks differs by platform.
/// - "VPN turned off outside the app" (owner, 2026-12-17: "System stop always
///   wins"): the VPN was turned off in Settings, in Control Center or by
///   another VPN, and it stays off, kill switch and provide included, until
///   the user connects in the app. It hides the kill switch notice.
/// The sdk decides both (ConnectViewController's notices, which the stack's
/// controller follows); the app hands it the system stop (VPNSystemStop).
struct ConnectPillNotice: View {
    let label: String
    let accessibilityLabel: String

    // the pill's label size, scaled with Dynamic Type
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14

    var body: some View {
        Text(label)
            .font(.system(size: labelSize, weight: .semibold))
            .foregroundColor(.urAmber)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 30)
            .background(ThemePalette.noticeBoxColor)
            .overlay(Rectangle().strokeBorder(Color.urAmber.opacity(0.35), lineWidth: 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(accessibilityLabel))
    }
}

/// A pill's icon, by the sdk's id (SdkConnectPillIcon*): the mock's gem for
/// Quality in the pink, its bolt for Speed in the green, the two arrows and
/// the lock in the muted colour. Nothing for none or an id this app does not
/// know. Decoration: the pill's label says what it means.
struct ConnectPillIcon: View {
    let iconId: String
    let size: CGFloat

    var body: some View {
        switch iconId {
        case SdkConnectPillIconQuality:
            ConnectPillGemShape()
                .stroke(
                    ThemePalette.connectPillQualityColor,
                    style: StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round)
                )
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        case SdkConnectPillIconSpeed:
            symbol("bolt", ThemePalette.connectPillSpeedColor)
        case SdkConnectPillIconSwap:
            symbol("arrow.left.arrow.right", ThemePalette.textMutedColor)
        case SdkConnectPillIconPostQuantum:
            symbol("lock", ThemePalette.textMutedColor)
        default:
            EmptyView()
        }
    }

    private func symbol(_ name: String, _ color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.85, weight: .medium))
            .foregroundColor(color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The mock's gem (a 24 unit grid, drawn as a stroke): the crown's outline,
/// its girdle, and the facets down to the point.
struct ConnectPillGemShape: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }
        var path = Path()
        path.addLines([point(6, 3), point(18, 3), point(22, 9), point(12, 21), point(2, 9)])
        path.closeSubpath()
        path.move(to: point(2, 9))
        path.addLine(to: point(22, 9))
        path.addLines([point(12, 21), point(8, 9), point(12, 3), point(16, 9)])
        path.closeSubpath()
        return path
    }
}

/// The mode switch's toast (ConnectPillStack.toastKey), near the bottom of the
/// connect screen, above the location row: 14 pt corners, 12 by 14 pt of
/// padding, 13 pt words, inverted against the page (ThemePalette
/// .connectPillToastColor). It shows while the sdk's snapshot has it (the
/// controller hides it after ToastMillis), and each tap's toast is a new one
/// (toastId), shown and read again. A screen reader hears it as it shows; it
/// takes no touches, so nothing under it is blocked.
struct ConnectPillToast: View {
    let stack: ConnectPillStack

    // scaled with Dynamic Type
    @ScaledMetric(relativeTo: .footnote) private var textSize: CGFloat = 13

    var body: some View {
        ZStack {
            if let text = ConnectPillText.string(stack.toastKey) {
                Text(text)
                    .font(.system(size: textSize))
                    .foregroundColor(ThemePalette.connectPillToastTextColor)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(ThemePalette.connectPillToastColor)
                    )
                    .id(stack.toastId)
                    .transition(.opacity)
                    .onAppear {
                        ProductUpdatesRow.announce(text)
                    }
            }
        }
        .animation(.easeOut(duration: TunnelMotion.fadeOutDuration), value: stack.toastKey)
        .animation(.easeOut(duration: TunnelMotion.fadeOutDuration), value: stack.toastId)
        .allowsHitTesting(false)
    }
}
