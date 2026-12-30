//
//  GitWords.swift
//  URnetwork
//
//  What the ids of git outside URnetwork say. The sdk decides, and the words
//  are the app's.
//

import Foundation
import URnetworkSdk

enum GitWords {
    /// Why something was refused, or doesn't open. A reason of a newer sdk has
    /// the words of a failure.
    static func refusal(_ id: String, hostName: String = "", shown: GitScreen.Fingerprint? = nil) -> String {
        switch id {
        case SdkSidecarGitRefusedAddress: return sidecarText("git_refused_address")
        case SdkSidecarGitRefusedAddressNotSsh: return sidecarText("git_refused_address_not_ssh")
        case SdkSidecarGitRefusedCantRead: return sidecarText("git_refused_cant_read")
        case SdkSidecarGitRefusedDevice: return sidecarText("git_refused_device")
        case SdkSidecarGitRefusedHostChanged:
            // without a host's name it would accuse nobody
            guard !hostName.isEmpty else { return sidecarText("git_refused_host_unknown") }
            let changed = sidecarText("git_refused_host_changed", sidecarAddress(hostName))
            return shown.map { changed + "\n" + fingerprint($0) } ?? changed
        case SdkSidecarGitRefusedHostKnown: return sidecarText("git_refused_host_known")
        case SdkSidecarGitRefusedHostUnknown: return sidecarText("git_refused_host_unknown")
        case SdkSidecarGitRefusedKeyNotPrivate: return sidecarText("git_refused_key_not_private")
        case SdkSidecarGitRefusedKeyPassphrase: return sidecarText("git_refused_key_passphrase")
        case SdkSidecarGitRefusedKeyPublic: return sidecarText("git_refused_key_public")
        case SdkSidecarGitRefusedKeyWaiting: return sidecarText("git_refused_key_waiting")
        case SdkSidecarGitRefusedKeyWeak: return sidecarText("git_refused_key_weak")
        case SdkSidecarGitRefusedMaxCount: return sidecarText("git_refused_max_count")
        case SdkSidecarGitRefusedName: return sidecarText("git_refused_name")
        case SdkSidecarGitRefusedNetwork: return sidecarText("git_refused_network")
        case SdkSidecarGitRefusedNoKey: return sidecarText("git_refused_no_key")
        case SdkSidecarGitRefusedNotEnrolled: return sidecarText("git_refused_not_enrolled")
        case SdkSidecarGitRefusedNotFound: return sidecarText("git_refused_not_found")
        case SdkSidecarGitRefusedOff: return sidecarText("git_refused_off")
        case SdkSidecarGitRefusedOwnConnection: return sidecarText("git_refused_own_connection")
        case SdkSidecarGitRefusedOwnOff: return sidecarText("git_refused_own_off")
        case SdkSidecarGitRefusedOwnUnneeded: return sidecarText("git_refused_own_unneeded")
        case SdkSidecarGitRefusedPolicyUnread: return sidecarText("git_refused_policy_unread")
        case SdkSidecarGitRefusedUnavailable: return sidecarText("git_refused_unavailable")
        case SdkSidecarGitRefusedUnreachable: return sidecarText("git_refused_unreachable")
        case SdkSidecarGitRefusedWhichKey: return sidecarText("git_key_choose")
        case SdkSidecarGitRefusedWrongPassphrase: return sidecarText("git_refused_wrong_passphrase")
        default: return sidecarOlderUr(id) ?? sidecarText("something_went_wrong")
        }
    }

    /// A key's kind and its fingerprint, whole and left to right.
    static func fingerprint(_ fingerprint: GitScreen.Fingerprint) -> String {
        sidecarAddress(fingerprint.typeName + " " + fingerprint.text)
    }

    /// Repositories by their host and path, one on a line.
    static func lines(_ names: [String]) -> String {
        names.map(sidecarAddress).joined(separator: "\n")
    }

    /// What the last act came to, nil where another part of the page says it.
    static func notice(_ notice: GitScreen.Notice) -> String? {
        switch notice.id {
        case SdkSidecarGitNoticePersonSaved, SdkSidecarGitNoticeRepositoryKey: return sidecarText("agent_prefs_saved")
        case SdkSidecarGitNoticePersonNoAddress: return sidecarText("git_address_not_made")
        case SdkSidecarGitNoticeKeyRemoved: return sidecarText("git_key_removed")
        case SdkSidecarGitNoticeHostAdded, SdkSidecarGitNoticeRepositoryAdded:
            return sidecarText("git_added", sidecarAddress(notice.name))
        case SdkSidecarGitNoticeHostIsThere: return sidecarText("git_is_there", sidecarAddress(notice.name))
        case SdkSidecarGitNoticeHostRemoved, SdkSidecarGitNoticeRepositoryRemoved:
            return sidecarText("git_removed", sidecarAddress(notice.name))
        case SdkSidecarGitNoticeRefused:
            return refusal(
                notice.refusalId, hostName: notice.hostName.isEmpty ? notice.name : notice.hostName,
                shown: notice.fingerprint
            )
        case SdkSidecarGitNoticeCheck: return sidecarText("git_check")
        default: return nil
        }
    }

    /// What the person calls a key, else its kind.
    static func name(_ key: GitScreen.Key) -> String {
        if !key.name.isEmpty {
            return sidecarName(key.name)
        }
        let typeName = key.fingerprint?.typeName ?? ""
        return typeName.isEmpty ? sidecarText("git_key") : typeName
    }

    /// What the person needs to know of a key before its facts, nil for
    /// nothing.
    static func line(_ key: GitScreen.Key) -> String? {
        if key.isUnread {
            return sidecarText("git_refused_cant_read")
        }
        if let former = key.formerDeviceNames.first {
            return former.isEmpty
                ? sidecarText("git_key_former_unnamed") : sidecarText("git_key_former", sidecarName(former))
        }
        return key.isHere ? nil : sidecarText("git_refused_key_waiting")
    }

    /// Whether a host's key stands, and since when.
    static func standing(_ host: GitScreen.Host) -> String {
        if host.isKnown {
            return sidecarText("git_host_known")
        }
        return host.confirmedAt.map { sidecarText("git_host_confirmed", sidecarWhen($0)) }
            ?? sidecarText("git_refused_host_unknown")
    }

    static func person(_ person: GitScreen.Person?) -> String {
        guard let person else { return sidecarText("git_person_none") }
        return sidecarName(person.name) + "\n" + sidecarAddress(person.email)
    }
}
