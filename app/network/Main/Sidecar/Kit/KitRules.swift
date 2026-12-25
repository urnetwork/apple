//
//  KitRules.swift
//  URnetwork
//
//  How the kit lays things out, apart from how it draws them: plain functions
//  of plain values, with no SwiftUI. They answer only from a count, a width or
//  a font size; what a screen shows and allows is its Go view controller's to
//  decide. Android's ui/kit/KitRules.kt has the same rules, and every app is
//  held to the same vectors (networkTests/Fixtures/kit-vectors.json, a copy of
//  Android's, KitRulesTests).
//

import Foundation

/// What the rules are held to. A size is a policy of the design, so none is
/// written where it is used.
struct KitRuleSettings {
    /// the most a list, a graph or a count shows whole on every device
    /// (DESIGN-UI "Size-adaptive display")
    var smallCount: Int
    /// the most it shows grouped; past it, a summary with filters, search and pages
    var mediumCount: Int
    /// the most steps a progress bar draws apart, one segment each
    /// (DESIGN-UI "Program progress", Size tiers)
    var segmentCount: Int
    /// the text scale from which a title may take a second line
    var largeFontScale: Double
    /// the most of a row's width its end may take before a text that doesn't
    /// fit beside it goes under it
    var endShare: Double
    /// the actions in view on a row or a card; the rest go in its menu
    var actionCount: Int
    /// how many rows from an end of a windowed list the next ones are asked for
    var nearRowCount: Int
    /// the least of a strip a state with anything in it keeps
    var leastStripShare: Double

    static func `default`() -> KitRuleSettings {
        KitRuleSettings(
            smallCount: 12,
            mediumCount: 100,
            segmentCount: 12,
            largeFontScale: 1.3,
            endShare: 0.4,
            actionCount: 2,
            nearRowCount: 10,
            leastStripShare: 0.02
        )
    }
}

// MARK: size tiers

/// The form a list takes for how much it holds.
enum KitTier: String {
    case empty
    case small
    case medium
    case large
}

/// What the folding of a list needs to know of one of its groups.
struct KitGroupInfo: Equatable {
    /// stable while the group's rows change
    let key: String
    let count: Int
    /// something in it waits on the person or failed
    var isUrgent = false
    /// it holds the row whose detail is open
    var isSelected = false
}

// MARK: what a read shows

/// What takes the content's place. The screen's controller decides it: a
/// missing permission or surface never looks like an empty answer, and empty
/// is only ever a read that answered.
enum KitBody: String {
    /// no answer yet, and none held from before
    case skeleton
    case content
    case empty
    /// the first read failed; a failed refresh keeps the content
    case failed
    /// it waits for the person to unlock it on this device
    case locked
    /// this device, network or build has no such read
    case unavailable
    /// the read exists and this person may not make it
    case notAllowed = "not_allowed"

    /// The sdk's read state. One this app doesn't know is unavailable, so it
    /// never passes for content or for an empty answer.
    init(readState: String) {
        self = readState == "loading" ? .skeleton : KitBody(rawValue: readState) ?? .unavailable
    }

    /// It could not be read, or not by this person: nobody there takes what is
    /// written on its page.
    var isRefused: Bool {
        switch self {
        case .failed, .locked, .unavailable, .notAllowed: return true
        case .skeleton, .content, .empty: return false
        }
    }
}

/// The one quiet line over content that is kept from an earlier read.
enum KitStale: String {
    case none
    case offline
    case refreshFailed = "refresh_failed"
}

/// What a read shows, as its controller decided.
struct KitShown: Equatable {
    var body: KitBody
    var stale = KitStale.none
    /// Retry is offered
    var canRetry = false
    /// a refresh the person asked for runs over what shows
    var isRefreshing = false
    /// when the content was last known to be right, nil before that
    var updatedAt: Date?
    /// the refusal's name, "" for none
    var errorId = ""
    /// the device that it is about, "" for none
    var errorDeviceName = ""

    /// Before a screen's controller first answers.
    static let loading = KitShown(body: .skeleton)
}

// MARK: layout

/// Where a row lies on its card: which corners are the card's, and whether a
/// hairline parts it from the row above.
enum KitPlace: String {
    case only
    case first
    case middle
    case last

    var startsCard: Bool { self == .only || self == .first }
    var endsCard: Bool { self == .only || self == .last }
}

/// The blocks of a page's column.
enum KitBlock: String {
    case title
    case card
    case note
    case other
}

/// The space between two blocks of a page.
enum KitGap: String {
    case none
    case tight
    case block
    case section
}

/// How a row lays out its two sides: a title and its end, or a label and its value.
enum KitSplit: String {
    case beside
    case under
}

// MARK: progress

/// One step's part of a bar: how much of it is filled, and how much of that
/// failed; both 0 to 1.
struct KitPart: Equatable {
    var filled: Double
    var failed: Double = 0

    /// The part within its bounds, whatever was given.
    var clean: KitPart {
        let filled = self.filled.isFinite ? min(1, max(0, self.filled)) : 0
        let failed = self.failed.isFinite ? min(filled, max(0, self.failed)) : 0
        return KitPart(filled: filled, failed: failed)
    }
}

enum KitProgress: Equatable {
    /// one segment for each step of a short plan
    case segments([KitPart])
    /// one bar for a count, or for a plan too long for segments
    case filled(KitPart)
    /// open-ended work: stripes that never move
    case indefinite

    /// The filled share of the whole bar, for a screen reader; nil for an
    /// indefinite one.
    var share: Double? {
        switch self {
        case .segments(let parts):
            return parts.reduce(0) { $0 + $1.filled } / Double(max(1, parts.count))
        case .filled(let part):
            return part.filled
        case .indefinite:
            return nil
        }
    }
}

// MARK: the rules

enum KitRules {

    /// The tier of a list of `count` things: what the person may see, across
    /// pages, before a search or a filter.
    static func tier(count: Int, settings: KitRuleSettings = .default()) -> KitTier {
        if count <= 0 {
            return .empty
        }
        if count <= settings.smallCount {
            return .small
        }
        return count <= settings.mediumCount ? .medium : .large
    }

    /// Whether a group's name opens and closes it: only in a compact pane,
    /// and only past the small tier.
    static func groupsFold(tier: KitTier, isWide: Bool) -> Bool {
        !isWide && (tier == .medium || tier == .large)
    }

    /// The keys of the groups whose rows show; the others show their name and
    /// count. A compact pane shows the urgent groups of a longer list, or its
    /// first group where none is urgent, and always the one with the open
    /// row, so shrinking a window never hides what the person reads. What the
    /// person opened or closed (`chosen`) wins over all but that.
    static func openGroups(
        _ groups: [KitGroupInfo],
        tier: KitTier,
        isWide: Bool,
        chosen: [String: Bool] = [:]
    ) -> Set<String> {
        let held = groups.filter { 0 < $0.count }
        let first = held.first { $0.isUrgent } ?? held.first
        let folds = groupsFold(tier: tier, isWide: isWide)
        return Set(held.filter { group in
            group.isSelected || !folds || (chosen[group.key] ?? (group.isUrgent || group.key == first?.key))
        }.map(\.key))
    }

    /// The share of a strip each count takes, in their order, summing to 1.
    /// One failure among thousands still shows; an empty state takes none.
    static func stripShares(_ counts: [Int], settings: KitRuleSettings = .default()) -> [Double] {
        let held = counts.map { Double(max(0, $0)) }
        let total = held.reduce(0, +)
        guard 0 < total else { return counts.map { _ in 0 } }
        let raised = held.map { $0 == 0 ? 0 : max($0 / total, settings.leastStripShare) }
        let sum = raised.reduce(0, +)
        return raised.map { $0 / sum }
    }

    static func place(index: Int, count: Int) -> KitPlace {
        if count <= 1 {
            return .only
        }
        if index <= 0 {
            return .first
        }
        return count - 1 <= index ? .last : .middle
    }

    /// The space above a block: a section stands apart, its title and a note
    /// keep to their card.
    static func gap(after previous: KitBlock?, before next: KitBlock) -> KitGap {
        guard let previous else { return .none }
        if next == .title {
            return .section
        }
        return previous == .title || next == .note ? .tight : .block
    }

    /// The sides stay beside each other while both fit on one line, or while
    /// the end is short enough that the start wraps beside it; a longer end
    /// goes under the start, whole. Widths measured unwrapped.
    static func split(
        start: Double,
        end: Double,
        gap: Double,
        width: Double,
        settings: KitRuleSettings = .default()
    ) -> KitSplit {
        start + gap + end <= width || end <= width * settings.endShare ? .beside : .under
    }

    /// The lines a row's title may take: one, and a second where the person
    /// reads large text.
    static func titleLines(fontScale: Double, settings: KitRuleSettings = .default()) -> Int {
        settings.largeFontScale <= fontScale ? 2 : 1
    }

    /// Whether a choice of options this wide fits one row of equal segments;
    /// else it is a list of rows.
    static func choiceFits(optionWidths: [Double], width: Double) -> Bool {
        guard let widest = optionWidths.max() else { return false }
        return widest * Double(optionWidths.count) <= width
    }

    /// How many of `count` actions show, in their order; the rest are in the
    /// menu after them.
    static func actionsShown(_ count: Int, settings: KitRuleSettings = .default()) -> Int {
        min(count, settings.actionCount)
    }

    /// The bar of a plan, each step counting as one.
    static func progress(parts: [KitPart], settings: KitRuleSettings = .default()) -> KitProgress {
        let clean = parts.map(\.clean)
        if clean.isEmpty {
            return .indefinite
        }
        if clean.count <= settings.segmentCount {
            return .segments(clean)
        }
        return .filled(KitPart(
            filled: clean.reduce(0) { $0 + $1.filled } / Double(clean.count),
            failed: clean.reduce(0) { $0 + $1.failed } / Double(clean.count)
        ))
    }

    /// The bar of a count: `done` and `failed` of `total`, finished work being
    /// both. No total is no bar to fill.
    static func progress(done: Int64, failed: Int64, total: Int64) -> KitProgress {
        guard 0 < total else { return .indefinite }
        return .filled(KitPart(
            filled: (Double(done) + Double(failed)) / Double(total),
            failed: Double(failed) / Double(total)
        ).clean)
    }

    static var isRightToLeft: Bool {
        Locale.current.language.characterDirection == .rightToLeft
    }

    /// The facts of a row's one supporting line, the blank ones left out:
    /// "This device · 9 min. ago". Nil for none. Where the page reads right to
    /// left each keeps its own direction, or a Latin name would take the time
    /// beside it apart.
    static func facts(_ facts: [String?], locale: Locale = .current, isRightToLeft: Bool = KitRules.isRightToLeft) -> String? {
        let kept = facts.compactMap { fact -> String? in
            guard let fact, !fact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return isRightToLeft ? "\u{2068}\(fact)\u{2069}" : fact
        }
        return kept.isEmpty ? nil : kept.joined(separator: factSeparator(locale: locale))
    }

    /// What stands between two facts: a dot, but a comma where the app writes
    /// Arabic-Indic or Persian digits, whose zero looks like the dot. Arabic
    /// has Latin digits in some countries, so the zero decides.
    static func factSeparator(locale: Locale) -> String {
        ["\u{0660}", "\u{06F0}"].contains(0.formatted(.number.locale(locale))) ? "\u{060C} " : " · "
    }

    /// Each row's place on its card where the rows of one group share a card,
    /// given each row's group in their order.
    static func places(groups: [String]) -> [KitPlace] {
        groups.indices.map { index in
            let starts = index == 0 || groups[index - 1] != groups[index]
            let ends = index == groups.count - 1 || groups[index + 1] != groups[index]
            switch (starts, ends) {
            case (true, true):
                return .only
            case (true, false):
                return .first
            case (false, true):
                return .last
            case (false, false):
                return .middle
            }
        }
    }

    // MARK: a window of a long list

    /// Which end of a window to ask for more at, given the rows in view: the
    /// one with `nearRowCount` or fewer rows left before it.
    static func isNearFirst(firstShown: Int, settings: KitRuleSettings = .default()) -> Bool {
        firstShown <= settings.nearRowCount
    }

    static func isNearLast(lastShown: Int, count: Int, settings: KitRuleSettings = .default()) -> Bool {
        count - 1 - lastShown <= settings.nearRowCount
    }

    /// Whether the list follows its newest row: while the person is at it, and
    /// still when the end moved away without the person having moved.
    static func follows(following: Bool, isAway: Bool, personMoved: Bool) -> Bool {
        !isAway || (following && !personMoved)
    }

    /// The point of a row and of its viewport that lie on each other while the
    /// row's top is `top` below the viewport's: scrolling the row to it puts
    /// the row back where it was. Out of 0 to 1 for a row that is cut.
    static func anchor(top: Double, height: Double, viewportHeight: Double) -> Double {
        let room = viewportHeight - height
        // a row as tall as its viewport lies the same at every point
        return abs(room) < 1 ? 0 : top / room
    }
}

// MARK: money

/// How exact an amount of money is.
enum KitMoneyForm: String {
    /// a balance or a sum: to the cent, and never a small amount as zero ("< $0.01")
    case balance
    /// a price or a running cost: to the cent, to four places under one
    case price
    /// what an approval or a receipt charges: every digit there is, to the nano-dollar
    case exact
}

enum KitMoney {
    private static let nanoDigits = 9

    /// USD from nano-USD as `locale` writes money.
    static func text(nanoUsd: Int64, form: KitMoneyForm, locale: Locale = .current) -> String {
        let amount = Decimal(nanoUsd) / pow(Decimal(10), nanoDigits)
        let cent = Decimal(1) / Decimal(100)
        let isUnderCent = nanoUsd != 0 && abs(amount) < cent
        let mostDigits: Int
        switch form {
        case .balance:
            mostDigits = 2
        case .price:
            mostDigits = isUnderCent ? 4 : 2
        case .exact:
            mostDigits = nanoDigits
        }
        let format = Decimal.FormatStyle.Currency(code: "USD", locale: locale)
            .precision(.fractionLength(2...mostDigits))
            .rounded(rule: .toNearestOrAwayFromZero)
        // the least the form can show, and whether half of it is still more
        let least = Decimal(1) / pow(Decimal(10), mostDigits)
        if nanoUsd != 0, abs(amount) * 2 < least {
            let bound = marked(format.format(nanoUsd < 0 ? -least : least), locale: locale)
            return nanoUsd < 0 ? "> \(bound)" : "< \(bound)"
        }
        return marked(format.format(amount), locale: locale)
    }

    /// "US$" keeps its order in a line written from right to left, where a
    /// dollar sign at its end would move to the other side.
    private static func marked(_ money: String, locale: Locale) -> String {
        guard locale.language.characterDirection == .rightToLeft else { return money }
        return money.replacingOccurrences(of: "US$", with: "US$\u{200E}")
    }
}
