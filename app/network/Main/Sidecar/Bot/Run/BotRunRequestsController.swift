//
//  BotRunRequestsController.swift
//  URnetwork
//
//  What a run waits for the person to say (DESIGN-UI T22, T23, T70) over the
//  sdk's SidecarRunRequestsViewController: a choice, a yes or no, a word, a
//  notice to read, a plan at its limit, and a delivery its reviewer refused.
//

import Foundation
import URnetworkSdk

struct BotRequestsScreen: SidecarScreenValue {
    struct Request: Identifiable {
        let id: String
        let version: Int64
        /// an SdkSidecarRunRequest* kind and an SdkSidecarRunPurpose*
        let kindId: String
        let purposeId: String
        /// its title, message and options are a tool's, a program's or a
        /// model's
        let isUntrusted: Bool
        let title: String
        let message: String
        let options: [Option]
        let placeholder: String
        let text: String
        /// the plan at its limit, and when that ends where the company said
        let plan: String
        let resetAt: Date?
        /// of a delivery review, nil where `message` has the whole of it
        let review: BotVerdict?
        let canAlwaysWait: Bool
        let isAlwaysWait: Bool
        let hasAlwaysWaitFailed: Bool
        /// nil until it is read, which `disclosureShown` tells of
        let disclosure: DisclosureText?
        let disclosureShown: KitShown
        let canAnswer: Bool
        let canCancel: Bool
        let isSending: Bool
        let failedReasonId: String
        /// of a run that a provider key stopped
        var keyStop: KeyStop?
        /// nobody can tell whether the call that failed was charged
        var maybeCharged = false
        /// when waiting for the plan asks its company again, and the company's
        /// page of what is left, "" for none
        var retryAt: Date?
        var usageUrl = ""
        /// whose plan it is, "" for none
        var planCompany = ""
        /// of the harness's own question, by their names: the model and who runs
        /// it, "" for none
        var model = ""
        var provider = ""
        /// why the call to the model failed, an SdkSidecarThreadFailed*
        var codeId = ""
        /// why it is asked, "tier" once its model's tier was switched off
        var reasonId = ""
        /// who can add credit where the person can't, "" for nobody to name
        var buyer = ""
        /// what "confirm_settings" keeps, each as it holds until then
        var settings: [SettingToConfirm] = []
        /// of a "connect" request, nil where it can't be read
        var connect: BotServiceAsk?
    }

    /// Why one of the person's provider keys stopped a run.
    struct KeyStop {
        /// an SdkSidecarRunKeyStop*
        let id: String
        /// the key that is mended on its own page
        let keyId: String
        /// whose it is
        let name: String
        /// the provider's own words, shown as such and never kept
        let providerText: String
    }

    struct Option {
        /// what choosing it takes, never shown: something may hide in it
        let option: String
        /// the words to show where the app has none for `choiceId`
        let label: String
        /// an SdkSidecarRunChoice*
        let choiceId: String
        /// of a paid model, for a million tokens of each kind; nil for none
        let price: Price?
        /// of an answer that is a model, an SdkSidecarModelTier*
        var tierId = ""
    }

    struct Price {
        let model: String
        let inputNanoUsd: Int64
        let outputNanoUsd: Int64
    }

    var version: Int64 = 0
    var agentId = ""
    var requests: [Request] = []
    /// the one line of each disclosure that a web search named, by its id
    var disclosureLines: [String: String] = [:]
}

/// Takes the person's answers to what a run waits for, by the request's id.
/// Each returns at once.
protocol BotRequestAnswering {
    func choose(_ key: String, _ option: String)
    func confirm(_ key: String, _ isConfirmed: Bool)
    func setText(_ key: String, _ text: String)
    func sendText(_ key: String)
    func cancel(_ key: String)
    func setAlwaysWait(plan: String, _ waits: Bool)
}

final class BotRequestsController: SidecarScreenController, BotRequestAnswering {
    private let requests: SdkSidecarRunRequestsViewController

    init?(_ source: SidecarSource) {
        guard let requests = source.sidecar.openRunRequestsViewController(source.api) else { return nil }
        self.requests = requests
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = requests.add(BotRequestsChanges(changed))
        return { sub?.close() }
    }

    func start() { requests.start() }
    func stop() { requests.stop() }
    func close() { requests.close() }

    func read(after held: BotRequestsScreen?) -> BotRequestsScreen? {
        guard let snapshot = requests.getSnapshot(), snapshot.version != held?.version else { return nil }
        var next = BotRequestsScreen()
        next.version = snapshot.version
        next.agentId = snapshot.agentId
        next.requests = sidecarValues(snapshot.requests?.len(), { snapshot.requests?.get($0) }) { request in
            held?.requests.first { $0.id == request.key && $0.version == request.version } ?? .init(request)
        }
        for index in 0..<(snapshot.disclosures?.len() ?? 0) {
            if let text = snapshot.disclosures?.get(index) {
                next.disclosureLines[text.id_] = text.summary
            }
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func setAgent(_ agentId: String) { requests.setAgent(agentId) }
    func retry() { requests.retry() }
    func choose(_ key: String, _ option: String) { requests.choose(key, option: option) }
    func confirm(_ key: String, _ isConfirmed: Bool) { requests.confirm(key, confirmed: isConfirmed) }
    func setText(_ key: String, _ text: String) { requests.setText(key, text: text) }
    func sendText(_ key: String) { requests.sendText(key) }
    func cancel(_ key: String) { requests.cancel(key) }
    /// Names the edition of the text that was shown.
    func acknowledge(_ key: String, _ text: DisclosureText) {
        requests.acknowledge(key, textVersion: text.textVersion, textRevision: text.textRevision, locale: text.locale)
    }
    func setAlwaysWait(plan: String, _ waits: Bool) { requests.setAlwaysWait(plan, wait: waits) }
    /// A row shows that names this disclosure.
    func readDisclosure(_ id: String) { requests.readDisclosure(id) }
}

/// The controller's listener, on an sdk thread.
private final class BotRequestsChanges: NSObject, SdkSidecarRunRequestsListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func runRequestsChanged() {
        changed()
    }
}

extension BotRequestsScreen.Request {
    init(_ request: SdkSidecarRunRequest) {
        id = request.key
        version = request.version
        kindId = request.kind
        purposeId = request.purpose
        isUntrusted = request.untrusted
        title = request.title
        message = request.message
        options = sidecarValues(request.options?.len(), { request.options?.get($0) }) {
            .init(
                option: $0.option,
                label: $0.label,
                choiceId: $0.choice,
                price: $0.hasPrice
                    ? .init(
                        model: $0.modelName, inputNanoUsd: $0.inputNanoUsdPerMillion,
                        outputNanoUsd: $0.outputNanoUsdPerMillion
                    )
                    : nil,
                tierId: $0.tierId
            )
        }
        placeholder = request.placeholder
        text = request.text
        plan = request.plan
        resetAt = sidecarDate(millis: request.resetMillis)
        retryAt = sidecarDate(millis: request.retryMillis)
        usageUrl = request.usageUrl
        planCompany = request.planCompany
        review = request.review.map(BotVerdict.init)
        canAlwaysWait = request.canAlwaysWait
        isAlwaysWait = request.alwaysWait
        hasAlwaysWaitFailed = request.alwaysWaitFailed
        disclosure = request.disclosure.map { DisclosureText($0) }
        disclosureShown = KitShown(request.disclosureRead)
        canAnswer = request.canAnswer
        canCancel = request.canCancel
        isSending = request.sending
        failedReasonId = request.failedReason
        keyStop = request.purpose == SdkSidecarRunPurposeProviderKey
            ? .init(
                id: request.providerKeyStop, keyId: request.providerKey, name: request.providerKeyName,
                providerText: request.providerText
            )
            : nil
        maybeCharged = request.maybeCharged
        model = request.modelName.isEmpty ? request.model : request.modelName
        provider = request.provider
        codeId = request.code
        reasonId = request.reason
        buyer = request.buyer
        settings = sidecarValues(request.settings?.len(), { request.settings?.get($0) }) { SettingToConfirm($0) }
        connect = request.connect.map(BotServiceAsk.init)
    }
}
