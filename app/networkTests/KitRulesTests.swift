//
//  KitRulesTests.swift
//  networkTests
//

import Foundation
import Testing
@testable import URnetwork

/**
 * The kit's rules against the vectors every app is held to: a copy of
 * Android's file (app/src/test/resources/kit/kit-vectors.json), which
 * test-sidecar-foundation_test.go compares with the original where the android
 * repository is beside this one.
 */
struct KitRulesTests {

    private static let vectors: [String: Any] = {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/kit-vectors.json")
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return root
    }()

    /// The cases of one rule, never none: a missing file fails each test.
    private func cases(_ rule: String) throws -> [[String: Any]] {
        let cases = try #require(Self.vectors[rule] as? [[String: Any]])
        #expect(!cases.isEmpty)
        return cases
    }

    private func double(_ value: Any?) throws -> Double {
        try #require(value as? NSNumber).doubleValue
    }

    private func int(_ value: Any?) throws -> Int {
        try #require(value as? NSNumber).intValue
    }

    private func close(_ left: Double, _ right: Double) -> Bool {
        abs(left - right) < 0.00001
    }

    @Test func aListsTierIsItsCount() throws {
        for vector in try cases("tiers") {
            #expect(KitRules.tier(count: try int(vector["count"])).rawValue == vector["tier"] as? String)
        }
    }

    @Test func theGroupsThatShowAndFold() throws {
        for vector in try cases("open_groups") {
            let why = vector["why"] as? String ?? ""
            let groups = try #require(vector["groups"] as? [[String: Any]]).map { group in
                KitGroupInfo(
                    key: try #require(group["key"] as? String), count: try int(group["count"]),
                    isUrgent: group["urgent"] as? Bool ?? false, isSelected: group["selected"] as? Bool ?? false
                )
            }
            let tier = KitRules.tier(count: try int(vector["total"]))
            let isWide = try #require(vector["wide"] as? Bool)
            let chosen = vector["chosen"] as? [String: Bool] ?? [:]
            let open = KitRules.openGroups(groups, tier: tier, isWide: isWide, chosen: chosen)
            #expect(open == Set(try #require(vector["open"] as? [String])), "\(why)")
            #expect(KitRules.groupsFold(tier: tier, isWide: isWide) == vector["folds"] as? Bool, "\(why)")
        }
    }

    @Test func aRowsPlaceOnItsCard() throws {
        for vector in try cases("place") {
            let place = KitRules.place(index: try int(vector["index"]), count: try int(vector["count"]))
            #expect(place.rawValue == vector["place"] as? String)
        }
    }

    @Test func theRowsOfAGroupShareACard() {
        #expect(KitRules.places(groups: []) == [])
        #expect(KitRules.places(groups: ["today"]) == [.only])
        #expect(KitRules.places(groups: ["today", "today", "today", "may", "june", "june"])
            == [.first, .middle, .last, .only, .first, .last])
        // a group's name that comes again later is another card
        #expect(KitRules.places(groups: ["a", "b", "a"]) == [.only, .only, .only])
    }

    @Test func theSpaceBetweenTwoBlocks() throws {
        for vector in try cases("gap") {
            let previous = (vector["previous"] as? String).flatMap(KitBlock.init(rawValue:))
            let next = try #require((vector["next"] as? String).flatMap(KitBlock.init(rawValue:)))
            #expect(KitRules.gap(after: previous, before: next).rawValue == vector["gap"] as? String)
        }
    }

    @Test func aLongValueGoesUnderItsLabel() throws {
        for vector in try cases("split") {
            let split = KitRules.split(
                start: try double(vector["start"]), end: try double(vector["end"]),
                gap: try double(vector["gap"]), width: try double(vector["width"])
            )
            #expect(split.rawValue == vector["split"] as? String, "\(vector["why"] ?? "")")
        }
    }

    @Test func titlesChoicesAndActions() throws {
        for vector in try cases("title_lines") {
            #expect(KitRules.titleLines(fontScale: try double(vector["font_scale"])) == (try int(vector["lines"])))
        }
        for vector in try cases("choice") {
            let widths = try #require(vector["widths"] as? [NSNumber]).map(\.doubleValue)
            #expect(KitRules.choiceFits(optionWidths: widths, width: try double(vector["width"])) == vector["fits"] as? Bool)
        }
        for vector in try cases("actions") {
            #expect(KitRules.actionsShown(try int(vector["count"])) == (try int(vector["shown"])))
        }
    }

    @Test func aPlansBar() throws {
        for vector in try cases("progress_steps") {
            let parts = try #require(vector["parts"] as? [[NSNumber]]).map {
                KitPart(filled: $0[0].doubleValue, failed: $0[1].doubleValue)
            }
            try expectProgress(KitRules.progress(parts: parts), vector, failed: vector["failed"])
        }
    }

    @Test func aCountsBar() throws {
        for vector in try cases("progress_count") {
            let progress = KitRules.progress(
                done: Int64(try int(vector["done"])), failed: Int64(try int(vector["failed"])),
                total: Int64(try int(vector["total"]))
            )
            try expectProgress(progress, vector, failed: vector["failed_share"])
        }
    }

    private func expectProgress(_ progress: KitProgress, _ vector: [String: Any], failed: Any?) throws {
        let why = vector["why"] as? String ?? ""
        let form: String
        let failedShare: Double
        switch progress {
        case .segments(let parts):
            form = "segments"
            failedShare = parts.reduce(0) { $0 + $1.failed } / Double(parts.count)
        case .filled(let part):
            form = "filled"
            failedShare = part.failed
        case .indefinite:
            form = "indefinite"
            failedShare = 0
        }
        #expect(form == vector["form"] as? String, "\(why)")
        if let share = vector["share"] as? NSNumber {
            #expect(close(try #require(progress.share), share.doubleValue), "\(why)")
        } else {
            #expect(progress.share == nil, "\(why)")
        }
        if let failed = failed as? NSNumber {
            #expect(close(failedShare, failed.doubleValue), "\(why)")
        }
    }

    @Test func aStripShowsEveryStateThatHasAnything() throws {
        for vector in try cases("strip") {
            let counts = try #require(vector["counts"] as? [NSNumber]).map(\.intValue)
            let want = try #require(vector["shares"] as? [NSNumber]).map(\.doubleValue)
            let shares = KitRules.stripShares(counts)
            #expect(shares.count == want.count)
            #expect(zip(shares, want).allSatisfy { close($0, $1) }, "\(vector["why"] ?? "") \(shares)")
        }
    }

    @Test func aSupportingLineLeavesOutTheBlankFacts() throws {
        for vector in try cases("facts") {
            let facts = try #require(vector["facts"] as? [Any]).map { $0 as? String }
            #expect(KitRules.facts(facts, isRightToLeft: false) == vector["text"] as? String)
        }
    }

    @Test func aFactKeepsItsDirectionInARightToLeftLine() {
        #expect(
            KitRules.facts(["Example model", "", "9"], isRightToLeft: true)
                == "\u{2068}Example model\u{2069} · \u{2068}9\u{2069}"
        )
        #expect(KitRules.facts([nil, " "], isRightToLeft: true) == nil)
    }

    @Test func moneyIsWrittenAsItsUseAsks() throws {
        let locale = Locale(identifier: "en_US")
        for vector in try cases("money") {
            let form = try #require((vector["form"] as? String).flatMap(KitMoneyForm.init(rawValue:)))
            let nanoUsd = try #require(vector["nano_usd"] as? NSNumber).int64Value
            #expect(KitMoney.text(nanoUsd: nanoUsd, form: form, locale: locale) == vector["text"] as? String)
        }
    }

    // MARK: rules with no vectors yet

    /// The zero of Arabic-Indic and of Persian digits looks like the dot.
    @Test func aCommaJoinsFactsWhereTheDigitsLookLikeTheDot() {
        for id in ["ar_EG", "fa_IR", "en_US@numbers=arab"] {
            #expect(KitRules.facts(["a", nil, "b"], locale: Locale(identifier: id)) == "a\u{060C} b", "\(id)")
        }
        for id in ["en_US", "de_DE", "he_IL", "ar_MA", "ar_EG@numbers=latn"] {
            #expect(KitRules.facts(["a", " ", "b"], locale: Locale(identifier: id)) == "a · b", "\(id)")
        }
    }

    @Test func dollarsKeepTheirOrderFromRightToLeft() {
        for form in [KitMoneyForm.balance, .price, .exact] {
            let arabic = KitMoney.text(nanoUsd: 2_500_000_000, form: form, locale: Locale(identifier: "ar_EG"))
            #expect(arabic.contains("US$\u{200E}"), "\(arabic)")
            #expect(!KitMoney.text(nanoUsd: 2_500_000_000, form: form, locale: Locale(identifier: "en_CA")).contains("\u{200E}"))
        }
    }

    @Test func aReadStateTheAppDoesNotKnowIsUnavailable() {
        #expect(KitBody(readState: "loading") == .skeleton)
        #expect(KitBody(readState: "content") == .content)
        #expect(KitBody(readState: "empty") == .empty)
        #expect(KitBody(readState: "failed") == .failed)
        #expect(KitBody(readState: "locked") == .locked)
        #expect(KitBody(readState: "not_allowed") == .notAllowed)
        #expect(KitBody(readState: "unavailable") == .unavailable)
        #expect(KitBody(readState: "something_new") == .unavailable)
        #expect(KitBody(readState: "") == .unavailable)
    }

    @Test func aListAsksForMoreTenRowsFromAnEnd() {
        #expect(KitRules.isNearFirst(firstShown: 10))
        #expect(!KitRules.isNearFirst(firstShown: 11))
        #expect(KitRules.isNearLast(lastShown: 189, count: 200))
        #expect(!KitRules.isNearLast(lastShown: 188, count: 200))
    }

    /// `scrollTo` lays the anchor's point of the row on the same point of the
    /// viewport: the row's top is then where it was.
    @Test func aRowGoesBackToWhereItWas() {
        for (top, height, viewportHeight) in [(0.0, 56.0, 600.0), (-30, 56, 600), (570, 56, 600), (-100, 900, 600)] {
            let anchor = KitRules.anchor(top: top, height: height, viewportHeight: viewportHeight)
            #expect(abs(anchor * viewportHeight - anchor * height - top) < 0.001)
        }
        #expect(KitRules.anchor(top: 10, height: 600, viewportHeight: 600) == 0)
    }

    @Test func aListFollowsItsNewestUntilThePersonMovesAway() {
        // at the end, however it got there
        #expect(KitRules.follows(following: false, isAway: false, personMoved: true))
        // the end grew under it
        #expect(KitRules.follows(following: true, isAway: true, personMoved: false))
        #expect(!KitRules.follows(following: true, isAway: true, personMoved: true))
        #expect(!KitRules.follows(following: false, isAway: true, personMoved: false))
    }
}
