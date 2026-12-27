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
        /// the person's saved value of this name is for this address and isn't
        /// used here, "" for none
        var savedFor = ""
    }

    var version: Int64 = 0
    /// the request that waits for the person's word, "" for none. What is typed
    /// belongs to it
    var requestId = ""
    /// what Submit and Decline answer: it rises when the request itself changes
    var requestVersion: Int64 = 0
    /// the requests that wait, the one that shows among them
    var pendingCount = 0
    /// it has a field for each value: this device can check that it is the
    /// person
    var canSubmit = false
    /// the agent's name, "" for one that has none
    var agent = ""
    /// the agent wrote it
    var task = ""
    var tool = ""
    /// what the values go into, exactly
    var call = ""
    var callCharacterCount = 0
    /// the characters of the task and the call that draw nothing, which are
    /// written out there
    var hiddenCount = 0
    /// the run read content from outside
    var isTainted = false
    var destination = ""
    /// why to read it twice, an SdkSidecarHumanInputAddress*, "" for nothing
    var destinationFlagId = ""
    /// the well-known domain that it can be taken for, "" for none
    var resembles = ""
    /// what the command stores stays in an enclave
    var isInEnclave = false
    var provider = ""
    var label = ""
    var egress = ""
    var notAfterMillis: Int64 = 0
    var fields: [Field] = []
    /// the device's check didn't pass on the last Submit: nothing was sent, and
    /// this is the same request again
    var isUnverified = false
    /// why the last request ended without the person's word, an
    /// SdkSidecarHumanInput*, "" for none
    var endedId = ""
    /// why the check on this device didn't pass, an SdkSidecarPresenceKey*, ""
    /// for no more to say
    var endedPresenceId = ""

    var isAsked: Bool { !requestId.isEmpty }
    var isShown: Bool { isAsked || !endedId.isEmpty }

    /// What was typed for the request that showed before stays: it is still
    /// that one, with the same fields.
    func isSameRequest(as other: HumanInputScreen) -> Bool {
        isAsked && requestId == other.requestId && canSubmit == other.canSubmit && fields == other.fields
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

    /// Nil where nothing can ask here.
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
            requestId: snapshot.requestId,
            requestVersion: snapshot.requestVersion,
            pendingCount: snapshot.pendingCount,
            canSubmit: snapshot.canSubmit,
            agent: snapshot.agent,
            task: snapshot.task,
            tool: snapshot.tool,
            call: snapshot.call,
            callCharacterCount: snapshot.callCharCount,
            hiddenCount: snapshot.hiddenCount,
            isTainted: snapshot.tainted,
            destination: snapshot.destination,
            destinationFlagId: snapshot.destinationFlag,
            resembles: snapshot.resembles,
            isInEnclave: snapshot.inEnclave,
            provider: snapshot.provider,
            label: snapshot.label,
            egress: snapshot.egress,
            notAfterMillis: snapshot.notAfterMs,
            fields: sidecarValues(snapshot.fields?.len(), { snapshot.fields?.get($0) }) {
                .init(
                    label: $0.label, kindId: $0.kind, isSaved: $0.saved, canUseForRun: $0.canUseForRun,
                    canSave: $0.canSave, savedFor: $0.savedFor
                )
            },
            isUnverified: snapshot.unverified,
            endedId: snapshot.endedReason,
            endedPresenceId: snapshot.endedPresenceId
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
