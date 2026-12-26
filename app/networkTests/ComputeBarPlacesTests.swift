//
//  ComputeBarPlacesTests.swift
//  networkTests
//
//  The compute balance bar stands under every transfer balance bar of the app
//  and the widgets, and a tap on it from each opens the compute balance's page
//  and comes back to it. The users of the transfer bar are listed here: a new
//  one without the other bar fails.
//
//  Reads the Swift sources; no device.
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

    /// The code of the app's and the widgets' Swift files by path, comments
    /// aside, read once for all that is looked for.
    private static let code: [String: String] = {
        var code: [String: String] = [:]
        for folder in ["network", "widgets"] {
            guard let files = FileManager.default.enumerator(
                at: appRoot.appendingPathComponent(folder), includingPropertiesForKeys: nil
            ) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                let source = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                code[String(file.path.dropFirst(appRoot.path.count + 1))] = source.split(separator: "\n")
                    .filter { line in
                        let start = line.drop(while: \.isWhitespace)
                        return !start.hasPrefix("//") && !start.hasPrefix("*")
                    }
                    .joined(separator: "\n")
            }
        }
        return code
    }()

    /// The files that have `text` in their code, as a name of its own and not
    /// as the end of a longer one.
    private static func files(with text: String) throws -> Set<String> {
        try #require(!code.isEmpty, "the sources weren't found under \(appRoot.path)")
        return Set(code.filter { _, code in
            var rest = code[...]
            while let found = rest.range(of: text) {
                if found.lowerBound == code.startIndex || !code[code.index(before: found.lowerBound)].isLetter {
                    return true
                }
                rest = rest[found.upperBound...]
            }
            return false
        }.keys)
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
        // the page that a tap leads to begins with the bar's parts
        #expect(try Self.files(with: "ComputeBarParts(") == [
            "network/Main/Sidecar/ComputeBar/ComputeBarView.swift",
            "network/Main/Sidecar/ComputeBalance/ComputeBalanceView.swift",
        ])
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
        // Account would open behind the introduction, and behind nothing else
        #expect(try Self.files(with: "leaves: false") == ["network/Shared/Views/Introduction/IntroductionView.swift"])
        #expect(try Self.source("network/Main/Account/AccountNavStackView.swift")
            .contains("WidgetsView(openCompute: { viewModel.navigate(.sidecar(.computeBalance(.home))) })"))
    }

    @Test func aWidgetsLinkNamesThePage() {
        #expect(WidgetDestination(url: WidgetDestination.compute.url) == .compute)
    }
}
