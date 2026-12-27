//
//  ApprovalAccess.swift
//  URnetwork
//
//  What a teammate asks for (sdk, sidecar_approvals_access.go): access to a
//  repository, for a time. The person gives what was asked or less time of it,
//  and never more. The names and the reason are the teammate's own words.
//

import SwiftUI
import URnetworkSdk

struct ApprovalAccess: Equatable {
    /// "" where the network has none
    var personName = ""
    var deviceName = ""
    var projectName = ""
    /// an SdkSidecarAccess*
    var accessId = ""
    /// for the device that asks alone
    var isOneDevice = false
    /// nil for until it is taken back
    var askedUntil: Date?
    var reason = ""
    /// the hours that are less than was asked, and the chosen, 0 for as asked
    var hourChoices: [Int64] = []
    var hours: Int64 = 0
    /// what they have there now, which an approval ends: until then, nil for
    /// no end
    var replaces = false
    var replacesAccessId = ""
    var replacesUntil: Date?
    /// they would have less than now
    var replacesMore = false

    /// It can be said in a sentence who wants what, and in this build's words.
    /// Otherwise the request's own lines say it.
    var isNamed: Bool {
        !projectName.isEmpty && !(personName.isEmpty && deviceName.isEmpty) && TeamProjectsWords.access(accessId) != nil
    }

    /// What was asked, without what the person chose of it.
    var asked: [String] {
        [
            personName, deviceName, projectName, accessId, isOneDevice.description, reason,
            askedUntil?.timeIntervalSince1970.description ?? "", replaces.description, replacesAccessId,
            replacesUntil?.timeIntervalSince1970.description ?? "",
        ]
    }
}

extension ApprovalAccess {
    init(_ access: SdkSidecarApprovalAccess) {
        self.init(
            personName: access.personName,
            deviceName: access.deviceName,
            projectName: access.projectName,
            accessId: access.accessId,
            isOneDevice: access.oneDevice,
            askedUntil: sidecarDate(millis: access.askedUntilMillis),
            reason: access.reason,
            hourChoices: (0..<(access.hourChoices?.len() ?? 0)).compactMap { access.hourChoices?.get($0) },
            hours: access.hours,
            replaces: access.replaces,
            replacesAccessId: access.replacesAccessId,
            replacesUntil: sidecarDate(millis: access.replacesUntilMillis),
            replacesMore: access.replacesMore
        )
    }
}

enum ApprovalAccessWords {
    /// Who wants what, as the page's first line; nil where the names for it are
    /// missing.
    static func wants(_ access: ApprovalAccess) -> String? {
        guard access.isNamed else { return nil }
        let who = access.personName.isEmpty ? sidecarName(access.deviceName) : sidecarAddress(access.personName)
        return sidecarText("repo_access_wants", who, sidecarName(access.projectName))
    }

    /// In place of the request's own lines, where it has the names.
    static func facts(_ access: ApprovalAccess) -> [KitFact] {
        guard access.isNamed else { return [] }
        let oneDevice = access.isOneDevice && !access.deviceName.isEmpty
            ? sidecarText("repo_access_one_device", sidecarName(access.deviceName)) : nil
        return [
            KitFact(label: sidecarText("approval_field_repository"), value: sidecarName(access.projectName)),
            access.deviceName.isEmpty
                ? nil : KitFact(label: sidecarText("approval_field_device"), value: sidecarName(access.deviceName)),
            KitFact(
                label: sidecarText("approval_field_access"),
                value: KitRules.facts([TeamProjectsWords.access(access.accessId), oneDevice]) ?? ""
            ),
        ].compactMap { $0 }
    }

    /// The request's lines that nothing else on the page says: who it is for
    /// too, where the person has no name. Until when is the choice under them. A
    /// reason is somebody else's words: in a box, as text.
    static func lines(_ access: ApprovalAccess, _ lines: [ApprovalLine]) -> [ApprovalLine] {
        var said = [SdkSidecarApprovalFieldUntil]
        if access.isNamed {
            said += [SdkSidecarApprovalFieldTarget, SdkSidecarApprovalFieldAccess]
            if !access.personName.isEmpty {
                said.append(SdkSidecarApprovalFieldFor)
            }
        }
        return lines.filter { !said.contains($0.id) }.map { line in
            guard line.id == SdkSidecarApprovalFieldReason else { return line }
            return ApprovalLine(
                id: line.id, name: line.name, values: line.values, text: line.text, isOutside: true,
                entryNumber: line.entryNumber, before: line.before, isChange: line.isChange
            )
        }
    }

    static func asked(_ access: ApprovalAccess) -> String {
        access.askedUntil.map { sidecarText("repo_access_as_asked", TeamProjectsWords.date($0)) }
            ?? sidecarText("approvals_lasting_no_end")
    }

    /// What an approval ends; nil for nothing. A way that this build has no
    /// words for is named all the same.
    static func replaces(_ access: ApprovalAccess) -> String? {
        guard access.replaces else { return nil }
        let now = TeamProjectsWords.access(access.replacesAccessId) ?? sidecarName(access.replacesAccessId)
        return access.replacesUntil.map { sidecarText("repo_access_replaces_theirs", now, TeamProjectsWords.date($0)) }
            ?? sidecarText("repo_access_replaces_theirs_open", now)
    }
}

/// For how long: as asked, or one of the times that are less, where this device
/// approves it.
struct ApprovalAccessTimes: View {
    let access: ApprovalAccess
    let offersChoice: Bool
    let isEnabled: Bool
    let onChoose: (Int64) -> Void

    private var times: [KitOption<Int64>] {
        access.hourChoices.compactMap { hours in TeamProjectsWords.hours(hours).map { KitOption(id: hours, label: $0) } }
    }

    var body: some View {
        KitSection(title: sidecarText("repo_access_how_long")) {
            KitGroup {
                if !offersChoice || times.isEmpty {
                    KitRow(title: ApprovalAccessWords.asked(access), isWhole: true)
                } else {
                    KitRow(
                        title: ApprovalAccessWords.asked(access), end: .choice(isChosen: access.hours == 0),
                        isEnabled: isEnabled, isWhole: true, action: { onChoose(0) }
                    )
                    ForEach(times) { time in
                        KitRow(
                            title: time.label, end: .choice(isChosen: time.id == access.hours), isEnabled: isEnabled,
                            action: { onChoose(time.id) }
                        )
                    }
                }
            }
        }
    }
}

/// What an approval ends, and that they would have less then. It stands over
/// Approve, whole.
struct ApprovalAccessReplaces: View {
    let access: ApprovalAccess

    var body: some View {
        if let words = ApprovalAccessWords.replaces(access) {
            KitPlainText(text: words)
            if access.replacesMore {
                KitNote(text: sidecarText("repo_access_replaces_less"), tone: .caution)
            }
        }
    }
}
