//
//  MemoryView.swift
//  URnetwork
//
//  Settings > Memory (DESIGN-UI T30): what is remembered from checked runs,
//  one line for each thing and its details a tap away.
//

import SwiftUI
import URnetworkSdk

struct MemoryView: View {
    var body: some View {
        SidecarScreen(open: MemoryController.init) { screen, controller in
            MemoryPage(screen: screen ?? MemoryScreen(), controller: controller)
                // what the person typed and opened is of one controller
                .id(controller.map { ObjectIdentifier($0) })
        }
    }
}

private struct MemoryPage: View {
    let screen: MemoryScreen
    let controller: MemoryController?

    @State private var query = ""
    @State private var openKey: String?
    @State private var confirmation: KitConfirmation?

    /// a longer list has a search and its kinds over it
    private static let shortCount = 12

    private var heldCount: Int { screen.counts.reduce(0) { $0 + $1.count } }

    var body: some View {
        let words = KitReadWords.page(
            empty: sidecarText("amp_nothing_remembered"),
            failed: MemoryWords.unread(screen.shown.errorId)
        )
        KitWindowList(
            rows: screen.rows,
            newest: .first,
            failed: words.failed,
            onOlder: { controller?.loadOlder() },
            onNewer: { controller?.loadNewer() },
            onAtNewest: { controller?.setAtNewest($0) }
        ) { row in
            KitRow(
                title: row.text,
                supporting: KitRules.facts([MemoryWords.kind(row.kindId), row.at.map { sidecarWhen($0) }]),
                end: screen.actKey == row.id ? .busy : .go(),
                supportingLines: 1,
                action: { openKey = row.id }
            )
        } head: {
            if screen.hasSwitch {
                KitSection {
                    KitGroup {
                        KitRow(
                            title: sidecarText("amp_memory"),
                            supporting: sidecarText("amp_memory_line"),
                            end: screen.actId == SdkSidecarMemoryActSetEnabled
                                ? .busy
                                : .toggle(isOn: screen.isOn) { controller?.setOn($0) },
                            isEnabled: screen.canAct,
                            isWhole: true
                        )
                    }
                }
            }
            KitOutcome(MemoryWords.problem(screen.failedId))
            if Self.shortCount < heldCount {
                search
            }
            KitRead(shown: screen.shown, words: words, skeletonCount: 5, onRetry: { controller?.refresh() }) {
                if screen.hasNoMatch {
                    KitPageNote(sidecarText("amp_none_found", screen.query))
                }
            }
            .padding(.top, KitSpace.gap(.block))
        }
        .kitPage(title: sidecarText("amp_memory"), menu: menu)
        .onChange(of: query) { controller?.search(kindId: screen.kindId, text: $0) }
        .sidecarSheet(openRow, id: \.id, onClose: { openKey = nil }) { row in
            MemorySheet(row: row, canAct: screen.canAct, controller: controller) { openKey = nil }
                // what is typed is of the words it was typed over
                .id("\(row.id) \(row.version)")
        }
        .kitConfirmation($confirmation)
    }

    private var openRow: MemoryScreen.Row? {
        openKey.flatMap { key in screen.rows.rows.first { $0.id == key } }
    }

    private var search: some View {
        KitSection {
            if 1 < screen.counts.count {
                KitCounts(
                    counts: screen.counts.map {
                        KitCount(id: $0.kindId, label: MemoryWords.kind($0.kindId), count: $0.count)
                    },
                    selected: screen.kindId.isEmpty ? [] : [screen.kindId],
                    onToggle: { controller?.search(kindId: $0 == screen.kindId ? "" : $0, text: query) }
                )
                .padding(.bottom, KitSpace.gap(.tight))
            }
            KitSearch(text: $query, label: sidecarText("amp_search"))
        }
    }

    private var menu: [KitAction] {
        guard 0 < heldCount, screen.canAct else { return [] }
        return [KitAction(label: sidecarText("amp_erase_all"), isDanger: true) {
            let revision = screen.revision
            confirmation = KitConfirmation(
                title: sidecarText("amp_erase_all_title"),
                message: sidecarText("amp_erase_all_body"),
                action: KitAction(label: sidecarText("amp_erase_all"), isDanger: true) {
                    controller?.eraseAll(revision: revision)
                }
            )
        }]
    }
}

/// All of one thing: a preference can be changed, checked evidence only
/// erased.
private struct MemorySheet: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let row: MemoryScreen.Row
    let canAct: Bool
    let controller: MemoryController?
    let onDone: () -> Void

    @State private var text: String

    init(row: MemoryScreen.Row, canAct: Bool, controller: MemoryController?, onDone: @escaping () -> Void) {
        self.row = row
        self.canAct = canAct
        self.controller = controller
        self.onDone = onDone
        _text = State(initialValue: row.text)
    }

    var body: some View {
        KitSheet(heading: MemoryWords.kind(row.kindId)) {
            KitSection {
                KitGroup {
                    if row.canChange {
                        field
                    } else {
                        KitCardText(text: row.text, isLarge: true)
                    }
                    ForEach(Array(row.evidence.enumerated()), id: \.offset) { _, line in
                        KitCardText(text: line)
                    }
                }
            }
            KitPageNote(row.isAmbiguous ? sidecarText("amp_ambiguous") : nil)
            KitPageNote(sidecarText("bot_run_untrusted_text"))
        } foot: {
            if row.canChange && text != row.text {
                KitButton(
                    action: KitAction(
                        label: String(localized: "Save"),
                        isEnabled: canAct && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ) {
                        controller?.change(row, to: text)
                        onDone()
                    },
                    weight: .primary,
                    isFullWidth: true
                )
            } else {
                KitButton(
                    action: KitAction(label: sidecarText("amp_erase"), isDanger: true, isEnabled: canAct) {
                        controller?.erase(row)
                        onDone()
                    },
                    isFullWidth: true
                )
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var field: some View {
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .lineLimit(1...8)
            .font(themeManager.currentTheme.kitBodyFont)
            .foregroundColor(ThemePalette.typedTextColor)
            .padding(.horizontal, KitSpace.edge)
            .padding(.vertical, KitSpace.m)
            .accessibilityLabel(Text(verbatim: sidecarText("amp_preference")))
    }
}

enum MemoryWords {
    static func kind(_ id: String) -> String {
        switch id {
        case SdkSidecarMemoryPreference: return sidecarText("amp_preference")
        case SdkSidecarMemorySuccess: return sidecarText("amp_worked")
        case SdkSidecarMemoryRepair: return sidecarText("amp_repair")
        default: return sidecarText("plan_other")
        }
    }

    /// Why nothing of it could be read. Where another device has yet to pass
    /// it on, the page isn't empty: nobody here knows what is in it.
    static func unread(_ errorId: String) -> String {
        errorId == SdkSidecarMemoryWaitingForDevice
            ? sidecarText("plans_waiting_for_copy")
            : String(localized: "Couldn't load. Check your connection and try again.")
    }

    /// Why the last act failed, nil for none.
    static func problem(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarMemoryChanged: return sidecarText("amp_memory_changed")
        case SdkSidecarMemoryNotAllowed: return sidecarText("models_not_allowed")
        case SdkSidecarMemoryOffline: return String(localized: "Couldn't load. Check your connection and try again.")
        case SdkSidecarMemoryTextInvalid: return sidecarText("amp_text_invalid")
        default: return sidecarText("connected_apps_unconfirmed")
        }
    }
}
