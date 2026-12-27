//
//  NoticeSettingsView.swift
//  URnetwork
//
//  Settings, Notifications (iPhone and iPad): what the closed app tells of, one
//  switch for each, and the hours in which it does so without a sound. The
//  sdk's host keeps it on this device (sidecar_notice_settings_view_controller.go).
//

#if os(iOS)
import SwiftUI
import URnetworkSdk

struct NoticeSettingsScreen: SidecarScreenValue {
    struct Row: Identifiable, Equatable {
        /// an SdkSidecarNoticeRow*
        let id: String
        let isOn: Bool
        /// an SdkSidecarNoticeBlocked*, "" for a switch that works
        let blockedId: String
    }

    let version: Int64
    let rows: [Row]
    let isQuietOn: Bool
    /// minutes after midnight, the phone's own time
    let quietFrom: Int
    let quietTo: Int
    let errorId: String

    var isBlocked: Bool { rows.contains { $0.blockedId == SdkSidecarNoticeBlockedOs } }
}

final class NoticeSettingsController: SidecarScreenController {
    private let settings: SdkSidecarNoticeSettingsViewController

    init(_ settings: SdkSidecarNoticeSettingsViewController) {
        self.settings = settings
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = settings.add(NoticeSettingsChanges(changed))
        return { sub?.close() }
    }

    func start() { settings.start() }
    func stop() { settings.stop() }
    func close() { settings.close() }

    func read(after held: NoticeSettingsScreen?) -> NoticeSettingsScreen? {
        settings.getSnapshotSince(held?.version ?? 0).map { snapshot in
            NoticeSettingsScreen(
                version: snapshot.version,
                rows: sidecarValues(snapshot.rows?.len(), { snapshot.rows?.get($0) }) {
                    .init(id: $0.kindId, isOn: $0.on, blockedId: $0.blockedId)
                },
                isQuietOn: snapshot.quietOn,
                quietFrom: snapshot.quietFromMinute,
                quietTo: snapshot.quietToMinute,
                errorId: snapshot.errorId
            )
        }
    }

    // MARK: what the person does. Each returns at once

    func setOn(_ kindId: String, _ isOn: Bool) { settings.setOn(kindId, on: isOn) }
    func setQuiet(_ isOn: Bool) { settings.setQuiet(isOn) }
    func setQuietHours(from: Int, to: Int) { settings.setQuietHours(from, toMinute: to) }
}

/// How the sdk calls back, on a thread of its own.
private final class NoticeSettingsChanges: NSObject, SdkSidecarNoticeSettingsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func noticeSettingsChanged() { changed() }
}

enum NoticeSettingsWords {
    /// A row's name and what it covers, nil for one that this build doesn't
    /// know.
    static func row(_ kindId: String) -> (title: String, hint: String?)? {
        switch kindId {
        case SdkSidecarNoticeRowApproval:
            return (sidecarText("sidecar_notices_approvals"), sidecarText("sidecar_notices_approvals_hint"))
        case SdkSidecarNoticeRowFinish:
            return (sidecarText("sidecar_notices_finishes"), sidecarText("sidecar_notices_finishes_hint"))
        case SdkSidecarNoticeRowMail:
            return (sidecarText("sidecar_notices_mail"), nil)
        case SdkSidecarNoticeRowSecurity:
            return (sidecarText("sidecar_notices_security"), sidecarText("sidecar_notices_security_hint"))
        default:
            return nil
        }
    }
}

struct NoticeSettingsView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var host: SidecarHost

    @StateObject private var settings = SidecarScreenHolder<() -> NoticeSettingsController?, NoticeSettingsController> { $0() }

    var body: some View {
        KitScreen(title: sidecarText("sidecar_notices_title")) {
            if let screen = settings.screen {
                NoticeSettingsPage(screen: screen, controller: settings.controller, onAllow: allow)
            } else {
                KitSection {
                    KitSkeleton(count: 4)
                }
            }
        }
        .onAppear { follow(isShown: true) }
        .onDisappear { follow(isShown: false) }
        .kitOnChange(of: scenePhase) { follow(isShown: $0 != .background) }
    }

    private func follow(isShown: Bool) {
        settings.follow(host.openNoticeSettings(), id: "notices", isShown: isShown)
    }

    /// iOS asks once. After a no only its own settings help.
    private func allow() {
        Task {
            if await BotProgramNotice.isBlocked() {
                BotProgramNotice.openSystemSettings()
            } else {
                await BotProgramNotice.ask()
                host.noticesAllowedChanged()
            }
        }
    }
}

private struct NoticeSettingsPage: View {
    let screen: NoticeSettingsScreen
    let controller: NoticeSettingsController?
    let onAllow: () -> Void

    var body: some View {
        if screen.isBlocked {
            KitSection {
                KitMessage(
                    text: sidecarText("sidecar_notices_blocked"),
                    action: KitAction(label: String(localized: "Open Settings"), run: onAllow),
                    isInCard: true
                )
            }
        }
        if screen.errorId == SdkSidecarNoticeErrorNotSaved {
            KitSection {
                BurnerLine(text: sidecarText("sidecar_notices_not_saved"), tone: .caution)
            }
        }
        KitSection {
            KitRows(rows: screen.rows.filter { NoticeSettingsWords.row($0.id) != nil }) { row in
                if let words = NoticeSettingsWords.row(row.id) {
                    KitRow(
                        title: words.title,
                        supporting: words.hint,
                        end: .toggle(isOn: row.isOn) { controller?.setOn(row.id, $0) },
                        isEnabled: row.blockedId.isEmpty && controller != nil,
                        isWhole: true
                    )
                }
            }
        }
        KitSection(note: sidecarText("sidecar_notices_quiet_hint")) {
            KitGroup {
                KitRow(
                    title: sidecarText("sidecar_notices_quiet"),
                    end: .toggle(isOn: screen.isQuietOn) { controller?.setQuiet($0) },
                    isWhole: true
                )
                if screen.isQuietOn {
                    NoticeHour(label: sidecarText("sidecar_notices_quiet_from"), minute: screen.quietFrom) {
                        controller?.setQuietHours(from: $0, to: screen.quietTo)
                    }
                    NoticeHour(label: sidecarText("sidecar_notices_quiet_to"), minute: screen.quietTo) {
                        controller?.setQuietHours(from: screen.quietFrom, to: $0)
                    }
                }
            }
        }
    }
}

/// A time of day, kept as minutes after midnight.
struct NoticeHour: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let label: String
    let minute: Int
    let onMinute: (Int) -> Void

    /// a zone without summer time, so that each minute of the day is there once
    private static let zone = TimeZone(secondsFromGMT: 0) ?? .current

    static func date(minute: Int) -> Date { Date(timeIntervalSinceReferenceDate: TimeInterval(minute * 60)) }

    static func minute(of date: Date) -> Int {
        let minutes = Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down))
        let day = 24 * 60
        return ((minutes % day) + day) % day
    }

    var body: some View {
        DatePicker(
            selection: Binding(get: { Self.date(minute: minute) }, set: { onMinute(Self.minute(of: $0)) }),
            displayedComponents: .hourAndMinute
        ) {
            Text(verbatim: label)
                .font(themeManager.currentTheme.kitBodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
        }
        .environment(\.timeZone, Self.zone)
        .padding(.horizontal, KitSpace.edge)
        .frame(minHeight: KitSpace.row)
    }
}
#endif
