//
//  PublicNamesController.swift
//  URnetwork
//
//  The public names that ports of one computer have, and the sheet that gives
//  another, as the sdk's controller has them
//  (sidecar_publish_name_view_controller.go). That computer checks the port,
//  asks for the approval, opens the name and ends it. This app does none of it.
//

import Foundation
import URnetworkSdk

struct PublicNamesScreen: SidecarScreenValue {
    struct Name: Identifiable {
        let id: String
        /// the whole name
        let host: String
        /// what opens it, for Open and Copy alone, nil unless it can be opened.
        /// `host` is what is shown
        let url: TeamSecret?
        /// it is a link that lets in whoever has it
        let isUrlSecret: Bool
        /// another link can be made, also where there is none
        let canNewLink: Bool
        let port: Int64
        /// what runs on the port, in its own words, "" for not known
        let service: String
        /// an SdkSidecarBridgeAudience*
        let audienceId: String
        let until: Date?
        /// an SdkSidecarPublishNameState*
        let stateId: String
        /// an SdkSidecarPublishNameEnded*, "" while it hasn't ended
        let endedId: String
        /// the limit of the network that ended it, in words, nil for none
        let limit: String?
        /// what a person has to answer first, "" for none
        let approvalId: String
        let canStop: Bool
        let canAgain: Bool
        let canForget: Bool
        /// it is being stopped or taken off the list, or its link is being made
        let isWorking: Bool
        /// that, or a new link, didn't come through, an SdkSidecarPublishNameError*, "" for
        /// none
        let errorId: String

        var isOpen: Bool { stateId == SdkSidecarPublishNameStateOpen }
    }

    /// The sheet, as far as it is filled in.
    struct Form {
        /// all that a yes is about
        let digest: String
        let portText: String
        /// the port was picked before, and isn't typed
        let isPortFixed: Bool
        /// an SdkSidecarPublishNameError*, "" for none
        let portErrorId: String
        let service: String
        let name: String
        /// the whole name as it will be
        let host: String
        let nameErrorId: String
        let audienceIds: [String]
        let audienceId: String
        let durationsMillis: [Int64]
        let durationMillis: Int64
        let isForStrangers: Bool
        /// the network's own name, which goes into public lists for good
        let networkHost: String
        let showsNetwork: Bool
        let isReading: Bool
        let canPublish: Bool
        /// an SdkSidecarPublishNameStep*, "" while nothing was sent
        let stepId: String
        let errorId: String

        var isWorking: Bool { stepId == SdkSidecarPublishNameStepWorking }
    }

    var version: Int64 = 0
    var shown = KitShown.loading
    /// an SdkSidecarPublishNameUnavailable*, "" where names can be given
    var unavailableId = ""
    var deviceName = ""
    var names: [Name] = []
    var form: Form?
}

final class PublicNamesController: SidecarScreenController {
    private let names: SdkSidecarPublishNameViewController
    /// the port whose sheet opens with the page, 0 for none; asked for once
    private var port: Int64

    /// Another computer is reached for it, which may ask somebody to unlock:
    /// only for a page that the person went to.
    init?(_ source: SidecarSource, deviceId: String, port: Int64) {
        guard let names = source.sidecar.openPublishNameViewController(source.api, deviceId: deviceId) else {
            return nil
        }
        self.names = names
        self.port = port
    }

    func listen(_ changed: @escaping () -> Void) -> () -> Void {
        let sub = names.add(PublicNamesChanges(changed))
        return { sub?.close() }
    }

    func start() {
        names.start()
        if port != 0 {
            names.openForm(port)
            port = 0
        }
    }
    func stop() { names.stop() }
    func close() { names.close() }

    func read(after held: PublicNamesScreen?) -> PublicNamesScreen? {
        guard let snapshot = names.getSnapshot(), snapshot.version != held?.version else { return nil }
        var next = PublicNamesScreen()
        next.version = snapshot.version
        next.shown = KitShown(snapshot.read)
        next.unavailableId = snapshot.unavailableId
        next.deviceName = snapshot.deviceName
        next.names = sidecarValues(snapshot.names?.len(), { snapshot.names?.get($0) }) {
            .init(
                id: $0.key, host: $0.host, url: TeamSecret($0.url), isUrlSecret: $0.urlSecret,
                canNewLink: $0.canNewLink, port: $0.port, service: $0.service,
                audienceId: $0.audienceId, until: sidecarDate(millis: $0.untilMillis), stateId: $0.stateId,
                endedId: $0.endedId, limit: LimitWords.text($0.limit), approvalId: $0.approvalId, canStop: $0.canStop, canAgain: $0.canAgain,
                canForget: $0.canForget, isWorking: $0.working, errorId: $0.errorId
            )
        }
        next.form = snapshot.form.map { form in
            .init(
                digest: form.digest, portText: form.portText, isPortFixed: form.portFixed,
                portErrorId: form.portErrorId, service: form.service, name: form.name, host: form.host,
                nameErrorId: form.nameErrorId,
                audienceIds: burnerValues(form.audienceIds?.len()) { form.audienceIds?.get($0) },
                audienceId: form.audienceId,
                durationsMillis: burnerValues(form.durationsMillis?.len()) { form.durationsMillis?.get($0) },
                durationMillis: form.durationMillis, isForStrangers: form.strangers, networkHost: form.networkHost,
                showsNetwork: form.showsNetwork, isReading: form.reading, canPublish: form.canPublish,
                stepId: form.stepId, errorId: form.errorId
            )
        }
        return next
    }

    // MARK: what the person does. Each returns at once

    func refresh() { names.refresh() }

    /// The sheet with no port yet: it is typed.
    func openForm() { names.openForm(0) }
    /// The same sheet, filled in as the one that ended.
    func openAgain(_ name: PublicNamesScreen.Name) { names.openAgain(name.id) }
    func closeForm() { names.closeForm() }

    func setPort(_ text: String) { names.setPort(text) }
    func setName(_ text: String) { names.setName(text) }
    func set(audienceId: String, durationMillis: Int64) {
        names.setChoice(audienceId, durationMillis: durationMillis)
    }

    /// Yes to what `form` shows, and to nothing newer. The computer then asks
    /// for the approval, which a person answers elsewhere.
    func publish(_ form: PublicNamesScreen.Form) { names.publish(form.digest) }

    func stop(_ name: PublicNamesScreen.Name) { names.stopName(name.id) }
    /// Another link for whoever has it. The one before ends at once.
    func newLink(_ name: PublicNamesScreen.Name) { names.newLink(name.id) }
    /// One that ended leaves the list.
    func forget(_ name: PublicNamesScreen.Name) { names.forgetName(name.id) }
}

/// On an sdk thread.
private final class PublicNamesChanges: NSObject, SdkSidecarPublishNameViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func publishNameViewChanged() { changed() }
}
