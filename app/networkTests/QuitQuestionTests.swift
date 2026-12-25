//
//  QuitQuestionTests.swift
//  networkTests
//

#if os(macOS)

import AppKit
import Testing
@testable import URnetwork

/// The Mac app asks before it quits only while an enclave would be lost or a
/// mail would wait, and once for each quit (owner decisions 1260 and 1319).
@MainActor
struct QuitQuestionTests {

    /// Stands in for the alert and for AppKit's quit, which asks mayTerminate.
    @MainActor
    private final class Quit {
        var cost = QuitCost()
        var asked: [QuitCost] = []
        var answer = false
        var askCount: Int { asked.count }
        var quitCount = 0
        lazy var question: QuitQuestion = {
            let question = QuitQuestion(
                ask: { [unowned self] in
                    asked.append($0)
                    return answer
                },
                terminate: { [unowned self] in terminate() }
            )
            question.cost = { [unowned self] in cost }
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
        quit.cost.losesEnclave = true
        quit.terminate()
        #expect(quit.askCount == 1)
        #expect(quit.quitCount == 0)
        #expect(!quit.question.isAllowed())
    }

    /// The menu's Quit asks before it disconnects, and AppKit's own question
    /// that follows is the same quit.
    @Test func oneQuitAsksOnce() {
        let quit = Quit()
        quit.cost.losesEnclave = true
        quit.answer = true
        #expect(quit.question.isAllowed())
        quit.question.quit()
        #expect(quit.askCount == 1)
        #expect(quit.quitCount == 1)
        // another quit is asked about again
        quit.terminate()
        #expect(quit.askCount == 2)
    }

    /// A mail that is being sent is asked about too, and the question is about
    /// what a quit costs at that moment.
    @Test func aMailThatIsBeingSentIsAskedAbout() {
        let quit = Quit()
        quit.cost.stopsMail = true
        quit.terminate()
        #expect(quit.quitCount == 0)
        quit.cost.losesEnclave = true
        quit.terminate()
        #expect(quit.asked == [
            QuitCost(losesEnclave: false, stopsMail: true), QuitCost(losesEnclave: true, stopsMail: true),
        ])
        quit.cost = QuitCost()
        quit.terminate()
        #expect(quit.askCount == 2)
        #expect(quit.quitCount == 1)
    }

    /// Return keeps the app open, and the alert says what a quit costs, the
    /// enclave first.
    @Test func theAlertSaysWhatAQuitCosts() {
        let enclave = sidecarText("quit_enclave_line")
        let mail = sidecarText("quit_mail_line")
        for (cost, title, text) in [
            (QuitCost(losesEnclave: true), sidecarText("quit_enclave_title"), enclave),
            (QuitCost(stopsMail: true), sidecarText("quit_mail_title"), mail),
            (QuitCost(losesEnclave: true, stopsMail: true), sidecarText("quit_enclave_title"), enclave + "\n\n" + mail),
        ] {
            let alert = QuitQuestion.makeAlert(cost)
            #expect(alert.messageText == title)
            #expect(alert.informativeText == text)
            #expect(alert.buttons.map(\.title) == [sidecarText("quit_keep_open"), sidecarText("quit_anyway")])
            #expect(alert.buttons.first?.keyEquivalent == "\r")
            #expect(alert.buttons.last?.hasDestructiveAction == true)
        }
    }
}

#endif
