//
//  LimitWords.swift
//  URnetwork
//
//  What a person reads where a limit of the network refuses something, by the
//  sdk's text for it (SidecarLimitText): which limit and how much of it is
//  used, then what helps.
//

import Foundation
import URnetworkSdk

enum LimitWords {
    /// Whether the App Store can sell this network a bigger plan than it has:
    /// UR Pro, to a free network that isn't a Team (MainView). Read as a page
    /// is, on the main thread.
    nonisolated(unsafe) static var sellsBiggerPlan: () -> Bool = { false }

    /// Both sentences, nil for no limit.
    static func text(_ limit: SdkSidecarLimitText?) -> String? {
        limit.map(LimitLine.init)?.text
    }

    static func text(_ limit: SdkSidecarLimitText, sellsBiggerPlan: Bool) -> String {
        keys(limit, sellsBiggerPlan: sellsBiggerPlan).map { sentence($0, limit) }.joined(separator: " ")
    }

    /// What only a purchase lifts says so where it is sold here, and nowhere
    /// else: credit isn't.
    static func keys(_ limit: SdkSidecarLimitText, sellsBiggerPlan: Bool) -> [String] {
        let help = sellsBiggerPlan && limit.offerId == SdkSidecarLimitOfferPlan ? limit.offerKey : limit.helpKey
        return [limit.factKey, help].filter { !$0.isEmpty }
    }

    private static func sentence(_ key: String, _ limit: SdkSidecarLimitText) -> String {
        guard key.hasPrefix("limit_help_") else {
            // a text without the two leaves them out
            return sidecarText(key, amount(limit.used, limit.usedSize), amount(limit.limit, limit.limitSize))
        }
        return sidecarText(key, sidecarDate(millis: limit.untilMillis).map { until($0, isDay: limit.untilIsDay) } ?? "")
    }

    private static func amount(_ count: Int64, _ size: SdkSidecarMailSize?) -> String {
        size.map { ComposeWords.size(MailSize($0)) } ?? count.formatted()
    }

    private static func until(_ at: Date, isDay: Bool) -> String {
        isDay ? at.formatted(.dateTime.day().month(.abbreviated)) : PublicNamesWords.until(at)
    }
}

/// The text as a value: what is sold here is asked when it shows.
struct LimitLine: Equatable {
    var plain: String
    /// with the bigger plan that helps
    var offer: String

    var text: String { LimitWords.sellsBiggerPlan() ? offer : plain }
}

extension LimitLine {
    init(_ limit: SdkSidecarLimitText) {
        self.init(plain: LimitWords.text(limit, sellsBiggerPlan: false), offer: LimitWords.text(limit, sellsBiggerPlan: true))
    }
}
