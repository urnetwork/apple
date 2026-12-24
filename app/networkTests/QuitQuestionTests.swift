//
//  QuitQuestionTests.swift
//  networkTests
//

#if os(macOS)

import AppKit
import Testing
@testable import URnetwork

/// The Mac app asks before it quits only while an enclave would be lost, and
/// once for each quit (owner decision 1260).
@MainActor
struct QuitQuestionTests {

    /// Stands in for the alert and for AppKit's quit, which asks mayTerminate.
    @MainActor
    private final class Quit {
        var losesEnclave = false
        var answer = false
        var askCount = 0
        var quitCount = 0
        lazy var question: QuitQuestion = {
            let question = QuitQuestion(
                ask: { [unowned self] in
                    askCount += 1
                    return answer
                },
                terminate: { [unowned self] in terminate() }
            )
            question.losesEnclave = { [unowned self] in losesEnclave }
            return question
        }()

        func terminate() {
            if question.mayTerminate() {
                quitCount += 1
            }
        }
    }

    @Test func nothingIsAskedWhereNothingIsLost() {
        let quit = Quit()
        #expect(quit.question.isAllowed())
        quit.terminate()
        #expect(quit.quitCount == 1)
        #expect(quit.askCount == 0)
    }

    @Test func keepOpenKeepsTheAppOpen() {
        let quit = Quit()
        quit.losesEnclave = true
        quit.terminate()
        #expect(quit.askCount == 1)
        #expect(quit.quitCount == 0)
        #expect(!quit.question.isAllowed())
    }

    /// The menu's Quit asks before it disconnects, and AppKit's own question
    /// that follows is the same quit.
    @Test func oneQuitAsksOnce() {
        let quit = Quit()
        quit.losesEnclave = true
        quit.answer = true
        #expect(quit.question.isAllowed())
        quit.question.quit()
        #expect(quit.askCount == 1)
        #expect(quit.quitCount == 1)
        // another quit is asked about again
        quit.terminate()
        #expect(quit.askCount == 2)
    }

    /// Return keeps the app open, and the alert says what is lost.
    @Test func theAlertNamesBoth() {
        let alert = QuitQuestion.makeAlert()
        #expect(alert.messageText == sidecarText("quit_enclave_title"))
        #expect(alert.informativeText == sidecarText("quit_enclave_line"))
        #expect(alert.buttons.map(\.title) == [sidecarText("quit_keep_open"), sidecarText("quit_anyway")])
        #expect(alert.buttons.first?.keyEquivalent == "\r")
        #expect(alert.buttons.last?.hasDestructiveAction == true)
    }
}

#endif
