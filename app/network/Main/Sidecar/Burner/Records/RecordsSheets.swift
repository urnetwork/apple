//
//  RecordsSheets.swift
//  URnetwork
//
//  What opens over a domain's mail records: one record whole, exactly what Fix
//  changes (DESIGN-UI B22), and the records to set at the domain's DNS host.
//

import SwiftUI
import URnetworkSdk

/// Fix and the records to copy, which the controller holds: at most one is
/// open.
struct RecordsSheets: ViewModifier {
    let screen: RecordsScreen?
    let controller: RecordsController?

    func body(content: Content) -> some View {
        content
            .burnerSheet(open, onClose: close) { screen in
                if let fix = screen.fix {
                    RecordsFixSheet(fix: fix, screen: screen, controller: controller, onClose: close)
                } else if let copy = screen.copy {
                    RecordsCopySheet(copy: copy, controller: controller, onClose: close)
                }
            }
    }

    private var open: RecordsScreen? {
        screen.flatMap { $0.fix != nil || $0.copy != nil ? $0 : nil }
    }

    private func close() {
        if screen?.fix != nil {
            controller?.closeFix()
        } else if screen?.copy != nil {
            controller?.closeCopy()
        }
    }
}

/// One record whole: its name, its type and its value, each exactly as it is
/// set.
struct RecordSheet: View {
    @Environment(\.dismiss) private var dismiss

    let record: RecordsScreen.Record

    var body: some View {
        KitSheet(heading: RecordsWords.purpose(record.purposeId).name) {
            KitSection {
                RecordDetail(record: record)
            }
        } foot: {
            KitButton(
                action: KitAction(label: String(localized: "Done")) { dismiss() },
                weight: .primary,
                isFullWidth: true
            )
        }
    }
}

private struct RecordDetail: View {
    private struct Value: Identifiable {
        let id: Int
        let text: String
    }

    let record: RecordsScreen.Record

    /// its name, then each line of its value
    private var values: [Value] {
        ([record.owner] + record.want.components(separatedBy: .newlines))
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .enumerated()
            .map { Value(id: $0.offset, text: $0.element) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KitSpace.s) {
            KitGroup {
                KitRow(title: record.type, end: .value(RecordsWords.state(record.stateId)))
            }
            ForEach(values) { value in
                KitCode(text: value.text)
                if record.canCopy {
                    KitButton(
                        action: KitAction(label: String(localized: "Copy")) { KitCopy.copy(value.text) },
                        weight: .text
                    )
                }
            }
            if !record.have.isEmpty {
                KitNote(text: sidecarText("burner_records_current", record.have))
            }
        }
    }
}

/// B22: a key that differs is put back first, each one by itself (UI-90), and
/// then exactly what Fix changes.
private struct RecordsFixSheet: View {
    let fix: RecordsScreen.Fix
    let screen: RecordsScreen
    let controller: RecordsController?
    let onClose: () -> Void

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel"), run: onClose)
    }

    var body: some View {
        KitSheet(heading: sidecarText("burner_records_fix"), request: fix.asked.map { AnyHashable($0) }) {
            if fix.shown.body != .content {
                KitSection {
                    KitRead(
                        shown: fix.shown,
                        words: burnerReadWords(fix.shown, empty: sidecarText("burner_records_ready")),
                        skeletonCount: 2,
                        isInCard: true,
                        onRetry: { controller?.openFix() }
                    ) {
                        EmptyView()
                    }
                }
            }
            if let key = fix.key {
                KitSection {
                    VStack(alignment: .leading, spacing: KitSpace.xs) {
                        if 1 < key.count {
                            KitNote(text: sidecarText(
                                "burner_records_key_step",
                                key.number.formatted(),
                                key.count.formatted()
                            ))
                        }
                        KitNote(text: sidecarText("burner_records_replace"))
                    }
                }
                KitSection {
                    RecordDetail(record: key.record)
                }
            } else if !fix.changes.isEmpty {
                KitSection {
                    KitNote(text: sidecarText("burner_records_only"))
                }
                ForEach(fix.changes) { record in
                    KitSection {
                        RecordDetail(record: record)
                    }
                }
            }
        } foot: {
            BurnerSaid(words: RecordsWords.task(screen.task)) {
                if let key = fix.key {
                    KitButtonPair(
                        secondary: KitAction(label: String(localized: "Not now"), isEnabled: !screen.isBusy) {
                            controller?.skipKey(key.record.id, of: fix.id)
                        },
                        primary: KitAction(
                            label: sidecarText("burner_records_replace_button"),
                            isEnabled: fix.canReplace && !screen.isBusy,
                            needsAll: true
                        ) {
                            controller?.replaceKey(key.record.id, of: fix.id)
                        },
                        isBusy: screen.isBusy
                    )
                    KitButton(action: cancel, weight: .text)
                } else if fix.canApply {
                    KitButtonPair(
                        secondary: cancel,
                        primary: KitAction(
                            label: sidecarText("burner_records_fix"), isEnabled: !screen.isBusy, needsAll: true
                        ) {
                            controller?.applyFix(fix.id)
                        },
                        isBusy: screen.isRunning(SdkSidecarMailRecordsActFix)
                    )
                } else {
                    KitButton(action: cancel, isFullWidth: true)
                }
            }
        }
    }
}

/// The records to set at the domain's DNS host, or the host's own page for
/// them, opened on a tap alone.
private struct RecordsCopySheet: View {
    @Environment(\.openURL) private var openURL

    let copy: RecordsScreen.Copy
    let controller: RecordsController?
    let onClose: () -> Void

    private var cancel: KitAction {
        KitAction(label: String(localized: "Cancel"), run: onClose)
    }

    var body: some View {
        KitSheet(heading: sidecarText("burner_consent_copy")) {
            if copy.isLoading {
                KitSection {
                    KitSkeleton(count: 2)
                }
            } else {
                if !copy.provider.isEmpty {
                    KitSection {
                        KitNote(text: sidecarText("burner_consent_dns", copy.provider))
                    }
                }
                if copy.act == SdkSidecarMailRecordsActStop {
                    KitSection {
                        KitNote(text: sidecarText("burner_records_replace_cname"))
                    }
                }
                ForEach(copy.records) { record in
                    KitSection {
                        RecordDetail(record: record)
                    }
                }
                KitSection {
                    KitNote(text: sidecarText("burner_records_wait"))
                }
            }
        } foot: {
            if !copy.isLoading, let url = URL(string: copy.applyUrl) {
                KitButtonPair(
                    secondary: cancel,
                    primary: KitAction(label: sidecarText(
                        "burner_records_provider",
                        copy.provider.isEmpty ? copy.applyHost : copy.provider
                    )) {
                        // the check waits for the person to be back, so it is
                        // told only of a page that opened
                        openURL(url) { isOpen in
                            if isOpen {
                                controller?.openedProvider()
                            }
                        }
                    }
                )
            } else {
                KitButtonPair(
                    secondary: cancel,
                    primary: KitAction(label: sidecarText("burner_records_check"), isEnabled: !copy.isLoading) {
                        controller?.checkNow()
                    }
                )
            }
        }
    }
}
