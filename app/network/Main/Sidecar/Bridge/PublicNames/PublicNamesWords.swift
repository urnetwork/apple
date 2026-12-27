//
//  PublicNamesWords.swift
//  URnetwork
//
//  What the public names of a computer's ports are called. A service, a device
//  and a name are other people's words: text alone, never a link.
//

import Foundation
import URnetworkSdk

enum PublicNamesWords {
    /// Why this computer gives no names, nil where it does.
    static func unavailable(_ id: String) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarPublishNameUnavailableOldDevice: return sidecarText("publish_name_old_device")
        case SdkSidecarPublishNameUnavailableEnclave: return sidecarText("publish_name_enclave_stopped")
        default: return sidecarText("publish_name_none")
        }
    }

    /// Whose program a name leads to where the computer is an enclave, whose
    /// agents can change it; nil for a computer of the person's own.
    static func cloud(_ screen: PublicNamesScreen) -> String? {
        screen.isCloudComputer ? sidecarText("publish_name_cloud_note") : nil
    }

    static func failed(_ shown: KitShown, deviceName: String) -> String {
        BotRemoteWords.link(shown.errorId, holder: sidecarName(deviceName)) ?? sidecarText("bridge_list_unavailable")
    }

    // MARK: one name

    static func service(_ service: String) -> String {
        service.isEmpty ? sidecarText("publish_name_unknown_service") : sidecarName(service)
    }

    /// How it stands. It is up in no other state than open.
    static func state(_ name: PublicNamesScreen.Name) -> String? {
        switch name.stateId {
        case SdkSidecarPublishNameStateAsking: return sidecarText("publish_name_asking")
        case SdkSidecarPublishNameStateOpening:
            return name.own.map(opening) ?? sidecarText("publish_name_opening")
        case SdkSidecarPublishNameStateOpen:
            return name.isUntilEnded
                ? sidecarText("publish_name_open_until_ended") : name.until.map { sidecarText("bot_thr_until", until($0)) }
        case SdkSidecarPublishNameStateWaiting: return name.limit?.text ?? waiting(name.waitsId)
        case SdkSidecarPublishNameStateEnded: return name.limit?.text ?? ended(name.endedId)
        default: return nil
        }
    }

    /// Why one that was open before a restart isn't yet. It opens by itself, which
    /// may take days.
    private static func waiting(_ id: String) -> String {
        switch id {
        case SdkSidecarPublishNameWaitsNetwork: return sidecarText("publish_name_waiting_network")
        case SdkSidecarPublishNameWaitsPortClosed: return sidecarText("publish_name_waiting_port_closed")
        case SdkSidecarPublishNameWaitsChanged: return sidecarText("publish_name_waiting_changed")
        case SdkSidecarPublishNameWaitsPlan: return sidecarText("publish_name_waiting_plan")
        case SdkSidecarPublishNameWaitsRules: return sidecarText("publish_name_waiting_rules")
        case SdkSidecarPublishNameWaitsTaken: return sidecarText("publish_name_waiting_taken")
        default: return sidecarText("publish_name_waiting_failed")
        }
    }

    /// What an address on an own domain waits for.
    private static func opening(_ own: PublicNamesScreen.Own) -> String {
        switch own.stateId {
        case SdkSidecarPublishNameOwnRecords:
            return sidecarText(needsCaaFirst(own) ? "publish_name_own_records_first" : "publish_name_own_records")
        case SdkSidecarPublishNameOwnUnallowed: return sidecarText("publish_name_own_unallowed")
        case SdkSidecarPublishNameOwnChecking: return sidecarText("publish_name_own_checking")
        case SdkSidecarPublishNameOwnRefused: return sidecarText("publish_name_own_refused")
        // its certificate is on the way, or a state of a newer sdk
        default: return sidecarText("publish_name_opening")
        }
    }

    /// This way the address is added only once a CAA record was seen.
    private static func needsCaaFirst(_ own: PublicNamesScreen.Own) -> Bool {
        let caa = [SdkSidecarPublishNameRecordCaa, SdkSidecarPublishNameRecordCaaDomain]
        return own.wayId == SdkSidecarPublishNameWayAddress
            && !own.records.contains { caa.contains($0.useId) && $0.isFound }
    }

    /// Why an address on an own domain waits longer than its state says.
    static func problem(_ own: PublicNamesScreen.Own) -> String? {
        switch own.problemId {
        case SdkSidecarPublishNameOwnProblemTerms: return sidecarText("publish_name_own_problem_terms")
        case SdkSidecarPublishNameOwnProblemAccount: return sidecarText("publish_name_own_problem_account")
        case SdkSidecarPublishNameOwnProblemAdmin: return sidecarText("publish_name_own_problem_admin")
        case SdkSidecarPublishNameOwnProblemCaa: return sidecarText("publish_name_own_problem_caa")
        default: return nil
        }
    }

    /// What adding the address allows besides, over the button that adds it. Whoever
    /// presses may not be the one who chose this way.
    static func allowing(_ name: PublicNamesScreen.Name) -> String? {
        guard let own = name.own, own.canAllow, own.wayId == SdkSidecarPublishNameWayAlias else { return nil }
        return sidecarText("publish_name_way_alias_note", sidecarAddress(name.host))
    }

    /// Only somebody else can add it, nil where the person can.
    static func needsRole(_ own: PublicNamesScreen.Own) -> String? {
        own.stateId == SdkSidecarPublishNameOwnUnallowed && !own.canAllow ? sidecarText("publish_name_error_role") : nil
    }

    /// The records are what the person has to do now, so they aren't folded away.
    static func showsRecords(_ own: PublicNamesScreen.Own) -> Bool {
        [SdkSidecarPublishNameOwnRecords, SdkSidecarPublishNameOwnChecking, SdkSidecarPublishNameOwnRefused]
            .contains(own.stateId) || own.problemId == SdkSidecarPublishNameOwnProblemCaa
    }

    /// Why one is needed, beside what leads visitors to the page.
    static func use(_ record: PublicNamesScreen.Record) -> String? {
        switch record.useId {
        case SdkSidecarPublishNameRecordCaa: return sidecarText("publish_name_own_record_caa")
        case SdkSidecarPublishNameRecordCaaDomain: return sidecarText("publish_name_own_record_caa_domain")
        default: return nil
        }
    }

    static func until(_ at: Date) -> String {
        at.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    static func ended(_ id: String) -> String {
        switch id {
        case SdkSidecarPublishNameEndedRestarted: return sidecarText("publish_name_ended_restarted")
        case SdkSidecarPublishNameEndedTime: return sidecarText("publish_name_ended_time")
        case SdkSidecarPublishNameEndedStopped: return sidecarText("publish_name_ended_stopped")
        case SdkSidecarPublishNameEndedRefused: return sidecarText("publish_name_ended_refused")
        case SdkSidecarPublishNameEndedUnanswered: return sidecarText("publish_name_ended_unanswered")
        case SdkSidecarPublishNameEndedChanged: return sidecarText("publish_name_ended_changed")
        case SdkSidecarPublishNameEndedPortClosed: return sidecarText("publish_name_ended_port_closed")
        case SdkSidecarPublishNameEndedRules: return sidecarText("publish_name_ended_rules")
        case SdkSidecarPublishNameEndedTaken: return sidecarText("publish_name_ended_taken")
        case SdkSidecarPublishNameEndedCertificate: return sidecarText("publish_name_ended_certificate")
        case SdkSidecarPublishNameEndedNoInternet: return sidecarText("publish_name_ended_no_internet")
        default: return sidecarText("publish_name_ended_failed")
        }
    }

    /// What stopping it, taking it off the list or its new link came to, where
    /// that isn't known.
    static func unsettled(_ name: PublicNamesScreen.Name) -> String? {
        name.isWorking ? nil : error(name.errorId, until: name.errorUntil)
    }

    /// Whether its address lets in whoever has it, and so is a secret. So is
    /// that of an audience which this app doesn't know.
    static func isSecret(_ name: PublicNamesScreen.Name) -> Bool {
        name.isUrlSecret || ![
            SdkSidecarBridgeAudienceMembers, SdkSidecarBridgeAudienceDevices, SdkSidecarBridgeAudienceAccounts,
            SdkSidecarBridgeAudienceInvited, SdkSidecarBridgeAudiencePublic,
        ].contains(name.audienceId)
    }

    /// What a link for whoever has it means, or that there is none yet.
    static func link(_ name: PublicNamesScreen.Name) -> String? {
        if name.isOpen, name.canNewLink, name.url == nil {
            return sidecarText("publish_name_no_link")
        }
        return name.url != nil && name.isUrlSecret ? sidecarText("publish_name_link_secret") : nil
    }

    /// Which port and what runs on it, and who may open it.
    static func facts(_ name: PublicNamesScreen.Name) -> String? {
        KitRules.facts([port(name.port), service(name.service), audience(name.audienceId)])
    }

    static func port(_ port: Int64) -> String {
        "\(sidecarText("publish_name_port")) \(sidecarAddress(String(port)))"
    }

    /// A newer one keeps its id: nothing may hide who can open a name.
    static func audience(_ id: String) -> String { BridgeSignInWords.audience(id) ?? id }

    /// Its address, while it is open and one that a browser may be sent to.
    static func address(_ name: PublicNamesScreen.Name) -> URL? {
        guard name.isOpen, let text = name.url?.text, let url = URL(string: text),
              url.scheme == "https", url.user == nil,
              url.host?.lowercased() == name.host.lowercased() else { return nil }
        return url
    }

    // MARK: the sheet

    static func portError(_ id: String) -> String? {
        id == SdkSidecarPublishNameErrorInvalid ? sidecarText("publish_name_error_port_number") : error(id)
    }

    /// `until` is when an address can be added again, where the id says one.
    static func error(_ id: String, until: Date? = nil) -> String? {
        switch id {
        case "": return nil
        case SdkSidecarPublishNameErrorInvalid: return sidecarText("publish_name_error_invalid")
        case SdkSidecarPublishNameErrorPortClosed: return sidecarText("publish_name_error_port_closed")
        case SdkSidecarPublishNameErrorPortOwn: return sidecarText("publish_name_error_port_own")
        case SdkSidecarPublishNameErrorTaken: return sidecarText("publish_name_error_taken")
        case SdkSidecarPublishNameErrorRules: return sidecarText("publish_name_error_rules")
        case SdkSidecarPublishNameErrorLimit: return sidecarText("publish_name_error_limit")
        case SdkSidecarPublishNameErrorNotReached: return sidecarText("publish_name_error_not_reached")
        case SdkSidecarPublishNameErrorOwnTaken: return sidecarText("publish_name_error_own_taken")
        case SdkSidecarPublishNameErrorOwnNone: return sidecarText("publish_name_error_own_none")
        case SdkSidecarPublishNameErrorRole: return sidecarText("publish_name_error_role")
        case SdkSidecarPublishNameErrorSignIn: return sidecarText("publish_name_error_sign_in")
        case SdkSidecarPublishNameErrorEntries: return sidecarText("publish_name_error_entries")
        case SdkSidecarPublishNameErrorFirstDays:
            guard let until else { return sidecarText("publish_name_error_failed") }
            return sidecarText("publish_name_error_first_days", Self.until(until))
        case SdkSidecarPublishNameErrorRestricted: return sidecarText("publish_name_error_restricted")
        case SdkSidecarPublishNameErrorNoInternet: return sidecarText("publish_name_error_no_internet")
        case SdkSidecarPublishNameErrorMapped: return sidecarText("publish_name_error_mapped")
        case SdkSidecarPublishNameErrorRefused: return sidecarText("publish_name_error_address_refused")
        default: return sidecarText("publish_name_error_failed")
        }
    }

    /// What the person does after Publish, and how long the name is there.
    static func next(_ form: PublicNamesScreen.Form) -> String {
        sidecarText(form.domain.isEmpty ? "publish_name_next" : "publish_name_own_next")
    }

    /// A new sign-in signs out first, which would end the names of this device
    /// that are open or on their way.
    static func canSignOut(_ screen: PublicNamesScreen) -> Bool {
        !screen.deviceName.isEmpty || screen.names.allSatisfy { $0.stateId == SdkSidecarPublishNameStateEnded }
    }

    /// The network has no domain yet, and the person can add one.
    static func addsDomain(_ form: PublicNamesScreen.Form) -> Bool {
        form.domains.isEmpty && form.domainsReasonId == SdkSidecarPublishNameDomainsNone
    }

    /// Why no domain can be chosen, nil where nothing is to say.
    static func noDomains(_ form: PublicNamesScreen.Form) -> String? {
        switch form.domainsReasonId {
        case SdkSidecarPublishNameDomainsRole: return sidecarText("publish_name_domain_role")
        case SdkSidecarPublishNameDomainsSignIn: return sidecarText("publish_name_domain_sign_in")
        case SdkSidecarPublishNameDomainsUnread: return sidecarText("publish_name_domain_unread")
        default: return nil
        }
    }

    /// How long a name stays. The one without an end is no number of days.
    static func duration(_ millis: Int64) -> String {
        millis == SdkSidecarPublishNameUntilEndedMillis
            ? sidecarText("publish_name_until_ended") : BotWorkWords.duration(seconds: millis / 1000)
    }

    static func way(_ id: String) -> String {
        switch id {
        case SdkSidecarPublishNameWayAddress: return sidecarText("publish_name_way_address")
        case SdkSidecarPublishNameWayAlias: return sidecarText("publish_name_way_alias")
        default: return id
        }
    }

    /// Who can get certificates with the way that is chosen, nil until the whole name
    /// is known, without which nothing can be published.
    static func wayNote(_ form: PublicNamesScreen.Form) -> (text: String, tone: KitTone?)? {
        guard !form.domain.isEmpty, !form.host.isEmpty else { return nil }
        let host = sidecarAddress(form.host)
        switch form.wayId {
        case SdkSidecarPublishNameWayAddress: return (sidecarText("publish_name_way_address_note", host), nil)
        case SdkSidecarPublishNameWayAlias: return (sidecarText("publish_name_way_alias_note", host), .caution)
        default: return nil
        }
    }

    /// The terms that Publish agrees to: a page for the browser, and whose and which
    /// they are. Nil for an address that a browser isn't sent to.
    static func terms(_ form: PublicNamesScreen.Form) -> (url: URL, label: String)? {
        guard let url = URL(string: form.termsUrl), url.scheme == "https", url.user == nil,
              let host = url.host, !host.isEmpty else { return nil }
        return (url, KitRules.facts([sidecarAddress(host), form.termsVersion]) ?? host)
    }

    /// What became of Publish, nil while nothing did.
    static func outcome(_ form: PublicNamesScreen.Form) -> String? {
        switch form.stepId {
        case SdkSidecarPublishNameStepFailed: return error(form.errorId) ?? sidecarText("publish_name_error_failed")
        case SdkSidecarPublishNameStepChanged: return sidecarText("team_error_changed")
        default: return nil
        }
    }

    /// All that the yes is about: another choice is another request.
    static func asked(_ form: PublicNamesScreen.Form) -> AnyHashable {
        AnyHashable([
            form.digest, form.portText, form.service, form.host, form.audienceId, "\(form.durationMillis)",
            "\(form.isForStrangers)", form.showsNetwork ? form.networkHost : "",
            form.domain, form.wayId, form.alsoHost, form.termsUrl, form.termsVersion,
        ])
    }
}
