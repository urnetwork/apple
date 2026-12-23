//
//  HumanInputController.swift
//  URnetwork
//
//  What an agent asks the person to type in private (DESIGN-UI T42), over the
//  sdk's SidecarHumanInputViewController. No entered value is in what it
//  gives, and none is kept here: Submit hands them over in one call.
//

import Foundation
import URnetworkSdk

struct HumanInputScreen: SidecarScreenValue, Equatable {
    struct Field: Equatable {
        let label: String
        let kindId: String
        /// the person saved it before, so nothing is typed
        let isSaved: Bool
        let canUseForRun: Bool
        let canSave: Bool
    }

    var version: Int64 = 0
    /// a request waits for the person's word
    var canSubmit = false
    /// the agent's name, "" for one that has none
    var agent = ""
    /// the agent wrote it
    var task = ""
    var tool = ""
    /// what the values go into, exactly
    var call = ""
    /// the run read content from outside
    var isTainted = false
    var destination = ""
    var warning = ""
    var provider = ""
    var label = ""
    var egress = ""
    var notAfterMillis: Int64 = 0
    var fields: [Field] = []
    /// why the last request ended without the person's word, an
    /// SdkSidecarHumanInput*, "" for none
    var endedId = ""

    var isShown: Bool { canSubmit || !endedId.isEmpty }

    /// The request that shows is the one that showed before: only what waits
    /// behind it changed. The sdk gives a request no id yet, so all that is
    /// known of the two is compared, their deadline's millisecond too, and what
    /// was typed for one never stands under another's words.
    func isSameRequest(as other: HumanInputScreen) -> Bool {
        guard canSubmit, other.canSubmit else { return false }
        var (this, that) = (self, other)
        (this.version, that.version) = (0, 0)
        (this.endedId, that.endedId) = ("", "")
        return this == that
    }
}

/// How often a value may be used. Neither of the two that keep it is chosen
/// for the person.
enum HumanInputUse {
    case once, run, saved
}

final class HumanInputController: SidecarScreenController {
    private let input: SdkSidecarHumanInputViewController
    private let acts = DispatchQueue(label: "network.ur.sidecar.humaninput", qos: .userInitiated)

    /// Nil where this device can't check that it is the person: the request is
    /// then answered on another.
    init?(_ source: SidecarSource) {
        guard let input = source.sidecar.openHumanInputViewController() else { return nil }
        self.input = input
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = input.add(HumanInputChanges(changed))
        return { sub?.close() }
    }

    func start() { input.start() }
    /// A request that waits stays with the host.
    func stop() { input.stop() }
    func close() { input.close() }

    func read(after held: HumanInputScreen?) -> HumanInputScreen? {
        guard let snapshot = input.getSnapshot() else { return nil }
        return HumanInputScreen(
            version: snapshot.version,
            canSubmit: snapshot.canSubmit,
            agent: snapshot.agent,
            task: snapshot.task,
            tool: snapshot.tool,
            call: snapshot.call,
            isTainted: snapshot.tainted,
            destination: snapshot.destination,
            warning: snapshot.warning,
            provider: snapshot.provider,
            label: snapshot.label,
            egress: snapshot.egress,
            notAfterMillis: snapshot.notAfterMs,
            fields: sidecarValues(snapshot.fields?.len(), { snapshot.fields?.get($0) }) {
                .init(
                    label: $0.label, kindId: $0.kind, isSaved: $0.saved, canUseForRun: $0.canUseForRun,
                    canSave: $0.canSave
                )
            },
            endedId: snapshot.endedReason
        )
    }

    // MARK: what the person does. Each returns at once

    /// Hands the values over, one for each field in order and nil for a saved
    /// one, after which none of them is left here. The device checks the
    /// person next.
    func submit(_ values: [(bytes: PrivateBytes?, use: HumanInputUse)], version: Int64) {
        let input = input
        acts.async {
            defer { values.forEach { $0.bytes?.clear() } }
            guard let inputs = SdkNewSidecarPrivateInputs() else { return }
            do {
                for value in values {
                    try inputs.add(
                        value.bytes?.data ?? Data(), useForRun: value.use == .run, save: value.use == .saved
                    )
                }
                try input.submit(version, input: inputs)
            } catch {
                // the error's words are for nobody. It was another request by
                // now, which the next snapshot shows
                inputs.close()
            }
        }
    }

    /// Refuses this one request.
    func decline(version: Int64) {
        let input = input
        acts.async { try? input.decline(version) }
    }

    func dismissEnded() { input.dismissEnded() }
}

/// The controller's listener, on an sdk thread.
private final class HumanInputChanges: NSObject, SdkSidecarHumanInputListenerProtocol {
    private let changed: () -> Void

    init(_ changed: @escaping () -> Void) {
        self.changed = changed
    }

    func humanInputChanged() {
        changed()
    }
}
