//
//  SettingsToConfirmController.swift
//  URnetwork
//
//  The settings that wait for the person since one of their devices was
//  removed (D-UI-109), over the sdk's SidecarSettingsToConfirmViewController:
//  what holds until they answer, and why each waits.
//

import Foundation
import URnetworkSdk

/// A setting that waits. A run that waits for the models' shows the same.
struct SettingToConfirm: Identifiable, Equatable {
    struct Value: Equatable {
        struct Field: Equatable {
            let name: String
            let value: String
        }

        /// an SdkSidecarSettingValue*
        let kindId: String
        var text = ""
        var items: [String] = []
        var fields: [Field] = []
    }

    /// an SdkSidecarSetting* name, or one of a newer sdk's
    let id: String
    /// what holds until the person answers
    let value: Value
    /// what the removed device set, nil where only its own counts
    let theirs: Value?
    /// an SdkSidecarSetting* reason, such as SdkSidecarSettingWritten
    let reasonId: String
    /// written by a person, "" where it can't be read
    let deviceName: String
    /// what the setting limits waits for the answer
    let waits: Bool
}

struct SettingsToConfirmScreen: SidecarScreenValue {
    struct Row: Identifiable, Equatable {
        let setting: SettingToConfirm
        /// an SdkSidecarSettingChoice*, "" for one that is left open
        let choiceId: String
        let canChooseTheirs: Bool

        var id: String { setting.id }
    }

    /// A choice of the removed device that limits nothing, so nothing waits for
    /// it.
    struct NotUsed: Identifiable, Equatable {
        let id: String
        let value: SettingToConfirm.Value
        let deviceName: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var rows: [Row] = []
    var notUsed: [NotUsed] = []
    /// agents call no model until the person answers: none at all, or none but
    /// those on the device
    var doModelsWait = false
    var doRemoteModelsWait = false
    /// names what is shown and chosen, for Confirm
    var revision = ""
    var chosenCount = 0
    var canConfirm = false
    var isSaving = false
    /// an SdkSidecarSettingsToConfirm* value, or why the storage can't be used
    var failedReasonId = ""

    /// How many wait, nil where the page has nothing at all.
    var count: Int? { rows.isEmpty && notUsed.isEmpty ? nil : rows.count }

    /// What Confirm decides on, which has to have been on the screen.
    var asked: AnyHashable? {
        rows.isEmpty ? nil : AnyHashable(rows.map { SettingsToConfirmWords.asked($0.setting) })
    }
}

final class SettingsToConfirmController: SidecarScreenController {
    private let settings: SdkSidecarSettingsToConfirmViewController

    init?(_ source: SidecarSource) {
        guard let settings = source.sidecar.openSettings(toConfirmViewController: source.api) else { return nil }
        self.settings = settings
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = settings.add(SettingsToConfirmChanges(changed))
        return { sub?.close() }
    }

    func start() { settings.start() }
    func stop() { settings.stop() }
    func close() { settings.close() }

    func read(after held: SettingsToConfirmScreen?) -> SettingsToConfirmScreen? {
        guard let snapshot = settings.getSnapshot(), snapshot.version != held?.version else { return nil }
        return SettingsToConfirmScreen(snapshot)
    }

    // MARK: what the person does. Each returns at once

    func retry() { settings.retry() }

    /// The value of `row` to keep. The chosen one again leaves it open. Nothing
    /// is saved.
    func choose(_ choiceId: String, for row: SettingsToConfirmScreen.Row) {
        settings.choose(row.id, choice: choiceId == row.choiceId ? SdkSidecarSettingChoiceNone : choiceId)
    }

    /// Yes to what `screen` shows, and to nothing newer.
    func confirm(_ screen: SettingsToConfirmScreen) { settings.confirm(screen.revision) }
}

/// On an sdk thread.
private final class SettingsToConfirmChanges: NSObject, SdkSidecarSettingsToConfirmListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func settingsToConfirmChanged() { changed() }
}

extension SettingsToConfirmScreen {
    init(_ snapshot: SdkSidecarSettingsToConfirmSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        rows = sidecarValues(snapshot.settings?.len(), { snapshot.settings?.get($0) }) { $0 }.compactMap { row in
            row.setting.map {
                Row(
                    setting: SettingToConfirm($0), choiceId: row.choice, canChooseTheirs: row.canChooseTheirs
                )
            }
        }
        notUsed = sidecarValues(snapshot.notUsed?.len(), { snapshot.notUsed?.get($0) }) {
            NotUsed(id: $0.key, value: SettingToConfirm.Value($0.value), deviceName: $0.deviceName)
        }
        doModelsWait = snapshot.modelsWait
        doRemoteModelsWait = snapshot.remoteModelsWait
        revision = snapshot.revision
        chosenCount = snapshot.chosenCount
        canConfirm = snapshot.canConfirm
        isSaving = snapshot.isSaving
        failedReasonId = snapshot.failedReason
    }
}

extension SettingToConfirm {
    init(_ setting: SdkSidecarSettingToConfirm) {
        id = setting.key
        value = Value(setting.value)
        theirs = setting.theirs.map { Value($0) }
        reasonId = setting.reason
        deviceName = setting.deviceName
        waits = setting.waits
    }
}

extension SettingToConfirm.Value {
    /// None is read as nothing set.
    init(_ value: SdkSidecarSettingValue?) {
        kindId = value?.kind ?? SdkSidecarSettingValueDefault
        text = value?.text ?? ""
        items = value?.items.map(sidecarStrings) ?? []
        fields = sidecarValues(value?.fields?.len(), { value?.fields?.get($0) }) {
            Field(name: $0.name, value: $0.value)
        }
    }
}
