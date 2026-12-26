//
//  ComputeBarPlacesTests.swift
//  networkTests
//
//  The compute balance bar stands under every transfer balance bar of the app
//  and the widgets, and a tap on it from each opens the compute balance's page
//  and comes back to it. The users of the transfer bar are listed here: a new
//  one without the other bar fails.
//
//  Reads the Swift sources, and what the widgets draw; no device.
//

import Foundation
import Testing
@testable import URnetwork

struct ComputeBarPlacesTests {

    // …/apple/app/networkTests/ComputeBarPlacesTests.swift -> …/apple/app
    private static let appRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: appRoot.appendingPathComponent(path), encoding: .utf8)
    }

    /// The Swift files of the app and the widgets that have `text` in their
    /// code, comments aside.
    private static func files(with text: String) throws -> Set<String> {
        var found: Set<String> = []
        for folder in ["network", "widgets"] {
            let root = appRoot.appendingPathComponent(folder)
            let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
                if lines.contains(where: { line in
                    let code = line.trimmingCharacters(in: .whitespaces)
                    return !code.hasPrefix("//") && !code.hasPrefix("*")
                        && code.range(of: "(?<![A-Za-z])" + NSRegularExpression.escapedPattern(for: text),
                                      options: .regularExpression) != nil
                }) {
                    found.insert(String(file.path.dropFirst(appRoot.path.count + 1)))
                }
            }
        }
        return found
    }

    /// A new page with the transfer bar has the compute bar by itself, and
    /// says here where its tap leads.
    @Test func everyTransferBarOfTheAppHasTheComputeBarUnderIt() throws {
        let users = [
            // in Account's own stack
            "network/Main/Account/AccountRootView.swift": "openCompute: { navigate(.sidecar(.computeBalance(.home))) }",
            // over Connect, and over the introduction's step
            "network/Main/Connect/ConnectActions/ConnectActions.swift": "openCompute: openCompute",
            "network/Shared/Views/Introduction/IntroductionUsageBar.swift": "openCompute: openCompute",
        ]
        let bar = "network/Shared/Views/UsageBar.swift"
        #expect(try Self.files(with: "UsageBar(") == Set(users.keys).union([bar]))
        for (path, tap) in users {
            #expect(try Self.source(path).contains(tap), "\(path)")
        }
        let source = try Self.source(bar)
        let transfer = try #require(source.range(of: #"Text("Daily Data Balance:")"#))
        let compute = try #require(source.range(of: "ComputeBarView("))
        let referrals = try #require(source.range(of: "if showReferrals {"))
        #expect(transfer.upperBound < compute.lowerBound && compute.upperBound < referrals.lowerBound)
        // and nobody draws the one without the other
        #expect(try Self.files(with: "ComputeBarView(") == [bar])
    }

    @Test func everyTransferBarOfTheWidgetsHasTheComputeBarUnderIt() throws {
        let drawing = "network/Shared/Widgets/BalanceBarView.swift"
        let preview = "network/Shared/Views/Widgets/QuickConnectAndWidgetsView.swift"
        let dashboard = "widgets/Dashboard/DashboardView.swift"
        let overview = "widgets/Overview/OverviewWidget.swift"
        #expect(try Self.files(with: "BalanceBarView(") == [preview, dashboard])
        #expect(try Self.files(with: "BalanceBar(") == [drawing, overview])
        #expect(try Self.files(with: "WidgetComputeBarView(") == [preview, dashboard])
        #expect(try Self.files(with: "WidgetComputeBar(") == [drawing, overview])
        // a widget's tap is a link, the preview's a button
        for path in [dashboard, overview] {
            #expect(try Self.source(path).contains("Link(destination: WidgetDestination.compute.url)"), "\(path)")
        }
        #expect(try Self.source(preview).contains("Button(action: openCompute)"))
    }

    // MARK: the tap

    /// The page opens over the screen whose bar was tapped, so closing it is
    /// coming back.
    @Test func aTapOutsideOfAccountOpensThePageOverTheBar() throws {
        for path in [
            "network/Main/Connect/ConnectView-iOS.swift",
            "network/Main/Connect/ConnectView-macOS.swift",
            "network/Shared/Views/Introduction/IntroductionView.swift",
        ] {
            let source = try Self.source(path)
            #expect(source.contains("openCompute: { isPresentedComputeBalance = true }"), "\(path)")
            #expect(source.contains(".computeBalanceSheet(isPresented: $isPresentedComputeBalance"), "\(path)")
        }
        #expect(try Self.source("network/Main/Account/AccountNavStackView.swift")
            .contains("WidgetsView(openCompute: { viewModel.navigate(.sidecar(.computeBalance(.home))) })"))
    }

    // MARK: what a widget draws

    private static func snapshot(_ used: Int64, _ setAside: Int64, _ available: Int64) -> WidgetComputeSnapshot {
        WidgetComputeSnapshot(
            name: "Compute balance", amount: "$12.40", label: "all three", isBelowZero: false, usedPoints: used,
            setAsidePoints: setAside, availablePoints: available
        )
    }

    @Test func aWidgetDrawsThePartsThatHaveAWidth() {
        #expect(Self.snapshot(1564, 2180, 6256).parts.map(\.id) == [.used, .setAside, .available])
        #expect(Self.snapshot(10_000, 0, 0).parts.map(\.points) == [WidgetComputeSnapshot.allPoints])
        #expect(Self.snapshot(0, 0, 0).parts.isEmpty)
    }

    @Test func theGalleryShowsABarOnlyToWhomTheAppDoes() throws {
        #expect(WidgetSnapshotSample.compute(like: nil) == nil)
        let mine = Self.snapshot(1564, 2180, 6256)
        #expect(WidgetSnapshotSample.compute(like: mine) == mine)
        // an empty bar shows nobody what it is for
        let sample = try #require(WidgetSnapshotSample.compute(like: Self.snapshot(0, 0, 0)))
        #expect(sample.parts.map(\.points).reduce(0, +) == WidgetComputeSnapshot.allPoints)
    }

    @Test func aStoredBarReadsAsItWasWritten() throws {
        let snapshot = Self.snapshot(1564, 2180, 6256)
        let data = try WidgetSnapshotStore.encoder.encode(snapshot)
        #expect(try WidgetSnapshotStore.decoder.decode(WidgetComputeSnapshot.self, from: data) == snapshot)
    }

    @Test func aWidgetsLinkNamesThePage() {
        #expect(WidgetDestination(url: WidgetDestination.compute.url) == .compute)
    }
}
