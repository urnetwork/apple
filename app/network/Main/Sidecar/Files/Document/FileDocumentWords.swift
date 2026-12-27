//
//  FileDocumentWords.swift
//  URnetwork
//
//  What the ids of an open document say (file_document_view.go).
//

import Foundation
import URnetworkSdk

enum FileDocumentWords {

    /// Why the last act did nothing; nil for none.
    static func refused(_ id: String) -> String? {
        switch id {
        case "": return nil
        case "kept": return sidecarText("file_doc_refused_kept")
        case "shape": return sidecarText("file_doc_refused_shape")
        case "value": return sidecarText("file_doc_refused_value")
        case "too_large": return sidecarText("file_doc_refused_too_large")
        case "name": return sidecarText("file_doc_refused_name")
        case "letters": return sidecarText("file_doc_refused_letters")
        default: return sidecarText("file_doc_refused_gone")
        }
    }

    /// Why it can only be read; nil where it can be changed.
    static func readOnly(_ id: String) -> String? {
        switch id {
        case "": return nil
        case "too_large": return sidecarText("file_doc_read_only_too_large")
        case "password": return sidecarText("file_doc_read_only_password")
        case "signed": return sidecarText("file_doc_read_only_signed")
        case "damaged": return sidecarText("file_doc_read_only_damaged")
        case "picture": return sidecarText("file_doc_read_only_picture")
        default: return sidecarText("file_doc_read_only_form")
        }
    }

    /// "Also in this file, unchanged: charts, comments"; nil for nothing.
    static func kept(_ ids: [String]) -> String? {
        ids.isEmpty ? nil : sidecarText("file_doc_kept", ids.map(kept).formatted(.list(type: .and, width: .narrow)))
    }

    static func kept(_ id: String) -> String {
        switch id {
        case "charts": return sidecarText("file_doc_kept_charts")
        case "pivots": return sidecarText("file_doc_kept_pivots")
        case "macros": return sidecarText("file_doc_kept_macros")
        case "comments": return sidecarText("file_doc_kept_comments")
        case "changes": return sidecarText("file_doc_kept_changes")
        case "conditional": return sidecarText("file_doc_kept_conditional")
        case "validation": return sidecarText("file_doc_kept_validation")
        case "drawings": return sidecarText("file_doc_kept_drawings")
        case "headers": return sidecarText("file_doc_kept_headers")
        case "notes": return sidecarText("file_doc_kept_notes")
        case "fields": return sidecarText("file_doc_kept_fields")
        case "scripts": return sidecarText("file_doc_kept_scripts")
        default: return sidecarText("file_doc_kept_other")
        }
    }

    /// What kind of row it is, for the menu of kinds and for a screen reader.
    static func row(_ kindId: String, level: Int = 0) -> String {
        switch kindId {
        case SdkFileRowHeading: return sidecarText("file_doc_row_heading", level)
        case SdkFileRowBullet: return sidecarText("file_doc_row_bullet")
        case SdkFileRowNumber: return sidecarText("file_doc_row_number")
        case SdkFileRowCheck: return sidecarText("file_doc_row_check")
        case SdkFileRowCode: return sidecarText("file_doc_row_code")
        case SdkFileRowTable: return sidecarText("file_doc_row_table")
        case SdkFileRowLine: return sidecarText("file_doc_row_line")
        case SdkFileRowPicture: return sidecarText("file_doc_row_picture")
        default: return sidecarText("file_doc_row_text")
        }
    }

    static func style(_ kindId: String) -> String {
        switch kindId {
        case SdkFileMarkBold: return sidecarText("file_doc_style_bold")
        case SdkFileMarkItalic: return sidecarText("file_doc_style_italic")
        case SdkFileMarkStrike: return sidecarText("file_doc_style_strike")
        case SdkFileMarkUnderline: return sidecarText("file_doc_style_underline")
        case SdkFileMarkLink: return sidecarText("file_doc_style_link")
        default: return sidecarText("file_doc_style_code")
        }
    }

    /// The lines over the document: what it can't do, and what of it is from
    /// before the person's change.
    static func notes(_ document: FileDocument) -> [String] {
        [
            readOnly(document.readOnlyId),
            (document.grid?.oldCount ?? 0) == 0 ? nil : sidecarText("file_doc_old_results"),
            document.picture?.hasLocation == true ? sidecarText("file_doc_location") : nil,
            document.elsewhereId == SdkFileElsewhereBack ? sidecarText("file_doc_elsewhere_back") : nil,
        ].compactMap { $0 }
    }
}
