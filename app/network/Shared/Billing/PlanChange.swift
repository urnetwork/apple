//
//  PlanChange.swift
//  URnetwork
//
//  The change of a monthly card plan to yearly (owner, 2026-12-22: the
//  customer pays the difference now), as plain values with their words, and
//  the sdk's controller of it. The sdk decides all of it
//  (PlanChangeViewController): the amounts are the server's, what was shown is
//  what is charged, and after a failure it says whether money moved.
//
//  Only the direct-download build opens it (ChangeToYearlySheet). A plan the
//  App Store bills is changed by the App Store, which shows its own amounts.
//

import Foundation
import URnetworkSdk

/// An amount of the server's: millionths of `currency`'s unit (ISO 4217).
struct PlanChangeAmount: Equatable {
    var amountMicros: Int64
    var currency: String

    init(amountMicros: Int64, currency: String) {
        self.amountMicros = amountMicros
        self.currency = currency
    }

    init?(_ price: SdkSubscriptionPrice?) {
        guard let price else {
            return nil
        }
        self.init(amountMicros: price.amountMicros, currency: price.currency)
    }
}

/// What the sheet shows (the sdk's PlanChangeState).
struct PlanChangeState: Equatable {
    /// SdkPlanChangePhase*
    var phase: String
    /// What is paid today; nil before the amounts are read.
    var amountDue: PlanChangeAmount? = nil
    /// What was taken off for the unused days of the month; nil for no line.
    var credit: PlanChangeAmount? = nil
    /// When the year ends and renews, unix milliseconds.
    var endTimeMillis: Int64 = 0
    /// What is charged then.
    var renewPrice: PlanChangeAmount? = nil
    /// The page of the bank's confirmation.
    var confirmUrl: String = ""
    /// What happened to the last try, a localizations key; "" for nothing.
    var messageKey: String = ""
}

extension PlanChangeState {

    init(_ state: SdkPlanChangeState?) {
        self.init(
            phase: state?.phase ?? SdkPlanChangePhaseLoading,
            amountDue: PlanChangeAmount(state?.amountDue),
            credit: PlanChangeAmount(state?.credit),
            endTimeMillis: state?.endTimeMillis ?? 0,
            renewPrice: PlanChangeAmount(state?.renewPrice),
            confirmUrl: state?.confirmUrl ?? "",
            messageKey: state?.messageKey ?? ""
        )
    }

    /// No device to read with: nothing could be read, and nothing was charged.
    static let noDevice = PlanChangeState(phase: SdkPlanChangePhaseLoadFailed, messageKey: SdkPaymentFailedMessageNotStarted)

    var isLoading: Bool {
        phase == SdkPlanChangePhaseLoading || phase == SdkPlanChangePhaseNone
    }

    /// The button can be tapped: it pays, or opens the bank's page again.
    var canPay: Bool {
        phase == SdkPlanChangePhaseReady || phase == SdkPlanChangePhaseConfirm
    }

    /// How the sheet closes by itself in this phase; nil to stay.
    var exit: PlanChangeExit? {
        switch phase {
        case SdkPlanChangePhaseChanged:
            return .changed
        case SdkPlanChangePhasePastDue:
            // the payment failed notice has the ways to pay
            return .closed
        case SdkPlanChangePhaseUnavailable:
            // no monthly card plan to change any more
            return .plans
        default:
            return nil
        }
    }

    /// The bank's page, while it asks for a confirmation.
    var confirmLink: URL? {
        phase == SdkPlanChangePhaseConfirm ? URL(string: confirmUrl) : nil
    }
}

/// How the change to yearly ended.
enum PlanChangeExit: Equatable {
    /// nothing to follow
    case closed
    /// the plan is yearly
    case changed
    /// the plans are where to buy
    case plans
}

/// The words of the sheet.
enum PlanChangeText {

    /// The lines about the money, in their order: today, what was taken off,
    /// and the year's end with its price.
    static func lines(_ state: PlanChangeState, locale: Locale = .current, timeZone: TimeZone = .current) -> [String] {
        var lines: [String] = []
        if let amountDue = state.amountDue {
            let amount = price(amountDue, locale)
            lines.append(String(localized: "To pay today: \(amount)"))
        }
        if let credit = state.credit {
            let amount = price(credit, locale)
            lines.append(String(localized: "We took off \(amount) for the unused days of your month."))
        }
        if let renewPrice = state.renewPrice, 0 < state.endTimeMillis {
            let date = SubscriptionStateText.date(state.endTimeMillis, locale: locale, timeZone: timeZone)
            let amount = price(renewPrice, locale)
            lines.append(String(localized: "Your year ends on \(date), then renews at \(amount) a year."))
        }
        return lines
    }

    /// The button, with the amount it charges; nil while there is none.
    static func pay(_ state: PlanChangeState, locale: Locale = .current) -> String? {
        guard let amountDue = state.amountDue else {
            return nil
        }
        let amount = price(amountDue, locale)
        return String(localized: "Pay \(amount)")
    }

    /// What happened to the last try, or what the bank asks for; nil for
    /// nothing to say.
    static func message(_ state: PlanChangeState) -> String? {
        if state.phase == SdkPlanChangePhaseConfirm {
            return String(localized: "Your bank wants to confirm this payment. Finish it in the browser, then come back here.")
        }
        switch state.messageKey {
        case SdkPaymentFailedMessageNotCharged:
            return CheckoutRefusal.notChargedLine
        case SdkPaymentFailedMessageOutcomeUnknown:
            return CheckoutRefusal.outcomeUnknownLine
        case SdkPaymentFailedMessageNotStarted:
            return CheckoutRefusal.startUnknownLine
        default:
            return nil
        }
    }

    private static func price(_ amount: PlanChangeAmount, _ locale: Locale) -> String {
        SubscriptionStateText.price(amountMicros: amount.amountMicros, currency: amount.currency, locale: locale)
    }
}

/// The sdk's PlanChangeViewController for one visit of the sheet: opened with
/// it, closed with this object. A payment that was sent is not taken back when
/// the sheet closes; the balance is read again then. Its listener fires on a
/// Go thread, and changes are hopped to the main actor in order.
@MainActor
final class PlanChangeStore: ObservableObject {

    @Published private(set) var state: PlanChangeState

    private let controller: SdkPlanChangeViewController?
    /// The device that opened the controller, which closes it.
    private let device: SdkDeviceRemote?
    private var listenerSub: SdkSubProtocol?

    init(device: SdkDeviceRemote?) {
        self.device = device
        controller = device?.openPlanChangeViewController()
        state = controller == nil ? .noDevice : PlanChangeState(phase: SdkPlanChangePhaseLoading)
        listenerSub = controller?.add(PlanChangeListener { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.changed()
                }
            }
        })
        controller?.open()
    }

    private func changed() {
        let next = PlanChangeState(controller?.getState())
        if next != state { state = next }
    }

    /// Reads what is to pay today, again after a failed read.
    func open() {
        controller?.open()
    }

    /// Charges the amount shown, once however often it is tapped.
    func pay() {
        controller?.pay()
    }

    deinit {
        listenerSub?.close()
        if let controller {
            // the manager's CloseViewController: Close, and forget it
            device?.close(controller)
        }
    }
}

private final class PlanChangeListener: NSObject, SdkPlanChangeListenerProtocol {
    private let callback: () -> Void

    init(_ callback: @escaping () -> Void) {
        self.callback = callback
    }

    func planChangeChanged() {
        callback()
    }
}
