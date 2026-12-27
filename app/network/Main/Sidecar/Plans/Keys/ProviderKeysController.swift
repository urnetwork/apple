//
//  ProviderKeysController.swift
//  URnetwork
//
//  The person's own provider keys, over the sdk's
//  SidecarProviderKeysViewController. A key goes into it as bytes and never
//  comes out: nothing that is held here can hold one.
//

import Foundation
import URnetworkSdk

struct ProviderKeysScreen: SidecarScreenValue {
    /// What a model costs for a million tokens, and what its fields begin
    /// with.
    struct Price: Equatable {
        let inputNanoUsd: Int64
        let outputNanoUsd: Int64
        var inputText = ""
        var outputText = ""
        /// the person entered it, and can change it
        var isPersons = false
    }

    struct Model: Identifiable {
        /// the provider's own
        let id: String
        var title = ""
        var windowTokenCount: Int64 = 0
        var isWindowAssumed = false
        /// nil where nobody said
        var price: Price?
        var isChosen = false
        /// one that can't be takes no tools
        var canChoose = true
    }

    /// Another program that may spend from a key.
    struct App: Identifiable {
        let id: String
        /// "" for a computer that this device can't name
        var deviceName = ""
        /// only this computer's switch is turned here
        var isHere = false
        var harness = ""
        var name = ""
        var isAllowed = false
        var canAllow = false
    }

    struct Use {
        let nanoUsd: Int64
        let inputTokens: Int64
        let outputTokens: Int64
    }

    struct Usage: Identifiable {
        let id: String
        let name: String
        let month: Use
        let allTime: Use
        let notReportedCount: Int64
    }

    /// One provider, or one address of the person's own.
    struct Key: Identifiable {
        /// its slug, also while none is connected
        let id: String
        var providerId = ""
        var name = ""
        /// an SdkSidecarProviderKey* state
        var stateId = ""
        /// SdkSidecarProviderKeyNotice* values, the most urgent first
        var noticeIds: [String] = []
        /// how many of them ask for the person
        var asksCount = 0
        /// what an answer to a notice is of
        var revision = ""
        var isUnlimited = false
        var limitNanoUsd: Int64 = 0
        /// nil where it isn't known, which isn't 0
        var spentNanoUsd: Int64?
        var unsettledNanoUsd: Int64 = 0
        /// what a removed device wrote
        var isUnconfirmedUnlimited = false
        var unconfirmedLimitNanoUsd: Int64 = 0
        var unconfirmedModelCount = 0
        var canConnect = false
        var canReplace = false
        var canRemove = false
        var canChoose = false
        var canCheck = false
        /// an SdkSidecarModelTier*
        var tierId = ""
    }

    struct Page {
        let key: Key
        var models: [Model] = []
        var apps: [App] = []
        var usageShown = KitShown.loading
        var usage: [Usage] = []
    }

    /// The step that an act is at.
    struct Step {
        /// an SdkSidecarProviderKeyStep*
        let kindId: String
        /// an SdkSidecarProviderKeyAct*
        var actId = ""
        /// what the yes is of
        var revision = ""
        var providerId = ""
        /// "" for an address that has no name yet
        var name = ""
        var address = ""
        var host = ""
        /// it shows something else than it did
        var isChanged = false
        var text = ""
        var exposed: [String] = []
        var privateLines: [String] = []
        var keyPageUrl = ""
        var needsWorkspace = false
        /// the key was typed before, and has to be once more
        var isKeyAgain = false
        /// an SdkSidecarProviderKeyList*
        var listId = ""
        var models: [Model] = []
        var modelCount = 0
        var hasMoreModels = false
        var unpricedCount = 0
        var isUnlimited = false
        var limitText = ""
        var canSave = false
        /// the address answers without a key
        var isOpen = false
        /// an SdkSidecarProviderKeyError*
        var errorId = ""
        /// the provider that a key turned out to be of
        var otherName = ""
        var providerText = ""

        /// Who reads what is sent there: an address's host, whatever the
        /// person calls it.
        var reader: String { host.isEmpty ? name : host }
    }

    /// Why the last act wasn't done.
    struct Failed: Equatable {
        let id: String
        let keyId: String
        let providerText: String
    }

    /// A key that went, and still works until its provider deletes it.
    struct Removed: Equatable {
        let name: String
        let keyPageUrl: String
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    var keys: [Key] = []
    var canAddAddress = false
    var mostAddressCount = 0
    var mostModelCount = 0
    var page: Page?
    var step: Step?
    var failed: Failed?
    var removed: Removed?
}

final class ProviderKeysController: SidecarScreenController {
    private let keys: SdkSidecarProviderKeysViewController

    init?(_ source: SidecarSource) {
        guard let keys = source.sidecar.openProviderKeysViewController(source.api) else { return nil }
        self.keys = keys
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = keys.add(ProviderKeysChanges(changed))
        return { sub?.close() }
    }

    func start() { keys.start() }
    func stop() { keys.stop() }
    func close() { keys.close() }

    func read(after held: ProviderKeysScreen?) -> ProviderKeysScreen? {
        sidecarRead(after: held, from: ProviderKeysScreen(), since: keys.getSnapshotSince) { next, snapshot in
            // its lists are short, or come a page at a time
            next = ProviderKeysScreen(snapshot)
            return true
        }
    }

    // MARK: what the person does. Each returns at once

    func refresh() { keys.refresh() }
    func clearError() { keys.clearError() }
    /// "" to leave its page.
    func openKey(_ keyId: String) { keys.openKey(keyId) }
    func connect(_ key: ProviderKeysScreen.Key) { keys.connect(key.providerId) }
    func addAddress() { keys.addAddress() }
    func replace(_ key: ProviderKeysScreen.Key) { keys.replace(key.id) }
    func readTerms(_ key: ProviderKeysScreen.Key) { keys.readTerms(key.id) }
    /// Its limit and its models.
    func choose(_ key: ProviderKeysScreen.Key) { keys.choose(key.id) }
    func remove(_ key: ProviderKeysScreen.Key) { keys.remove(key.id) }
    func checkAgain(_ key: ProviderKeysScreen.Key) { keys.checkAgain(key.id) }
    /// What a removed device wrote, or the stricter of both.
    func answerChoices(_ key: ProviderKeysScreen.Key, keeps: Bool) {
        keys.answerChoices(key.id, revision: key.revision, keep: keeps)
    }
    func keep(_ key: ProviderKeysScreen.Key) { keys.keepKey(key.id, revision: key.revision) }
    func setAllowed(_ key: ProviderKeysScreen.Key, _ app: ProviderKeysScreen.App, _ isAllowed: Bool) {
        keys.setAllowed(key.id, harness: app.harness, allowed: isAllowed)
    }

    // MARK: the steps

    func submitAddress(name: String, address: String) { keys.submitAddress(name, address: address) }
    /// The bytes are overwritten once the controller has its copy, whatever
    /// becomes of them there.
    func submitKey(_ key: PrivateBytes, workspace: String) {
        defer { key.clear() }
        keys.submitKey(key.data, workspace: workspace)
    }
    func tryAgain() { keys.tryAgain() }
    /// The yes to what the step showed, or what was chosen in it.
    func proceed(_ step: ProviderKeysScreen.Step) { keys.proceed(step.revision) }
    func cancel() { keys.cancel() }
    func searchModels(_ words: String) { keys.setModelQuery(words) }
    func moreModels() { keys.moreModels() }
    func set(_ model: ProviderKeysScreen.Model, isChosen: Bool) { keys.setModel(model.id, on: isChosen) }
    func addModel(_ name: String) { keys.addModel(name) }
    /// As it was typed, like the limit: the sdk reads both.
    func setPrice(_ model: ProviderKeysScreen.Model, input: String, output: String) {
        keys.setModelPrice(model.id, input: input, output: output)
    }
    func setWindow(_ model: ProviderKeysScreen.Model, tokenCount: Int64) {
        keys.setModelWindow(model.id, tokenCount: tokenCount)
    }
    func setLimit(_ amount: String) { keys.setLimit(amount) }
    func setNoLimit() { keys.setNoLimit() }
}

/// The controller's listener, on an sdk thread.
private final class ProviderKeysChanges: NSObject, SdkSidecarProviderKeysViewListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func providerKeysViewChanged() {
        changed()
    }
}

// MARK: from the sdk's values

private extension ProviderKeysScreen {
    init(_ snapshot: SdkSidecarProviderKeysSnapshot) {
        version = snapshot.version
        shown = KitShown(snapshot.read)
        keys = sidecarValues(snapshot.keys?.len(), { snapshot.keys?.get($0) }, Key.init)
        canAddAddress = snapshot.canAddAddress
        mostAddressCount = snapshot.addressMaxCount
        mostModelCount = snapshot.modelMaxCount
        page = snapshot.page.flatMap(Page.init)
        step = snapshot.step.map(Step.init)
        failed = snapshot.errorId.isEmpty
            ? nil : Failed(id: snapshot.errorId, keyId: snapshot.errorKey, providerText: snapshot.providerText)
        removed = snapshot.removedName.isEmpty
            ? nil : Removed(name: snapshot.removedName, keyPageUrl: snapshot.removedKeyPageUrl)
    }
}

private extension ProviderKeysScreen.Key {
    init(_ row: SdkSidecarProviderKeyRow) {
        self.init(
            id: row.key, providerId: row.provider, name: row.name, stateId: row.state,
            noticeIds: row.notices.map(sidecarStrings) ?? [], asksCount: row.asksCount, revision: row.revision,
            isUnlimited: row.noLimit,
            limitNanoUsd: row.limitNanoUsd, spentNanoUsd: row.spentKnown ? row.spentNanoUsd : nil,
            unsettledNanoUsd: row.unsettledNanoUsd, isUnconfirmedUnlimited: row.unconfirmedNoLimit,
            unconfirmedLimitNanoUsd: row.unconfirmedLimitNanoUsd, unconfirmedModelCount: row.unconfirmedModelCount,
            canConnect: row.canConnect, canReplace: row.canReplace, canRemove: row.canRemove,
            canChoose: row.canChoose, canCheck: row.canCheck, tierId: row.tierId
        )
    }
}

private extension ProviderKeysScreen.Model {
    init(_ row: SdkSidecarProviderKeyModelRow) {
        self.init(
            id: row.key, title: row.title, windowTokenCount: row.windowTokenCount, isWindowAssumed: row.windowAssumed,
            price: row.priceKnown
                ? .init(
                    inputNanoUsd: row.inputNanoUsd, outputNanoUsd: row.outputNanoUsd, inputText: row.inputText,
                    outputText: row.outputText, isPersons: row.priceIsPersons
                )
                : nil,
            isChosen: row.chosen, canChoose: row.canChoose
        )
    }

    static func list(_ rows: SdkSidecarProviderKeyModelRowList?) -> [ProviderKeysScreen.Model] {
        sidecarValues(rows?.len(), { rows?.get($0) }) { ProviderKeysScreen.Model($0) }
    }
}

private extension ProviderKeysScreen.Page {
    init?(_ page: SdkSidecarProviderKeyPage) {
        guard let row = page.row else { return nil }
        self.init(
            key: .init(row), models: ProviderKeysScreen.Model.list(page.models),
            apps: sidecarValues(page.apps?.len(), { page.apps?.get($0) }) {
                .init(
                    id: $0.key, deviceName: $0.deviceName, isHere: $0.here, harness: $0.harness, name: $0.name,
                    isAllowed: $0.allowed, canAllow: $0.canAllow
                )
            },
            usageShown: KitShown(page.usageRead),
            usage: sidecarValues(page.usage?.len(), { page.usage?.get($0) }) {
                .init(
                    id: $0.key, name: $0.name,
                    month: .init(
                        nanoUsd: $0.monthNanoUsd, inputTokens: $0.monthInputTokens, outputTokens: $0.monthOutputTokens
                    ),
                    allTime: .init(
                        nanoUsd: $0.allTimeNanoUsd, inputTokens: $0.allTimeInputTokens,
                        outputTokens: $0.allTimeOutputTokens
                    ),
                    notReportedCount: $0.notReportedCallCount
                )
            }
        )
    }
}

private extension ProviderKeysScreen.Step {
    init(_ step: SdkSidecarProviderKeyStep) {
        self.init(
            kindId: step.kind, actId: step.act, revision: step.revision, providerId: step.provider, name: step.name,
            address: step.address, host: step.host, isChanged: step.changed, text: step.text,
            exposed: step.exposedLines.map(sidecarStrings) ?? [],
            privateLines: step.privateLines.map(sidecarStrings) ?? [], keyPageUrl: step.keyPageUrl,
            needsWorkspace: step.needsWorkspace, isKeyAgain: step.keyAgain, listId: step.listState,
            models: ProviderKeysScreen.Model.list(step.models), modelCount: step.modelCount,
            hasMoreModels: step.moreModels, unpricedCount: step.unpricedCount, isUnlimited: step.noLimit,
            limitText: step.limitText, canSave: step.canSave, isOpen: step.open, errorId: step.errorId,
            otherName: step.otherName, providerText: step.providerText
        )
    }
}
