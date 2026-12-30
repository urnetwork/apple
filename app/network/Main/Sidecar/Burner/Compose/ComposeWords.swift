//
//  ComposeWords.swift
//  URnetwork
//
//  What sending a message would meet, and what became of one, in the person's
//  language (DESIGN.md section 18.5).
//

import Foundation
import URnetworkSdk

enum ComposeWords {
    static func quote(_ quote: ComposeScreen.Quote) -> String {
        quote.kind == SdkSidecarMailComposeForward
            ? sidecarText("burner_forwarded_line")
            : sidecarText("burner_quote_line", quote.date.map(burnerMoment) ?? "", quote.sender)
    }

    /// What sending it would meet at a domain.
    static func line(_ line: ComposeScreen.Line) -> (words: String, tone: KitTone) {
        let domain = burnerAddress(line.domain)
        switch line.kind {
        case SdkSidecarMailSendLineTooLarge:
            return (tooLarge(domain, cap: line.cap, size: line.size), .danger)
        case SdkSidecarMailSendLineMaybeLarge:
            return (sidecarText("burner_check_maybe_large", domain, size(line.cap), size(line.size)), .caution)
        case SdkSidecarMailSendLineUpload:
            return (sidecarText("burner_check_upload", domain, size(line.size)), .neutral)
        default:
            return (
                sidecarText(
                    "burner_check_slow",
                    domain,
                    delay(hourCount: line.delayHourCount, minuteCount: line.delayMinuteCount)
                ),
                .neutral
            )
        }
    }

    /// What became of a message at a domain.
    static func outcome(_ row: ComposeScreen.SentDomain) -> (words: String, tone: KitTone) {
        // not an answer of the domain's server
        if let limit = row.limit { return (limit.text, row.outcome == SdkSidecarMailOutcomeDeferred ? .caution : .danger) }
        let domain = burnerAddress(row.domain)
        switch row.outcome {
        case SdkSidecarMailOutcomeSent:
            return (sidecarText("burner_state_sent"), .good)
        case SdkSidecarMailOutcomeQueued:
            return (sidecarText("burner_outcome_queued"), .caution)
        case SdkSidecarMailOutcomeQueuedHere:
            // what this device uploads for it, where that is much more than the message
            return (
                row.size.map { sidecarText("burner_outcome_queued_here_size", size($0)) }
                    ?? sidecarText("burner_outcome_queued_here"),
                .neutral
            )
        case SdkSidecarMailOutcomeQueuedNeedsComputer:
            return (sidecarText("burner_outcome_queued_needs_computer"), .caution)
        case SdkSidecarMailOutcomeQueuedUnknown:
            return (sidecarText("burner_outcome_queued_unknown"), .caution)
        case SdkSidecarMailOutcomeUnconfirmed:
            // it may have arrived: never said to have failed
            return (sidecarText("burner_outcome_unconfirmed", domain), .caution)
        case SdkSidecarMailOutcomeCancelled:
            return (sidecarText("burner_outcome_cancelled"), .neutral)
        case SdkSidecarMailOutcomeDeferred:
            guard let retryAt = row.retryAt else { return (sidecarText("burner_state_on_way"), .caution) }
            return (sidecarText("burner_outcome_deferred", retry(retryAt)), .caution)
        case SdkSidecarMailOutcomeTooLarge:
            guard let cap = row.cap, let size = row.size else {
                return (sidecarText("burner_outcome_too_large", domain), .danger)
            }
            return (tooLarge(domain, cap: cap, size: size), .danger)
        case SdkSidecarMailOutcomeRefused:
            return (
                0 < row.replyCode
                    ? sidecarText("burner_outcome_refused", domain, String(row.replyCode))
                    : sidecarText("burner_outcome_refused_plain", domain),
                .danger
            )
        case SdkSidecarMailOutcomeTlsRefused:
            return (sidecarText("burner_outcome_tls", domain), .danger)
        case SdkSidecarMailOutcomeFailed:
            return (sidecarText("burner_outcome_failed", domain), .danger)
        default:
            return (sidecarText("burner_outcome_unknown"), .neutral)
        }
    }

    /// What becomes of a message that is left as it is.
    static func keeps(_ screen: ComposeScreen) -> String {
        screen.isKept ? sidecarText("burner_keeps_draft_saved") : sidecarText("burner_keeps_draft")
    }

    /// Why a message wasn't sent, by the sdk's id.
    static func refusal(_ errorId: String) -> String {
        switch errorId {
        case "MAIL_NO_MAILBOX":
            return sidecarText("burner_no_from")
        case SdkSidecarMailErrorFiles:
            return sidecarText("burner_attach_not_sent")
        case "MAIL_INVALID", "MAIL_REFUSED":
            return sidecarText("burner_check_message_refused")
        default:
            return sidecarText("burner_unavailable")
        }
    }

    /// "Not sent now. This same message was sent on …", nil where that isn't
    /// why.
    static func sentBefore(_ at: Date?) -> String? {
        at.map { sidecarText("mail_sent_before", $0.formatted(date: .abbreviated, time: .shortened)) }
    }

    /// Why a message that waits couldn't be taken back.
    static func cancelRefusal(_ errorId: String) -> String {
        // a computer had it first
        errorId == "MAIL_NOT_WAITING" ? sidecarText("burner_cancel_send_late") : sidecarText("burner_group_write_unknown")
    }

    // the store's words name the domain twice
    private static func tooLarge(_ domain: String, cap: MailSize?, size: MailSize?) -> String {
        sidecarText("burner_check_too_large", domain, Self.size(cap), Self.size(size))
    }

    /// A size in the system's own words, such as 1.0 MB.
    static func size(_ size: MailSize?) -> String {
        guard let size else { return "" }
        let unit: UnitInformationStorage
        switch size.unit {
        case SdkSidecarMailSizeByte:
            unit = .bytes
        case SdkSidecarMailSizeKilobyte:
            unit = .kilobytes
        case SdkSidecarMailSizeMegabyte:
            unit = .megabytes
        default:
            unit = .gigabytes
        }
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .medium
        formatter.numberFormatter.minimumFractionDigits = size.fractionDigitCount
        formatter.numberFormatter.maximumFractionDigits = size.fractionDigitCount
        return formatter.string(from: Measurement(value: Double(size.tenths) / 10, unit: unit))
    }

    /// A time in the system's own words, such as 1 hour, 20 minutes.
    private static func delay(hourCount: Int64, minuteCount: Int64) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute]
        return formatter.string(from: DateComponents(hour: Int(hourCount), minute: Int(minuteCount))) ?? ""
    }

    /// When a message is tried again, on this device's clock: the time today,
    /// else with its date.
    private static func retry(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : burnerMoment(date)
    }
}
