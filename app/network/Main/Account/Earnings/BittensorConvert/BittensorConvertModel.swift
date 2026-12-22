//
//  BittensorConvertModel.swift
//  URnetwork
//
//  One conversion screen's state: the sdk's newest snapshot on the main actor,
//  and the amount field. The field belongs to the user: the sdk's text replaces
//  what they typed only when the sdk says it set the field (AmountGeneration),
//  as Max and a fresh form do, never as an echo of an edit.
//

import Foundation
import URnetworkSdk

@MainActor
final class BittensorConvertModel: ObservableObject {

    @Published private(set) var info: BittensorConvertInfo
    /// what the field shows
    @Published private(set) var amount: String

    private let convert: BittensorConverting
    private var amountGeneration: Int64
    private var closed = false

    init(convert: BittensorConverting) {
        self.convert = convert
        let info = convert.info
        self.info = info
        amount = info.amountText
        amountGeneration = info.amountGeneration
        // the hop reads the newest snapshot, so a late one replaces no newer
        convert.onChange { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.update()
                }
            }
        }
        update()
    }

    private func update() {
        guard !closed else {
            return
        }
        let next = convert.info
        if next.amountGeneration != amountGeneration {
            amountGeneration = next.amountGeneration
            amount = next.amountText
        }
        if next != info {
            info = next
        }
    }

    /// The user's edit of the field, as typed.
    func edit(_ text: String) {
        guard text != amount else {
            return
        }
        amount = text
        convert.setAmount(text)
    }

    func useMax() {
        convert.useMax()
    }

    /// The one confirm. The sdk takes one per form and sends once.
    func confirm() {
        convert.confirm()
    }

    func startOver() {
        convert.startOver()
    }

    func checkNow() {
        convert.checkNow()
    }

    /// The screen is gone. What was sent goes on.
    func close() {
        guard !closed else {
            return
        }
        closed = true
        convert.close()
    }
}
