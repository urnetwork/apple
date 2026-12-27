//
//  PublicNamesController.swift
//  URnetwork
//
//  The public names that ports of one computer have, and the sheet that gives
//  another, as the sdk's controller has them
//  (sidecar_publish_name_view_controller.go). That computer checks the port,
//  asks for the approval, opens the name and ends it. This app does none of it.
//  A name can be an address on a domain of the network's own, whose DNS records
//  the person sets.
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
        /// nil for not known, and for one that has no end of its own (`isUntilEnded`)
        let until: Date?
        var isUntilEnded = false
        /// an SdkSidecarPublishNameState*
        let stateId: String
        /// an SdkSidecarPublishNameEnded*, "" while it hasn't ended
        let endedId: String
        /// what one that was open before a restart waits for, an
        /// SdkSidecarPublishNameWaits*
        var waitsId = ""
        /// the limit of the network that ended it or keeps it waiting, nil for none
        var limit: LimitLine?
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
        /// until when, where that is said with it
        let errorUntil: Date?
        /// what an address on a domain of the network's own has besides, nil for a
        /// name of ours
        let own: Own?

        var isOpen: Bool { stateId == SdkSidecarPublishNameStateOpen }
    }

    /// An address on a domain of the network's own, which `host` is then.
    struct Own {
        /// the name of ours, which opens it too
        let alsoHost: String
        /// an SdkSidecarPublishNameOwn*, "" for one that asks or has ended
        let stateId: String
        /// why it waits longer, an SdkSidecarPublishNameOwnProblem*, "" for none
        let problemId: String
        /// an SdkSidecarPublishNameWay*
        let wayId: String
        let records: [Record]
        let checkedAt: Date?
        /// the address can be added to the network's zone, which with one way says
        /// yes to more than the address
        let canAllow: Bool
        let canCheck: Bool
    }

    /// One to set where the domain's DNS is, copied as it is.
    struct Record: Identifiable {
        /// an SdkSidecarPublishNameRecord*
        let useId: String
        let type: String
        let name: String
        let value: String
        let isFound: Bool

        var id: [String] { [useId, type, name, value] }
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
        /// the domains of the network's own that can be chosen, and why there are
        /// none, an SdkSidecarPublishNameDomains*, "" for nothing to say
        let domains: [String]
        let domainsReasonId: String
        /// the one chosen, "" for a name of ours
        let domain: String
        /// with a domain: how it is led here, SdkSidecarPublishNameWay*, and the one
        /// chosen
        let wayIds: [String]
        let wayId: String
        /// with a domain: the name of ours, which opens it too
        let alsoHost: String
        /// with a domain: the terms that Publish agrees to, "" for none, and what
        /// their author calls this version of them
        let termsUrl: String
        let termsVersion: String
        /// with a domain it is what stands before it, "" for the domain itself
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
    /// it is an enclave: its agents can change the program behind a name
    var isCloudComputer = false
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
        next.isCloudComputer = snapshot.cloudComputer
        next.names = sidecarValues(snapshot.names?.len(), { snapshot.names?.get($0) }) {
            .init(
                id: $0.key, host: $0.host, url: TeamSecret($0.url), isUrlSecret: $0.urlSecret,
                canNewLink: $0.canNewLink, port: $0.port, service: $0.service,
                audienceId: $0.audienceId, until: sidecarDate(millis: $0.untilMillis),
                isUntilEnded: $0.untilEnded, stateId: $0.stateId,
                endedId: $0.endedId, waitsId: $0.waitsId, limit: $0.limit.map(LimitLine.init), approvalId: $0.approvalId,
                canStop: $0.canStop, canAgain: $0.canAgain, canForget: $0.canForget, isWorking: $0.working, errorId: $0.errorId,
                errorUntil: sidecarDate(millis: $0.untilErrorMillis), own: $0.own ? PublicNamesScreen.Own($0) : nil
            )
        }
        next.form = snapshot.form.map { form in
            .init(
                digest: form.digest, portText: form.portText, isPortFixed: form.portFixed,
                portErrorId: form.portErrorId, service: form.service,
                domains: form.domains.map(sidecarStrings) ?? [], domainsReasonId: form.domainsReasonId,
                domain: form.domain, wayIds: form.recordWayIds.map(sidecarStrings) ?? [], wayId: form.recordWayId,
                alsoHost: form.alsoHost, termsUrl: form.termsUrl, termsVersion: form.termsVersion,
                name: form.name, host: form.host,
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
    /// One of the network's own domains, "" for a name of ours. The name begins anew.
    func set(domain: String) { names.setDomain(domain) }
    /// How a domain's DNS leads here.
    func set(wayId: String) { names.setRecordWay(wayId) }
    func set(audienceId: String, durationMillis: Int64) {
        names.setChoice(audienceId, durationMillis: durationMillis)
    }

    /// Yes to what `form` shows, and to nothing newer. The computer then asks
    /// for the approval, which a person answers elsewhere.
    func publish(_ form: PublicNamesScreen.Form) { names.publish(form.digest) }

    func stop(_ name: PublicNamesScreen.Name) { names.stopName(name.id) }
    /// Another link for whoever has it. The one before ends at once.
    func newLink(_ name: PublicNamesScreen.Name) { names.newLink(name.id) }
    /// Adds its address to the network's zone. The press accepts what stands over the
    /// button: nothing else calls this.
    func allowHost(_ name: PublicNamesScreen.Name) { names.allowHost(name.id) }
    /// Looks for its DNS records now.
    func checkRecords(_ name: PublicNamesScreen.Name) { names.checkRecords(name.id) }
    /// One that ended leaves the list. An address on an own domain also leaves the
    /// network's zone, or the name stays and says why it couldn't.
    func forget(_ name: PublicNamesScreen.Name) { names.forgetName(name.id) }
}

private extension PublicNamesScreen.Own {
    init(_ name: SdkSidecarPublishedName) {
        self.init(
            alsoHost: name.alsoHost, stateId: name.ownStateId, problemId: name.ownProblemId, wayId: name.recordWayId,
            records: sidecarValues(name.records?.len(), { name.records?.get($0) }) {
                .init(useId: $0.useId, type: $0.type, name: $0.name, value: $0.value, isFound: $0.found)
            },
            checkedAt: sidecarDate(millis: name.checkedMillis), canAllow: name.canAllow, canCheck: name.canCheck
        )
    }
}

/// On an sdk thread.
private final class PublicNamesChanges: NSObject, SdkSidecarPublishNameViewListenerProtocol {
    private let changed: () -> Void
    init(_ changed: @escaping () -> Void) { self.changed = changed }
    func publishNameViewChanged() { changed() }
}
