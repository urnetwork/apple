//
//  KitOnChangeTests.swift
//  networkTests
//

#if os(iOS)
import SwiftUI
import Testing
import UIKit
@testable import URnetwork

/**
 * What a page does once its screen changed reads the screen that has the
 * change: with the one from before it, what is done is never seen as done.
 */
@MainActor
struct KitOnChangeTests {

    private final class Model: ObservableObject {
        @Published var screen = "sending"
    }

    private struct Page: View {
        let screen: String
        let told: (String) -> Void

        var body: some View {
            Color.clear
                .kitOnChange(of: screen) { _ in told(screen) }
        }
    }

    private struct Root: View {
        @ObservedObject var model: Model
        let told: (String) -> Void

        var body: some View {
            Page(screen: model.screen, told: told)
        }
    }

    @Test func anActionReadsTheScreenThatHasTheChange() async throws {
        let model = Model()
        var told: [String] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        window.rootViewController = UIHostingController(rootView: Root(model: model) { told.append($0) })
        window.isHidden = false
        window.layoutIfNeeded()
        // nothing changed yet
        #expect(told.isEmpty)

        model.screen = "done"
        for _ in 0..<100 where told.isEmpty {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(told == ["done"])
        window.isHidden = true
    }

    @Test func theLastActionIsTheOneThatRuns() {
        let latest = KitLatestAction<Int>()
        var told: [String] = []
        // before the first body there is none
        latest.run(0)
        latest.take { told.append("before \($0)") }
        latest.take { told.append("after \($0)") }
        latest.run(1)
        #expect(told == ["after 1"])
    }
}
#endif
