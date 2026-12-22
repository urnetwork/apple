//
//  SdkSidecarRuntime.swift
//  URnetwork
//
//  The host's sidecar over the sdk.
//
//  - iOS runs the sidecar in the app: the sdk's local core, with the
//    components a phone has, its key in the Keychain (SidecarKeychainStore)
//    and its sealed state in the app's own container. Never the bridge, which
//    is the VPN component's, and never the tunnel extension's memory.
//  - macOS runs none: ur daemon does, and the app is one of its clients, over
//    the socket the daemon serves in this build's app group container, the
//    only one the sandbox lets it reach.
//

import Foundation
import URnetworkSdk

/// One open sdk Sidecar. Its calls run in order on a queue of its own, since
/// each may take a lock the core holds or, on a Mac, ask the daemon.
final class SdkSidecarSession: NSObject, SidecarSession, @unchecked Sendable {
    typealias Device = SdkDeviceRemote

    /// What a screen opens its view controller on.
    let sidecar: SdkSidecar

    private let device: SdkDeviceRemote
    private let listener: SidecarSessionListener
    private let queue = DispatchQueue(label: "network.ur.sidecar.session", qos: .userInitiated)
    private var eventSub: SdkSubProtocol?
    #if os(iOS)
    private var clockObserver: NSObjectProtocol?
    #endif

    init(sidecar: SdkSidecar, device: SdkDeviceRemote, listener: SidecarSessionListener) {
        self.sidecar = sidecar
        self.device = device
        self.listener = listener
        super.init()
        eventSub = sidecar.add(SidecarStateEvents(changed: listener.onStateChanged))
        #if os(iOS)
        // the core's waits stop while the phone sleeps, and a set clock moves
        // what they wait for (UI-HANDOFF 4.3). A Mac's daemon hears its own
        clockObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: nil
        ) { _ in
            listener.onClockChanged()
        }
        #endif
    }

    func readCore(_ answer: @escaping (SidecarCoreReading) -> Void) {
        queue.async { [self] in
            answer(SidecarCoreReading(
                state: sidecar.getState(),
                reason: sidecar.getStateReason(),
                sidecarId: sidecar.getSidecarId()?.idStr ?? "",
                enrollment: SidecarEnrollmentRelation(name: sidecar.getEnrollmentRelation(device))
            ))
        }
    }

    func enroll(_ device: SdkDeviceRemote, answer: @escaping (SidecarRefusal?) -> Void) {
        queue.async { [self] in
            sidecar.enroll(with: device, callback: SidecarAnswer(answer))
        }
    }

    func setForwardingDevice(_ device: SdkDeviceRemote) {
        queue.async { [self] in
            sidecar.setForwardingDevice(device)
        }
    }

    func unlock(answer: @escaping (SidecarRefusal?) -> Void) {
        queue.async { [self] in
            // no passphrase: the key store's own wrap
            sidecar.unlock("", callback: SidecarAnswer(answer))
        }
    }

    func setForeground(_ on: Bool) {
        queue.async { [self] in
            sidecar.setForeground(on)
        }
    }

    func checkClock() {
        queue.async { [self] in
            sidecar.checkClock()
        }
    }

    func close(_ closed: @escaping () -> Void) {
        #if os(iOS)
        if let clockObserver {
            NotificationCenter.default.removeObserver(clockObserver)
            self.clockObserver = nil
        }
        #endif
        // not after the calls queued before it: one may be waiting on the
        // daemon, which the close ends. It starts the close and returns
        sidecar.close(with: SidecarAnswer { _ in closed() })
        queue.async { [self] in
            eventSub?.close()
            eventSub = nil
        }
    }
}

extension SidecarEnrollmentRelation {
    /// A name the app doesn't know is unknown, so nothing is shown on it.
    init(name: String) {
        switch name {
        case SdkSidecarEnrollmentNone:
            self = .notEnrolled
        case SdkSidecarEnrollmentThis:
            self = .thisSignIn
        case SdkSidecarEnrollmentOther:
            self = .other
        default:
            self = .unknown
        }
    }
}

/// The core's state events, on the sdk's thread. Every other kind is a
/// screen's own controller's to hear.
private final class SidecarStateEvents: NSObject, SdkSidecarEventListenerProtocol {
    private let changed: () -> Void

    init(changed: @escaping () -> Void) {
        self.changed = changed
    }

    func sidecarEventReceived(_ event: SdkSidecarEvent?) {
        if event?.kind == SidecarCoreName.eventState {
            changed()
        }
    }
}

/// A call's one answer, on the sdk's thread: nil where it did what it asked.
private final class SidecarAnswer: NSObject, SdkSidecarResultCallbackProtocol {
    private let answer: (SidecarRefusal?) -> Void

    init(_ answer: @escaping (SidecarRefusal?) -> Void) {
        self.answer = answer
    }

    func result(_ result: SdkSidecarResult?, err: Error?) {
        if let err {
            answer(SidecarRefusal(message: err.localizedDescription))
        } else if let result {
            answer(result.ok ? nil : SidecarRefusal(code: result.code, message: result.message))
        } else {
            answer(SidecarRefusal())
        }
    }
}

final class SdkSidecarRuntime: SidecarRuntime {

    private let settings: SidecarHostSettings
    /// opens each Sidecar off the main actor, one at a time
    private let queue = DispatchQueue(label: "network.ur.sidecar.open", qos: .userInitiated)
    #if os(iOS)
    private let keyStore = SidecarKeychainStore()
    #endif

    init(settings: SidecarHostSettings) {
        self.settings = settings
    }

    func open(
        account: SidecarAccount<SdkDeviceRemote>,
        instance: String,
        listener: SidecarSessionListener,
        answer: @escaping (Result<SdkSidecarSession, SidecarRefusal>) -> Void
    ) {
        queue.async { [self] in
            do {
                let sidecar = try openSidecar(device: account.device, instance: instance)
                answer(.success(SdkSidecarSession(sidecar: sidecar, device: account.device, listener: listener)))
            } catch let refusal as SidecarRefusal {
                answer(.failure(refusal))
            } catch {
                answer(.failure(SidecarRefusal(message: error.localizedDescription)))
            }
        }
    }

    #if os(iOS)

    /// What a phone's sidecar runs. The bridge is the VPN component's.
    private static let components = [
        SdkSidecarComponentEvs, SdkSidecarComponentMail, SdkSidecarComponentSockets, SdkSidecarComponentTls,
    ]

    private func openSidecar(device: SdkDeviceRemote, instance: String) throws -> SdkSidecar {
        guard let networkSpace = device.getNetworkSpace(),
              let sidecarSettings = SdkDefaultSidecarSettings(),
              let components = SdkNewStringList() else {
            throw SidecarRefusal(message: "the device holds no network space")
        }
        for component in Self.components {
            components.add(component)
        }
        sidecarSettings.instance = instance
        sidecarSettings.stateDir = try Self.stateDirectory(instance: instance).path
        sidecarSettings.components = components
        sidecarSettings.hostClass = SdkSidecarHostClassIos
        sidecarSettings.memoryBudgetByteCount = settings.memoryBudgetByteCount
        var error: NSError?
        // no presence signer: another device approves (DESIGN.md 16.6)
        guard let sidecar = SdkNewSidecarLocal(networkSpace, keyStore, nil, sidecarSettings, &error) else {
            if let error {
                throw error
            }
            throw SidecarRefusal()
        }
        return sidecar
    }

    /// The instance's sealed state, in the app's own container, where neither
    /// the extension nor a backup reaches it: it opens only with the key in
    /// this device's Keychain.
    private static func stateDirectory(instance: String) throws -> URL {
        var root = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Sidecar", isDirectory: true)
        let directory = root.appendingPathComponent(instance, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        return directory
    }

    #else

    private func openSidecar(device: SdkDeviceRemote, instance: String) throws -> SdkSidecar {
        guard let api = device.getApi() else {
            throw SidecarRefusal(message: "the device holds no api")
        }
        // the daemon's own instance, not the network's: it runs one for every
        // network, and the sdk follows this sign-in's
        return try api.openDaemonSidecar(nil, settings: SidecarDaemon.settings())
    }

    #endif
}

#if os(macOS)
enum SidecarDaemon {
    /// How this build reaches the daemon. Without the app group container the
    /// sdk's default socket is dialed, which the sandbox refuses, and the
    /// daemon reads as not answering.
    static func settings() -> SdkSidecarSettings? {
        let settings = SdkDefaultSidecarSettings()
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DiagnosticsLogContract.appGroupIdentifier)
        settings?.daemonSocketDir = container?.path ?? ""
        return settings
    }
}
#endif
