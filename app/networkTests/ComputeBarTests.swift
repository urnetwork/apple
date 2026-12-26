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

    /// With `used` of 10 GB of included storage before the money.
    private static func stored(
        _ used: Int64, points: (Int64, Int64), money: (Int64, Int64, Int64) = (1251, 1744, 5005),
        available: Int64 = 12_400_000_000
    ) -> ComputeBarScreen {
        var screen = content(available: available, points: money)
        screen.hasStorage = true
        screen.storageUsedByteCount = used
        screen.storageIncludedByteCount = 10_000_000_000
        screen.storageUsedPoints = points.0
        screen.storageLeftPoints = points.1
        return screen
    }

    private static let storageUnused = stored(0, points: (0, 2000))
    private static let storageUsed = stored(3_200_000_000, points: (640, 1360))
    private static let storageFull = stored(10_000_000_000, points: (2000, 0))
    private static let storageOver = stored(12_500_000_000, points: (2000, 0))
    /// no money at all: the storage is the whole bar
    private static let storageAlone: ComputeBarScreen = {
        var screen = stored(3_200_000_000, points: (3200, 6800), money: (0, 0, 0), available: 0)
        screen.usedNanoUsd = 0
        screen.setAsideNanoUsd = 0
        return screen
    }()

    private static let loading = ComputeBarScreen(version: 1)
    /// what the controller says while it is off, too
    private static let unavailable = ComputeBarScreen(
        version: 1, isShown: false, shown: KitShown(body: .unavailable)
    )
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

    @Test func theIncludedStorageIsSaidFirstAndNeverInDollars() {
        for screen in [Self.storageUnused, Self.storageUsed, Self.storageFull, Self.storageOver, Self.storageAlone] {
            let used = sidecarSize(screen.storageUsedByteCount), included = sidecarSize(10_000_000_000)
            #expect(ComputeBarWords.storage(screen) == sidecarText("compute_storage_used_of", used, included))
            #expect(ComputeBarWords.label(screen) == sidecarText(
                "compute_bar_label_storage", used, included, Self.money(screen.usedNanoUsd),
                Self.money(screen.setAsideNanoUsd), Self.money(screen.availableNanoUsd)
            ))
            // the amount stays the balance's
            #expect(ComputeBarWords.amount(screen) == Self.money(screen.availableNanoUsd))
        }
        #expect(ComputeBarWords.amount(Self.storageAlone) == Self.money(0))
        // none is included, or it isn't known: no size at all
        var waiting = Self.loading
        waiting.hasStorage = true
        for screen in [Self.content(), Self.empty, waiting] {
            #expect(ComputeBarWords.storage(screen) == nil)
        }
        #expect(ComputeBarWords.label(waiting) == ComputeBarWords.name)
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

    // MARK: only while the shell is open

    @Test func thereIsNoBarBeforeTheShellIsOpen() {
        let kept = Kept()
        let bar = ComputeBar(widget: kept.widget(), defaults: Self.defaults())
        bar.follow(nil, id: nil, person: "one")
        kept.widget().write(Self.content())
        // the app has just started: there is no answer yet, and the widgets stay
        #expect(!bar.isOn && !bar.drawn.isShown)
        bar.setOn(false, isKnown: false)
        bar.take(Self.unavailable)
        #expect(!bar.drawn.isShown && kept.snapshot != nil)
        // closed, or a preview: not open either
        bar.setOn(false, isKnown: true)
        #expect(!bar.drawn.isShown && kept.snapshot == nil)
        #expect(height(bar.drawn) < height(Self.loading))
        // nothing is written of it while it is off
        bar.take(Self.content())
        #expect(!bar.drawn.isShown && kept.snapshot == nil)
    }

    @Test func theBarComesAndGoesWithTheShell() {
        let kept = Kept()
        let defaults = Self.defaults()
        let bar = ComputeBar(widget: kept.widget(), defaults: defaults)
        bar.follow(nil, id: nil, person: "one")
        bar.setOn(false, isKnown: true)
        bar.take(Self.unavailable)
        bar.setOn(true, isKnown: true)
        #expect(bar.drawn.isShown && bar.drawn.isLoading)
        bar.take(Self.loading)
        #expect(bar.drawn.isShown && bar.drawn.isLoading)
        bar.take(Self.storageUsed)
        #expect(bar.drawn == Self.storageUsed && kept.snapshot != nil)
        // off while it is drawn: at once, with no room and nothing kept
        bar.setOn(false, isKnown: true)
        #expect(!bar.drawn.isShown && kept.snapshot == nil)
        bar.take(Self.unavailable)
        // and on again, as for the first time
        bar.setOn(true, isKnown: true)
        #expect(bar.drawn.isShown && bar.drawn.isLoading && !bar.drawn.hasStorage)
        bar.take(Self.loading)
        #expect(bar.drawn.isShown && !bar.drawn.hasStorage)
    }

    @Test func aControllerThatHasJustOpenedAnswersNothingYet() {
        let kept = Kept()
        let bar = ComputeBar(widget: kept.widget(), defaults: Self.defaults())
        bar.follow(nil, id: nil, person: "one")
        bar.setOn(true, isKnown: true)
        bar.take(Self.unavailable)
        bar.take(Self.storageUsed)
        // the next one of the same person, which starts off
        bar.take(nil)
        bar.take(Self.unavailable)
        #expect(bar.drawn.isShown && bar.drawn.isLoading && bar.drawn.hasStorage)
        #expect(kept.snapshot != nil && kept.reloads == 1)
        // what it says next counts
        bar.take(Self.unavailable)
        #expect(!bar.drawn.isShown && kept.snapshot == nil)
    }

    @Test func thePageGoesWithTheBar() {
        let account = AccountNavStackView.ViewModel()
        account.land([.widgets, .sidecar(.computeBalance(.home)), .sidecar(.computeBalance(.credits))])
        account.leaveComputeBalance()
        #expect(account.navigationPath == [.widgets])
        account.land([.sidecar(.computeBalance(.home)), .sidecar(.storage(.home))])
        account.leaveComputeBalance()
        #expect(account.navigationPath.isEmpty)
        account.land([.settings])
        account.leaveComputeBalance()
        #expect(account.navigationPath == [.settings])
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
        // nor with included storage, whose room was there before
        var waiting = Self.loading
        waiting.hasStorage = true
        let withStorage = height(waiting, scheme: scheme)
        for screen in [Self.storageUnused, Self.storageUsed, Self.storageFull, Self.storageOver, Self.storageAlone] {
            #expect(abs(height(screen, scheme: scheme) - withStorage) < 1)
        }
        // in one line where that fits
        #expect(abs(height(Self.storageUsed, scheme: scheme, width: 900) - height(Self.content(), scheme: scheme, width: 900)) < 1)
    }

    @Test func theLargestAmountAndTheLargestTextFit() {
        for size in [DynamicTypeSize.xSmall, .large, .accessibility1, .accessibility5] {
            for screen in [Self.loading, Self.largest, Self.belowZero, Self.storageOver] {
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
        bar.setOn(true, isKnown: true)
        #expect(bar.drawn.isShown && bar.settled(Self.loading).isShown)
        let hidden = Self.unavailable
        #expect(!bar.settled(hidden).isShown)
        #expect(!bar.settled(Self.loading).isShown && !bar.settled(Self.failed).isShown)
        // after a restart too
        let next = ComputeBar(widget: Kept().widget(), defaults: defaults)
        next.follow(nil, id: nil, person: "one")
        next.setOn(true, isKnown: true)
        #expect(!next.drawn.isShown)
        // until the answer is another
        #expect(next.settled(Self.empty).isShown && next.settled(Self.loading).isShown)
        // and it is one person's
        #expect(!next.settled(hidden).isShown)
        next.follow(nil, id: nil, person: "two")
        #expect(next.drawn.isShown)
    }

    @Test func theRoomOfTheIncludedStorageIsThereWhileItIsAskedAgain() {
        let defaults = Self.defaults()
        let bar = ComputeBar(widget: Kept().widget(), defaults: defaults)
        bar.follow(nil, id: nil, person: "one")
        bar.setOn(true, isKnown: true)
        #expect(!bar.drawn.hasStorage && !bar.settled(Self.loading).hasStorage)
        #expect(bar.settled(Self.storageUsed) == Self.storageUsed)
        #expect(bar.drawn.hasStorage && bar.settled(Self.failed).hasStorage)
        // after a restart too
        let next = ComputeBar(widget: Kept().widget(), defaults: defaults)
        next.follow(nil, id: nil, person: "one")
        next.setOn(true, isKnown: true)
        #expect(next.drawn.hasStorage && next.settled(Self.loading).hasStorage)
        // the plan ended
        #expect(!next.settled(Self.content()).hasStorage && !next.settled(Self.loading).hasStorage)
        // and it is one person's
        #expect(next.settled(Self.storageUsed).hasStorage)
        next.follow(nil, id: nil, person: "two")
        #expect(!next.drawn.hasStorage)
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
        // in Account, where a device without a sidecar can set one up
        #expect(!ComputeBalanceSheet.isHere(.storage(.home)))
    }

    @Test func aWidgetsTapWaitsForTheShell() throws {
        let destination = try #require(WidgetDestination(url: WidgetDestination.compute.url))
        #expect(destination == .compute)
        let router = DeepLinkRouter()
        router.open(destination)
        // the connect view would take it
        #expect(router.pending == nil)
        #expect(router.pendingComputeBalance)
        // signed out, or just started: it isn't known whether the page is there
        #expect(SidecarShell().hasComputeBalance() == nil)
        #expect(router.consumeComputeBalance())
        #expect(!router.consumeComputeBalance())
        // where it leads is the shell's to say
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
        #expect(snapshot.storageUsedPoints == 0 && snapshot.storageLeftPoints == 0)
        // it is written once
        widget.write(Self.content())
        #expect(kept.reloads == 1)
        // and stays through a read that isn't answered
        widget.write(Self.loading)
        widget.write(Self.failed)
        #expect(kept.snapshot == snapshot && kept.reloads == 1)
        widget.write(Self.belowZero)
        #expect(kept.snapshot?.isBelowZero == true)
        widget.write(Self.storageUsed)
        #expect(kept.snapshot?.label == ComputeBarWords.label(Self.storageUsed))
        #expect(kept.snapshot?.parts.map(\.points) == [640, 1360, 1251, 1744, 5005])
    }

    @Test func aWidgetHasNoBarWhereTheAppHasNone() {
        let kept = Kept()
        let widget = kept.widget()
        widget.write(Self.content())
        let hidden = ComputeBarScreen(version: 2, isShown: false, shown: KitShown(body: .notAllowed))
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

    private static func written(
        _ used: Int64, _ setAside: Int64, _ available: Int64, storage: (Int64, Int64) = (0, 0)
    ) -> WidgetComputeSnapshot {
        WidgetComputeSnapshot(
            name: "Compute balance", amount: "$12.40", label: "all three", isBelowZero: false,
            storageUsedPoints: storage.0, storageLeftPoints: storage.1, usedPoints: used, setAsidePoints: setAside,
            availablePoints: available
        )
    }

    @Test func aWidgetDrawsThePartsThatHaveAWidth() {
        #expect(Self.written(1564, 2180, 6256).parts.map(\.id) == [.used, .setAside, .available])
        #expect(Self.written(10_000, 0, 0).parts.map(\.points) == [WidgetComputeSnapshot.allPoints])
        // the included storage first
        #expect(Self.written(1251, 1744, 5005, storage: (640, 1360)).parts.map(\.id)
            == [.storage, .storageLeft, .used, .setAside, .available])
        #expect(Self.written(0, 0, 0, storage: (10_000, 0)).parts.map(\.id) == [.storage])
        #expect(Self.written(0, 0, 0).parts.isEmpty)
    }

    @Test func theGalleryShowsABarOnlyToWhomTheAppDoes() throws {
        #expect(WidgetSnapshotSample.compute(like: nil) == nil)
        let mine = Self.written(1564, 2180, 6256)
        #expect(WidgetSnapshotSample.compute(like: mine) == mine)
        // an empty bar shows nobody what it is for
        let sample = try #require(WidgetSnapshotSample.compute(like: Self.written(0, 0, 0)))
        #expect(sample.parts.map(\.points).reduce(0, +) == WidgetComputeSnapshot.allPoints)
    }

    @Test func aStoredBarReadsAsItWasWritten() throws {
        let snapshot = Self.written(1564, 2180, 6256)
        let data = try WidgetSnapshotStore.encoder.encode(snapshot)
        #expect(try WidgetSnapshotStore.decoder.decode(WidgetComputeSnapshot.self, from: data) == snapshot)
    }
}
