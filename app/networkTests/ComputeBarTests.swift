//
//  ComputeBarTests.swift
//  networkTests
//
//  The compute balance bar: what it draws in each state, that it leaves no gap
//  where it isn't shown, where a tap leads, and what the app hands the
//  widgets. Where it stands is ComputeBarPlacesTests'.
//

import Foundation
import SwiftUI
import Testing
import URnetworkSdk
@testable import URnetwork

@MainActor
struct ComputeBarTests {

    // MARK: the states

    private static func content(
        used: Int64 = 3_100_000_000, setAside: Int64 = 4_320_000_000, available: Int64 = 12_400_000_000,
        points: (Int64, Int64, Int64) = (1564, 2180, 6256)
    ) -> ComputeBarScreen {
        ComputeBarScreen(
            version: 1, shown: KitShown(body: .content), sinceDay: "2026-12-14", usedNanoUsd: used,
            setAsideNanoUsd: setAside, availableNanoUsd: available, usedPoints: points.0, setAsidePoints: points.1,
            availablePoints: points.2
        )
    }

    private static let loading = ComputeBarScreen(version: 1)
    private static let empty = ComputeBarScreen(version: 1, shown: KitShown(body: .empty))
    private static let failed = ComputeBarScreen(version: 1, shown: KitShown(body: .failed, canRetry: true))
    private static let belowZero = content(setAside: 0, available: -1_200_000_000, points: (10_000, 0, 0))
    /// the most an amount can be
    private static let largest = content(
        used: .max, setAside: .max, available: .max, points: (3334, 3333, 3333)
    )

    private static func money(_ nanoUsd: Int64) -> String { KitMoney.text(nanoUsd: nanoUsd, form: .balance) }

    @Test func theAmountIsWhatIsAvailable() {
        #expect(ComputeBarWords.amount(Self.content()) == Self.money(12_400_000_000))
        #expect(ComputeBarWords.amount(Self.belowZero) == Self.money(-1_200_000_000))
        // somebody who never bought compute has nothing, and is told so
        #expect(ComputeBarWords.amount(Self.empty) == Self.money(0))
    }

    @Test func anAmountThatIsntKnownIsNeverZero() {
        for screen in [Self.loading, Self.failed, ComputeBarScreen()] {
            #expect(ComputeBarWords.amount(screen) == nil)
            #expect(ComputeBarWords.label(screen) == ComputeBarWords.name)
            #expect(ComputeBarWords.since(screen) == nil)
        }
    }

    @Test func aReaderHearsTheThreeAmountsAtOnce() {
        #expect(ComputeBarWords.label(Self.content()) == sidecarText(
            "compute_bar_label", Self.money(3_100_000_000), Self.money(4_320_000_000), Self.money(12_400_000_000)
        ))
        #expect(ComputeBarWords.since(Self.content())?.isEmpty == false)
    }

    @Test func theLastAmountsStayWhereALaterReadFailed() {
        var screen = Self.content()
        screen.shown.stale = .offline
        #expect(ComputeBarWords.amount(screen) == Self.money(12_400_000_000))
        #expect(!screen.offersRetry(transferOffersRetry: false))
    }

    @Test func oneRetryStandsForBothBars() {
        #expect(Self.failed.offersRetry(transferOffersRetry: false))
        #expect(!Self.failed.offersRetry(transferOffersRetry: true))
        #expect(!Self.loading.offersRetry(transferOffersRetry: false))
        #expect(!ComputeBarScreen(version: 1, shown: KitShown(body: .failed)).offersRetry(transferOffersRetry: false))
    }

    // MARK: the drawing

    private func height(
        _ screen: ComputeBarScreen, scheme: ColorScheme = .light, size: DynamicTypeSize = .large, width: CGFloat = 320
    ) -> CGFloat {
        let page = VStack(alignment: .leading) {
            Text(verbatim: "above")
            ComputeBarDrawing(screen: screen, transferOffersRetry: true, open: {})
        }
        .environmentObject(ThemeManager.shared)
        .environment(\.colorScheme, scheme)
        .environment(\.dynamicTypeSize, size)
        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(width: width, height: nil)
        var drawn = CGSize.zero
        renderer.render { size, _ in drawn = size }
        #expect(drawn.width <= width + 1, "wider than the page")
        return drawn.height
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func nothingMovesWhenTheAmountComes(scheme: ColorScheme) {
        let whileLoading = height(Self.loading, scheme: scheme)
        #expect(0 < whileLoading)
        for screen in [Self.content(), Self.empty, Self.failed, Self.belowZero] {
            #expect(abs(height(screen, scheme: scheme) - whileLoading) < 1)
        }
    }

    @Test func theLargestAmountAndTheLargestTextFit() {
        for size in [DynamicTypeSize.xSmall, .large, .accessibility1, .accessibility5] {
            for screen in [Self.loading, Self.largest, Self.belowZero] {
                #expect(0 < height(screen, size: size))
            }
        }
        #expect(height(Self.largest) < height(Self.largest, size: .accessibility5))
    }

    @Test func aBarThatIsntShownLeavesNoGap() {
        var hidden = Self.content()
        hidden.isShown = false
        let alone = ImageRenderer(content: VStack(alignment: .leading) { Text(verbatim: "above") })
        alone.proposedSize = ProposedViewSize(width: 320, height: nil)
        var drawn = CGSize.zero
        alone.render { size, _ in drawn = size }
        #expect(abs(height(hidden) - drawn.height) < 1)
        #expect(drawn.height < height(Self.content()))
    }

    private static func defaults() -> UserDefaults {
        let name = "ComputeBarTests"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func whoHasNoBarSeesNoneWhileItIsAskedAgain() {
        let defaults = Self.defaults()
        let bar = ComputeBar(widget: Kept().widget(), defaults: defaults)
        bar.follow(nil, id: nil, person: "one")
        #expect(bar.drawn.isShown && bar.settled(Self.loading).isShown)
        var hidden = ComputeBarScreen(version: 1, shown: KitShown(body: .unavailable))
        hidden.isShown = false
        #expect(!bar.settled(hidden).isShown)
        #expect(!bar.settled(Self.loading).isShown && !bar.settled(Self.failed).isShown)
        // after a restart too
        let next = ComputeBar(widget: Kept().widget(), defaults: defaults)
        next.follow(nil, id: nil, person: "one")
        #expect(!next.drawn.isShown)
        // until the answer is another
        #expect(next.settled(Self.empty).isShown && next.settled(Self.loading).isShown)
        // and it is one person's
        #expect(!next.settled(hidden).isShown)
        next.follow(nil, id: nil, person: "two")
        #expect(next.drawn.isShown)
    }

    @Test func aBarKeepsAStripUnderLargeText() {
        #expect(BalanceBarLayout.height(legend: 16) == BalanceBarLayout.height)
        #expect(BalanceBarLayout.height(legend: 60) == 60 + BalanceBarLayout.gap + BalanceBarLayout.leastBar)
    }

    // MARK: the tap

    @Test func thePagesOfTheBalanceOpenInItsSheet() {
        #expect(ComputeBalanceSheet.isHere(.computeBalance(.charges)))
        #expect(ComputeBalanceSheet.isHere(.computeBalance(.credits)))
        #expect(ComputeBalanceSheet.isHere(.models(.providers)))
        #expect(!ComputeBalanceSheet.isHere(.leaderboard))
    }

    @Test func aWidgetsTapLandsOnThePageAndNotOnConnect() throws {
        let destination = try #require(WidgetDestination(url: WidgetDestination.compute.url))
        #expect(destination == .compute)
        let router = DeepLinkRouter()
        router.open(destination)
        // the connect view would take it
        #expect(router.pending == nil)
        #expect(router.consumeComputeBalance())
        #expect(router.consumeAccountLanding() == [.sidecar(.computeBalance(.home))])
        #expect(!router.consumeComputeBalance())
        #expect(router.consumeAccountLanding() == nil)
    }

    @Test func thePlansOpenOverWhatIsInFront() {
        let plans = ComputePlans(store: nil)
        let first = UUID(), second = UUID()
        #expect(plans.opens(over: nil))
        plans.sheetOpened(first)
        #expect(!plans.opens(over: nil) && plans.opens(over: first))
        plans.sheetOpened(second)
        plans.sheetOpened(first)
        #expect(plans.opens(over: second) && !plans.opens(over: first))
        plans.sheetClosed(second)
        plans.sheetClosed(first)
        #expect(plans.opens(over: nil))
    }

    // MARK: the widgets' bar

    private final class Kept {
        var snapshot: WidgetComputeSnapshot?
        var reloads = 0

        @MainActor
        func widget() -> ComputeBarWidget {
            ComputeBarWidget(
                load: { self.snapshot },
                save: { self.snapshot = $0; return true },
                reload: { self.reloads += 1 }
            )
        }
    }

    @Test func aWidgetHasTheBarAsTheAppDrawsIt() throws {
        let kept = Kept()
        let widget = kept.widget()
        widget.write(Self.content())
        let snapshot = try #require(kept.snapshot)
        #expect(snapshot.name == ComputeBarWords.name)
        #expect(snapshot.amount == Self.money(12_400_000_000))
        #expect(snapshot.label == ComputeBarWords.label(Self.content()))
        #expect(!snapshot.isBelowZero)
        #expect([snapshot.usedPoints, snapshot.setAsidePoints, snapshot.availablePoints] == [1564, 2180, 6256])
        // it is written once
        widget.write(Self.content())
        #expect(kept.reloads == 1)
        // and stays through a read that isn't answered
        widget.write(Self.loading)
        widget.write(Self.failed)
        #expect(kept.snapshot == snapshot && kept.reloads == 1)
        widget.write(Self.belowZero)
        #expect(kept.snapshot?.isBelowZero == true)
    }

    @Test func aWidgetHasNoBarWhereTheAppHasNone() {
        let kept = Kept()
        let widget = kept.widget()
        widget.write(Self.content())
        var hidden = Self.content()
        hidden.isShown = false
        widget.write(hidden)
        #expect(kept.snapshot == nil && kept.reloads == 2)
        widget.write(hidden)
        #expect(kept.reloads == 2)
    }

    @Test func theNextPersonsWidgetHasNothingOfTheLast() {
        let kept = Kept()
        let bar = ComputeBar(widget: kept.widget(), defaults: Self.defaults())
        kept.widget().write(Self.content())
        // the app starts before it has read who is signed in
        bar.follow(nil, id: nil, person: "")
        bar.follow(nil, id: nil, person: "one")
        #expect(kept.snapshot != nil)
        bar.follow(nil, id: nil, person: "two")
        #expect(kept.snapshot == nil)
        kept.widget().write(Self.content())
        bar.follow(nil, id: nil, person: "")
        #expect(kept.snapshot == nil)
    }

    // MARK: what a widget draws

    private static func stored(_ used: Int64, _ setAside: Int64, _ available: Int64) -> WidgetComputeSnapshot {
        WidgetComputeSnapshot(
            name: "Compute balance", amount: "$12.40", label: "all three", isBelowZero: false, usedPoints: used,
            setAsidePoints: setAside, availablePoints: available
        )
    }

    @Test func aWidgetDrawsThePartsThatHaveAWidth() {
        #expect(Self.stored(1564, 2180, 6256).parts.map(\.id) == [.used, .setAside, .available])
        #expect(Self.stored(10_000, 0, 0).parts.map(\.points) == [WidgetComputeSnapshot.allPoints])
        #expect(Self.stored(0, 0, 0).parts.isEmpty)
    }

    @Test func theGalleryShowsABarOnlyToWhomTheAppDoes() throws {
        #expect(WidgetSnapshotSample.compute(like: nil) == nil)
        let mine = Self.stored(1564, 2180, 6256)
        #expect(WidgetSnapshotSample.compute(like: mine) == mine)
        // an empty bar shows nobody what it is for
        let sample = try #require(WidgetSnapshotSample.compute(like: Self.stored(0, 0, 0)))
        #expect(sample.parts.map(\.points).reduce(0, +) == WidgetComputeSnapshot.allPoints)
    }

    @Test func aStoredBarReadsAsItWasWritten() throws {
        let snapshot = Self.stored(1564, 2180, 6256)
        let data = try WidgetSnapshotStore.encoder.encode(snapshot)
        #expect(try WidgetSnapshotStore.decoder.decode(WidgetComputeSnapshot.self, from: data) == snapshot)
    }
}
