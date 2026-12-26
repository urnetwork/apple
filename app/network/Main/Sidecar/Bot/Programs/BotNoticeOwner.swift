//
//  BotNoticeOwner.swift
//  URnetwork
//
//  Whose notifications of the Bot the system still shows. It keeps them while
//  the app is in the background and after it ended, so each one carries its
//  member, and they go as that person signs out or is removed, or as another
//  member is followed (DESIGN-UI T14).
//

import CryptoKit
import Foundation
import UserNotifications

@MainActor
final class BotNoticeOwner {
    /// what a notification has the member's id under
    nonisolated static let key = "bot_notice_owner"

    private(set) var id = ""

    /// takes away what is shown, but for the member's to keep; "" keeps none
    private let withdraw: (_ keptId: String) -> Void
    private var isSignedIn = false

    init(withdraw: @escaping (_ keptId: String) -> Void) {
        self.withdraw = withdraw
    }

    func follow(_ state: SidecarHostState) {
        // so it is as the app starts too, before the sign-in is read
        let isNobody = state == .off || state == .notSignedIn
        if Self.forgets(state), isSignedIn || !isNobody {
            id = ""
            withdraw("")
        }
        isSignedIn = !isNobody
    }

    func follow(networkId: String, memberId: String) {
        id = Self.id(networkId: networkId, memberId: memberId)
        withdraw(id)
    }

    /// The person is no member here any more, or the sidecar here is another
    /// person's. What only waits, such as a paused or an offline sidecar,
    /// takes nothing away. These are the sdk's Forgets.
    static func forgets(_ state: SidecarHostState) -> Bool {
        switch state {
        case .off, .notSignedIn, .revoked:
            return true
        case .unenrolled(let reason, _):
            return reason == SidecarAppName.unenrolledSessionEnded
        case .unavailable(let code, _, _, _):
            return [SidecarAppName.unavailablePersonUnknown, SidecarAppName.unavailableOtherSignIn].contains(code)
        default:
            return false
        }
    }

    /// Takes away the notifications whose identifiers begin with `prefix`, but
    /// for those of the member to keep; "" keeps none.
    nonisolated static func withdraw(prefix: String, keeping ownerId: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { delivered in
            let identifiers = delivered.map(\.request).filter {
                $0.identifier.hasPrefix(prefix)
                    && (ownerId.isEmpty || $0.content.userInfo[key] as? String != ownerId)
            }.map(\.identifier)
            if !identifiers.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: identifiers)
            }
        }
    }

    /// The member as a notification names them: it holds no id of theirs.
    static func id(networkId: String, memberId: String) -> String {
        SHA256.hash(data: Data("\(networkId)\n\(memberId)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
