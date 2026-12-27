//
//  CleanupContacts.swift
//  URnetwork
//
//  The email addresses in this device's contacts, where the person lets the
//  app read them (DESIGN 15.9.2): the Block Wizard offers a card for none of
//  them. They go to the core in this app's own process and nowhere else, and
//  are never logged or saved.
//

import Contacts
import Foundation
import URnetworkSdk

enum CleanupContacts {
    /// The person hasn't said yet whether the app may read them.
    static var canAsk: Bool { CNContactStore.authorizationStatus(for: .contacts) == .notDetermined }

    /// The system's question, whose answer goes to the core at once.
    static func ask(for sidecar: SdkSidecar?) async {
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        guard let sidecar else { return }
        await Task.detached { handOver(to: sidecar) }.value
    }

    /// Hands them over in place of those before, and returns once the core has
    /// them, before a page counts or shows a sender. None where the person
    /// doesn't allow it. Not for the main thread.
    static func handOver(to sidecar: SdkSidecar) {
        // nothing is changed where the system couldn't say
        guard let addresses = addresses(), let mail = sidecar.getMail(), let list = SdkStringList() else { return }
        addresses.forEach { list.add($0) }
        let done = DispatchSemaphore(value: 0)
        mail.setContactAddresses(list, callback: Told { done.signal() })
        _ = done.wait(timeout: .now() + .seconds(10))
    }

    private static func addresses() -> [String]? {
        var found: [String] = []
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined, .denied, .restricted:
            return []
        default:
            // all of them, or those that the person chose
            let request = CNContactFetchRequest(keysToFetch: [CNContactEmailAddressesKey as CNKeyDescriptor])
            request.unifyResults = false
            do {
                try CNContactStore().enumerateContacts(with: request) { contact, _ in
                    found += contact.emailAddresses.map { $0.value as String }
                }
            } catch {
                return nil
            }
            return unique(found)
        }
    }

    /// Each address once, as the contacts write it. What is no address is left
    /// to the core, which passes it over.
    static func unique(_ addresses: [String]) -> [String] {
        var seen = Set<String>()
        return addresses
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private final class Told: NSObject, SdkSidecarResultCallbackProtocol {
        private let told: () -> Void
        init(_ told: @escaping () -> Void) { self.told = told }
        func result(_ result: SdkSidecarResult?, err: Error?) { told() }
    }
}
