//
//  BurnerWords.swift
//  URnetwork
//
//  How Burner's screens say what the sdk's controllers give: an address, a
//  count, when a message came, and what became of a thing the person asked
//  for. Which of them shows is the controller's.
//

import Foundation
import URnetworkSdk

/// An address, a domain or an id: read left to right in every language. The
/// marks are only added where the language reads the other way.
func burnerAddress(_ text: String) -> String {
    guard !text.isEmpty, Locale.current.language.characterDirection == .rightToLeft else { return text }
    // a left-to-right isolate and its end
    return "\u{2066}" + text + "\u{2069}"
}

/// Someone else's words in a line the kit draws: they keep their own direction,
/// and numbers alone read left to right. Marked only where the app reads the
/// other way.
func burnerOwn(_ words: String) -> String {
    guard !words.isEmpty, KitRules.isRightToLeft else { return words }
    // an isolate by the first letter, and its end
    return "\u{2068}" + words + "\u{2069}"
}

/// The values of one of the sdk's lists, which have no type in common:
/// `value` is the list's own at an index.
func burnerValues<Value>(_ count: Int?, _ value: (Int) -> Value?) -> [Value] {
    (0..<max(0, count ?? 0)).compactMap(value)
}

/// An unread count: at least `count` where there are more.
struct BurnerCount: Equatable {
    let count: Int
    let hasMore: Bool

    init(count: Int, hasMore: Bool = false) {
        self.count = count
        self.hasMore = hasMore
    }

    init(_ count: SdkSidecarMailCount) {
        self.init(count: count.count, hasMore: count.more)
    }

    /// There is something to show: "0" is no count.
    var isAny: Bool { 0 < count || hasMore }

    /// "8", or "999+" where there are more than were counted.
    var words: String { count.formatted() + (hasMore ? "+" : "") }

    /// "8 unread messages", for a screen reader.
    var spoken: String { sidecarText("burner_unread", count) }
}

/// What became of one thing the person asked of their mail (sdk,
/// sidecar_mail_task.go).
struct BurnerTask: Equatable {
    /// an SdkSidecarMailTask* value
    var state = SdkSidecarMailTaskNone
    var errorId = ""

    init() {}

    init(_ task: SdkSidecarMailTask?) {
        guard let task else { return }
        state = task.state
        errorId = task.errorId
    }

    var isRunning: Bool { state == SdkSidecarMailTaskRunning }

    /// What the person is told of it, nil where nothing needs saying.
    /// `refused` is what was not done, by the refusal's id; `unknown` is for an
    /// answer that never came, which is never said to have failed.
    func words(unknown: String, refused: (String) -> String) -> String? {
        switch state {
        case SdkSidecarMailTaskWaiting:
            return String(localized: "Waiting for approval")
        case SdkSidecarMailTaskRefused:
            return refused(errorId)
        case SdkSidecarMailTaskUnknown:
            return unknown
        default:
            return nil
        }
    }
}

/// Why a change to mail wasn't done, where the page has nothing nearer to say.
/// One that was refused isn't mail that can't be reached, and nobody is named:
/// the id doesn't tell who refused it.
func burnerRefusal(_ errorId: String) -> String {
    errorId == "MAIL_REFUSED" ? sidecarText("storage_act_refused") : sidecarText("burner_unavailable")
}

/// When a thing was: "9 min. ago", as the shipped app says it.
func burnerAgo(_ date: Date) -> String {
    date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
}

/// "Updated 9 min. ago".
func burnerUpdated(_ date: Date) -> String {
    let ago = burnerAgo(date)
    return String(localized: "Updated \(ago)")
}

/// The days a list groups its mail under, by the sdk's names.
enum BurnerDay {
    static func title(_ day: String) -> String {
        switch day {
        case "":
            return ""
        case SdkSidecarDayToday:
            return sidecarText("burner_today")
        case SdkSidecarDayYesterday:
            return sidecarText("burner_yesterday")
        case SdkSidecarDayWeek:
            return sidecarText("burner_this_week")
        default:
            return month(day)
        }
    }

    /// When a message came, as every list of mail says it (MailTime). `day` is
    /// the one it stands under, "" in a list without days.
    static func time(_ date: Date, day: String = "") -> String {
        switch MailTime.of(date, under: heading(day), now: Date(), calendar: .current) {
        case .time:
            return date.formatted(date: .omitted, time: .shortened)
        case .weekday:
            return date.formatted(.dateTime.weekday(.abbreviated))
        case .date(let hasYear):
            return hasYear
                ? date.formatted(date: .abbreviated, time: .omitted)
                : date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    private static func heading(_ day: String) -> MailTime.Heading {
        switch day {
        case "":
            return .none
        case SdkSidecarDayToday:
            return .today
        case SdkSidecarDayYesterday:
            return .yesterday
        case SdkSidecarDayWeek:
            return .week
        default:
            return .older
        }
    }

    // "2026-11" in the language's own form of a month and its year
    private static func month(_ name: String) -> String {
        let parts = name.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return name }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = 15
        guard let date = Calendar(identifier: .gregorian).date(from: components) else { return name }
        return date.formatted(.dateTime.month(.wide).year())
    }
}

/// "14 Nov 2026 at 09:12".
func burnerMoment(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .shortened)
}

/// "1.2 MB".
func burnerSize(_ byteCount: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
}

/// The words of a Burner page's read. `errorId` tells a device whose mail has
/// not started from the other refusals.
func burnerReadWords(
    _ shown: KitShown?,
    empty: String,
    failed: String = String(localized: "Couldn't load. Check your connection and try again."),
    unavailable: String? = nil,
    notAllowed: String? = nil
) -> KitReadWords {
    KitReadWords(
        empty: empty,
        failed: failed,
        unavailable: shown?.errorId == SdkSidecarMailErrorNoMail
            ? sidecarText("burner_not_ready")
            : unavailable ?? sidecarText("burner_unavailable"),
        notAllowed: notAllowed
    )
}

/// The device's time zone, as the sdk's lists of mail take it: its name, and
/// its offset now for where the name isn't known.
struct BurnerZone {
    let name = TimeZone.current.identifier
    let offsetSeconds = TimeZone.current.secondsFromGMT()
}
