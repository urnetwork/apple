//
//  ComposeTexts.swift
//  URnetwork
//
//  What the fields of a message show, ahead of the controller while the person
//  types. Never saved with the screen: the Outbox has it.
//

import Foundation

/// One field's text. Each edit has a number, and a text the controller gives
/// counts only where it answers the last of them.
struct ComposeText {
    private(set) var value = ""
    private var number: Int64 = 0
    private var takenCount = 0

    /// Takes what the person typed; the edit's number, nil where nothing
    /// changed.
    mutating func type(_ next: String) -> Int64? {
        guard next != value else { return nil }
        value = next
        number += 1
        return number
    }

    mutating func take(_ fill: ComposeFill) {
        guard fill.count != takenCount else { return }
        takenCount = fill.count
        guard number <= fill.number else { return }
        number = fill.number
        value = fill.text
    }
}

@MainActor
final class ComposeTexts: ObservableObject {
    @Published var to = ComposeText()
    @Published var cc = ComposeText()
    @Published var bcc = ComposeText()
    @Published var subject = ComposeText()
    @Published var text = ComposeText()

    private var controller: ObjectIdentifier?

    /// Takes what a controller gave. Another one starts from its own.
    func take(_ screen: ComposeScreen, from controller: ComposeController) {
        if self.controller != ObjectIdentifier(controller) {
            self.controller = ObjectIdentifier(controller)
            (to, cc, bcc, subject, text) = (.init(), .init(), .init(), .init(), .init())
        }
        to.take(screen.to.typed)
        cc.take(screen.cc.typed)
        bcc.take(screen.bcc.typed)
        subject.take(screen.subject)
        text.take(screen.text)
    }
}
