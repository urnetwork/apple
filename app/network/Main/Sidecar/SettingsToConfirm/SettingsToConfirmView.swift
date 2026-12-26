//
//  SettingsToConfirmView.swift
//  URnetwork
//
//  "Settings to confirm" (D-UI-109): each setting at the value that holds now,
//  why it waits, and one button for all that is chosen. Another value is set on
//  the setting's own page.
//

import SwiftUI
import URnetworkSdk

struct SettingsToConfirmView: View {
    var body: some View {
        SidecarScreen(open: SettingsToConfirmController.init) { held, controller in
            SettingsToConfirmPage(screen: held ?? SettingsToConfirmScreen(), controller: controller)
        }
    }
}

private struct SettingsToConfirmPage: View {
    let screen: SettingsToConfirmScreen
    let controller: SettingsToConfirmController?

    private var isEnabled: Bool { !screen.isSaving && controller != nil }

    var body: some View {
        KitScreen(title: sidecarText("settings_confirm_title")) {
            KitOutcome(SettingsToConfirmWords.failed(screen.failedReasonId))
            KitRead(
                shown: screen.shown,
                words: .page(
                    empty: sidecarText("settings_approvals_empty"), failed: sidecarText("something_went_wrong")
                ),
                skeletonCount: 3,
                onRetry: { controller?.retry() }
            ) {
                if !screen.rows.isEmpty {
                    KitPageNote(sidecarText("settings_confirm_line"))
                }
                if let models = SettingsToConfirmWords.models(screen) {
                    KitNote(text: models, tone: .caution)
                        .padding(.top, KitSpace.gap(.block))
                }
                ForEach(screen.rows) { setting($0) }
                // the end of what Confirm answers
                KitRequestEnd()
                if !screen.notUsed.isEmpty {
                    notUsed
                }
            }
        }
        .kitFoot(isShown: !screen.rows.isEmpty, request: screen.asked) {
            KitButton(
                action: KitAction(
                    label: SettingsToConfirmWords.confirm(screen),
                    isEnabled: screen.canConfirm && controller != nil,
                    needsAll: true
                ) { controller?.confirm(screen) },
                weight: .primary, isFullWidth: true, isBusy: screen.isSaving
            )
        }
    }

    /// The value that holds now, and of an unclear one the other beside it,
    /// neither chosen before the person chose.
    private func setting(_ row: SettingsToConfirmScreen.Row) -> some View {
        KitSection(
            title: SettingsToConfirmWords.label(row.setting.id), note: SettingsToConfirmWords.why(row.setting)
        ) {
            KitGroup {
                KitRow(
                    title: SettingsToConfirmWords.value(row.setting.value, of: row.setting.id),
                    supporting: sidecarText("settings_confirm_yours"),
                    end: .choice(isChosen: row.choiceId == SdkSidecarSettingChoiceKeep),
                    isEnabled: isEnabled,
                    isWhole: true,
                    action: { controller?.choose(SdkSidecarSettingChoiceKeep, for: row) }
                )
                if let theirs = row.setting.theirs {
                    let title = SettingsToConfirmWords.value(theirs, of: row.setting.id)
                    let whose = SettingsToConfirmWords.theirs(row.setting.deviceName)
                    if row.canChooseTheirs {
                        KitRow(
                            title: title,
                            supporting: whose,
                            end: .choice(isChosen: row.choiceId == SdkSidecarSettingChoiceTheirs),
                            isEnabled: isEnabled,
                            isWhole: true,
                            action: { controller?.choose(SdkSidecarSettingChoiceTheirs, for: row) }
                        )
                    } else {
                        // only shown: it is set on its own page
                        KitRow(title: title, supporting: whose, isWhole: true)
                    }
                }
            }
        }
        .privacySensitive()
    }

    private var notUsed: some View {
        KitSection(
            title: sidecarText("settings_confirm_not_used"), note: sidecarText("settings_confirm_not_used_line")
        ) {
            KitGroup {
                ForEach(screen.notUsed) { choice in
                    KitRow(
                        title: SettingsToConfirmWords.label(choice.id),
                        supporting: [
                            SettingsToConfirmWords.value(choice.value, of: choice.id),
                            SettingsToConfirmWords.theirs(choice.deviceName),
                        ].joined(separator: "\n"),
                        isWhole: true
                    )
                }
            }
        }
        .privacySensitive()
    }
}

/// The settings that a run waits for, over its answers.
struct SettingsToConfirmRows: View {
    let settings: [SettingToConfirm]

    var body: some View {
        KitGroup {
            ForEach(settings) { setting in
                KitRow(
                    title: SettingsToConfirmWords.label(setting.id),
                    supporting: SettingsToConfirmWords.inRun(setting),
                    isWhole: true
                )
            }
        }
        .privacySensitive()
    }
}

// MARK: what leads to the page

/// On the Bot's page while a setting waits, with what the Bot can't do
/// meanwhile.
struct SettingsToConfirmNotice: View {
    @ObservedObject var settings: BotHolder<SettingsToConfirmController>
    let onOpen: () -> Void

    var body: some View {
        if let screen = settings.screen, !screen.rows.isEmpty {
            KitSection {
                KitGroup {
                    KitRow(
                        title: sidecarText("settings_confirm_title"),
                        supporting: SettingsToConfirmWords.models(screen),
                        end: .go(screen.rows.count.formatted()),
                        isWhole: true,
                        action: onOpen
                    )
                }
            }
        }
    }
}

private struct SettingsToConfirmCountKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    /// How many settings wait, 0 where the page has only what isn't used any
    /// more, and nil where it has nothing, or nobody reads it.
    var settingsToConfirmCount: Int? {
        get { self[SettingsToConfirmCountKey.self] }
        set { self[SettingsToConfirmCountKey.self] = newValue }
    }
}

extension View {
    /// Reads how many settings wait while this shows, for the row in Settings.
    func readsSettingsToConfirm() -> some View {
        modifier(SettingsToConfirmReading())
    }
}

private struct SettingsToConfirmReading: ViewModifier {
    @State private var count: Int?

    func body(content: Content) -> some View {
        content
            .environment(\.settingsToConfirmCount, count)
            .background {
                SidecarScreen(isPart: true, open: SettingsToConfirmController.init) { screen, _ in
                    let waiting = screen?.count
                    Color.clear
                        .accessibilityHidden(true)
                        .onAppear { count = waiting }
                        .kitOnChange(of: waiting) { count = $0 }
                }
            }
    }
}
