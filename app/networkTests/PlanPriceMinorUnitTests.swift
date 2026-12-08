//
//  PlanPriceMinorUnitTests.swift
//  networkTests
//
//  The sdk's per-month equivalent rounds up at the store currency's minor
//  unit, so it takes that currency's exponent (PlanPrice.minorUnitDigits). A
//  fixed 2 rounded a yen price up at the hundredth of a yen, and the yen
//  format then rounded it down: ¥3,700 a year read ¥308 a month, not ¥309.
//

import Foundation
import Testing
import URnetworkSdk
@testable import URnetwork

struct PlanPriceMinorUnitTests {

    @Test func eachCurrencyHasItsExponent() {
        #expect(PlanPrice.minorUnitDigits(currencyCode: "USD") == 2)
        #expect(PlanPrice.minorUnitDigits(currencyCode: "EUR") == 2)
        #expect(PlanPrice.minorUnitDigits(currencyCode: "JPY") == 0)
        #expect(PlanPrice.minorUnitDigits(currencyCode: "KRW") == 0)
        #expect(PlanPrice.minorUnitDigits(currencyCode: "KWD") == 3)
    }

    @Test func aYenEquivalentIsRoundedUpAtTheYen() throws {
        let digits = PlanPrice.minorUnitDigits(currencyCode: "JPY")
        let computed = try #require(SdkComputePriceEquivalent(3700, 400, digits))
        // 3700 / 12 = 308.33: up to the next yen, never down to ¥308
        #expect(computed.monthlyEquivalentMinor == 309)
        #expect(Decimal(computed.monthlyEquivalentMinor) / pow(Decimal(10), digits) == 309)
    }
}
