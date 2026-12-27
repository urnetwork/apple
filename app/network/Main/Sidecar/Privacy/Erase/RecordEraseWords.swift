//
//  RecordEraseWords.swift
//  URnetwork
//
//  What erasing from the record says. An id of a newer sdk shows no key.
//

import Foundation
import URnetworkSdk

enum RecordEraseWords {
    static func title(_ screen: RecordEraseScreen) -> String {
        guard screen.stepId == SdkSidecarRecordEraseStepReview || screen.stepId == SdkSidecarRecordEraseStepPlanning,
              let plan = screen.plan
        else { return sidecarText("record_erase_title") }
        switch plan.subjectId {
        case SdkSidecarRecordEraseMessage: return sidecarText("record_erase_message_title")
        case SdkSidecarRecordEraseEntry: return sidecarText("record_erase_entry_title")
        default: return sidecarText("record_erase_session_title")
        }
    }

    // MARK: finding

    static func title(_ row: RecordEraseScreen.Row) -> String {
        if row.kindId == SdkSidecarRecordEraseEntry { return sidecarText("record_erase_entry", sidecarAddress(row.id)) }
        let label = oneLine(row.label)
        return label.isEmpty ? sidecarText("record_erase_session_unnamed") : sidecarName(label)
    }

    static func facts(_ row: RecordEraseScreen.Row) -> String? {
        guard row.kindId != SdkSidecarRecordEraseEntry else { return nil }
        return KitRules.facts([
            row.isInUse ? sidecarText("record_erase_in_use") : nil,
            row.isHelper ? sidecarText("record_erase_helper") : nil,
            row.deviceName.isEmpty ? nil : sidecarName(oneLine(row.deviceName)),
            row.lastAt.map { sidecarWhen($0) },
            row.byteCount <= 0 ? nil : sidecarSize(row.byteCount),
        ])
    }

    /// Why there is no row. Nil while the search still runs.
    static func nothing(_ screen: RecordEraseScreen) -> String? {
        guard screen.rows.isEmpty else { return nil }
        if screen.query.isEmpty { return sidecarText("record_erase_empty") }
        return screen.searchId == SdkSidecarSessionSearchRunning ? nil : sidecarText("record_erase_no_match")
    }

    /// What the search in what was said came to, and whether it can be asked
    /// again. The names were found without it.
    static func search(_ searchId: String) -> (text: String, canRetry: Bool)? {
        switch searchId {
        case SdkSidecarSessionSearchPartial: return (sidecarText("record_erase_search_partial"), false)
        case SdkSidecarSessionSearchFailed, SdkSidecarSessionSearchUnavailable:
            return (sidecarText("record_erase_search_failed"), true)
        default: return nil
        }
    }

    // MARK: the review

    /// What there is of the session: its name, where it ran, and when it was
    /// used last.
    static func about(_ plan: RecordEraseScreen.Plan) -> String? {
        let label = oneLine(plan.label)
        return KitRules.facts([
            label.isEmpty ? nil : sidecarName(label),
            plan.deviceName.isEmpty ? nil : sidecarName(oneLine(plan.deviceName)),
            plan.lastAt.map { sidecarWhen($0) },
        ])
    }

    static let scopeIds = [
        SdkSidecarRecordEraseScopeAll, SdkSidecarRecordEraseScopeContext, SdkSidecarRecordEraseScopeFiles,
    ]

    static func scope(_ id: String) -> String {
        switch id {
        case SdkSidecarRecordEraseScopeContext: return sidecarText("record_erase_scope_context")
        case SdkSidecarRecordEraseScopeFiles: return sidecarText("record_erase_scope_blobs")
        default: return sidecarText("record_erase_scope_all")
        }
    }

    /// Something that goes and that this build has no word for is still counted.
    static func goes(_ line: RecordEraseScreen.Line) -> String {
        switch line.id {
        case SdkSidecarRecordEraseGoesMessages: return sidecarText("record_erase_goes_messages", line.count)
        case SdkSidecarRecordEraseGoesFiles: return sidecarText("record_erase_goes_files", line.count)
        case SdkSidecarRecordEraseGoesTools: return sidecarText("record_erase_goes_tools", line.count)
        case SdkSidecarRecordEraseGoesModels: return sidecarText("record_erase_goes_models", line.count)
        default: return sidecarText("record_erase_goes_other", line.count)
        }
    }

    /// Under what goes: whose words are among it, and what was gone before.
    static func among(_ plan: RecordEraseScreen.Plan) -> [String] {
        [
            plan.othersCount == 0 ? nil : sidecarText("record_erase_others", plan.othersCount),
            plan.beforeCount == 0 ? nil : sidecarText("record_erase_before", plan.beforeCount),
        ].compactMap { $0 }
    }

    /// Nil for an id without words, which is left out.
    static func stays(_ line: RecordEraseScreen.Line) -> String? {
        switch line.id {
        case SdkSidecarRecordEraseStaysRest: return sidecarText("record_erase_stays_rest")
        case SdkSidecarRecordEraseStaysRuns: return sidecarText("record_erase_stays_runs", line.count)
        case SdkSidecarRecordEraseStaysHelpers: return sidecarText("record_erase_stays_helpers", line.count)
        case SdkSidecarRecordEraseStaysShared: return sidecarText("record_erase_stays_shared", line.count)
        case SdkSidecarRecordEraseStaysCalls: return sidecarText("record_erase_stays_calls", line.count)
        case SdkSidecarRecordEraseStaysSearch: return sidecarText("record_erase_stays_search", line.count)
        case SdkSidecarRecordEraseStaysOpen: return sidecarText("record_erase_stays_open")
        case SdkSidecarRecordEraseStaysUnsent: return sidecarText("record_erase_stays_unsent")
        case SdkSidecarRecordEraseStaysTeam: return sidecarText("record_erase_stays_team")
        case SdkSidecarRecordEraseStaysAuthor: return sidecarText("record_erase_stays_author")
        case SdkSidecarRecordEraseStaysMemory: return sidecarText("record_erase_stays_memory")
        case SdkSidecarRecordEraseStaysWords: return sidecarText("record_erase_stays_words")
        case SdkSidecarRecordEraseStaysCopies: return sidecarText("record_erase_stays_copies")
        case SdkSidecarRecordEraseStaysFacts: return sidecarText("record_erase_stays_facts")
        default: return nil
        }
    }

    // MARK: what came of it

    /// Nil for a step that isn't on its way.
    static func activity(_ stepId: String) -> String? {
        switch stepId {
        case SdkSidecarRecordEraseStepPlanning: return sidecarText("record_erase_counting")
        case SdkSidecarRecordEraseStepErasing: return sidecarText("record_erase_working")
        case SdkSidecarRecordEraseStepChecking: return sidecarText("record_erase_checking")
        default: return nil
        }
    }

    /// Every sentence of a step at which it ended, or can't go on; none for the
    /// others. Only the step says what came of it.
    static func outcome(_ screen: RecordEraseScreen) -> [String] {
        switch screen.stepId {
        case SdkSidecarRecordEraseStepRefused: return [error(screen.errorId)]
        case SdkSidecarRecordEraseStepDone: return [sidecarText("record_erase_done", screen.erasedCount)]
        case SdkSidecarRecordEraseStepGoesOn: return [sidecarText("record_erase_goes_on", screen.pendingCount)]
        case SdkSidecarRecordEraseStepPartial:
            return [
                sidecarText("record_erase_partial"),
                screen.erasedCount == 0 ? nil : sidecarText("record_erase_done", screen.erasedCount),
                screen.pendingCount == 0 ? nil : sidecarText("record_erase_goes_on", screen.pendingCount),
                screen.leftCount == 0 ? nil : sidecarText("record_erase_left", screen.leftCount),
                error(screen.errorId),
            ].compactMap { $0 }
        case SdkSidecarRecordEraseStepFailed: return [sidecarText("record_erase_failed"), error(screen.errorId)]
        case SdkSidecarRecordEraseStepUnsure: return [sidecarText("record_erase_unsure"), error(screen.errorId)]
        default: return []
        }
    }

    static func error(_ id: String) -> String {
        switch id {
        case SdkSidecarRecordEraseErrorOffline: return sidecarText("record_erase_error_offline")
        case SdkSidecarRecordEraseErrorNotAdmin: return sidecarText("record_erase_error_not_admin")
        case SdkSidecarRecordEraseErrorNotConfirmed: return sidecarText("record_erase_error_not_confirmed")
        case SdkSidecarRecordEraseErrorMissing: return sidecarText("record_erase_error_missing")
        case SdkSidecarRecordEraseErrorGone: return sidecarText("record_erase_error_gone")
        case SdkSidecarRecordEraseErrorForever: return sidecarText("record_erase_error_forever")
        case SdkSidecarRecordEraseErrorTooLarge: return sidecarText("record_erase_error_too_large")
        case SdkSidecarRecordEraseErrorIndex: return sidecarText("record_erase_error_index_unavailable")
        // a vault or a storage that can't be used now has its words
        default: return StorageWords.notReady(id, deviceName: "") ?? sidecarText("record_erase_error_failed")
        }
    }

    /// Someone's or a model's text, on one line.
    static func oneLine(_ text: String) -> String {
        text.split { $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
