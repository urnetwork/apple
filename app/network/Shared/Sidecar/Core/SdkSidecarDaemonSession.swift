//
//  SdkSidecarDaemonSession.swift
//  URnetwork
//
//  A Mac's connection to ur daemon over the sdk. ur serves this build's
//  sandbox on a socket in the build's own app group container: the App Store
//  app and the direct download each have one, and can reach no other.
//

#if os(macOS)
import Foundation
import URnetworkSdk

enum SidecarDaemonSocket {
    /// Without the container the sdk dials its default socket, which the
    /// sandbox refuses, and ur reads as not running.
    static var directory: String {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DiagnosticsLogContract.appGroupIdentifier
        )?.path ?? ""
    }
}

final class SdkSidecarDaemonSession: SidecarDaemonSession {
    typealias Device = SdkDeviceRemote

    private let daemon: SdkSidecarDaemon
    private var changeSub: SdkSubProtocol?
    /// the device's handover asks the daemon, which may take its time
    private let queue = DispatchQueue(label: "network.ur.sidecar.daemon", qos: .userInitiated)

    /// Nil for a device with no network space, or where the sdk opens none.
    init?(account: SidecarAccount<SdkDeviceRemote>, onChange: @escaping () -> Void) {
        guard let networkSpace = account.device.getNetworkSpace(), let api = networkSpace.getApi() else {
            return nil
        }
        let settings = SdkDefaultSidecarDaemonSettings()
        settings?.daemonSocketDir = SidecarDaemonSocket.directory
        // no presence signer: where an act needs one, ur asks with the Mac's
        // own Touch ID or password
        guard let daemon = api.openSidecarDaemon(
            networkSpace.getAsyncLocalState()?.getLocalState(), presenceSigner: nil, settings: settings
        ) else {
            return nil
        }
        self.daemon = daemon
        #if DIRECT_DOWNLOAD
        // the ur this build carries, for a Mac where none answers. The App
        // Store build has none and starts none: a person runs their own
        daemon.setStarter(BundledUrStarter())
        #endif
        changeSub = daemon.add(SidecarDaemonChanges(changed: onChange))
    }

    func read() -> SidecarDaemonReading {
        guard let snapshot = daemon.getSnapshot() else {
            return SidecarDaemonReading(standing: SidecarDaemonStanding(state: SidecarDaemonName.stateStarting))
        }
        let standing = SidecarDaemonStanding(
            state: snapshot.state,
            reason: snapshot.reason,
            action: snapshot.action,
            busy: snapshot.busy,
            errorId: snapshot.actionError,
            daemonVersion: snapshot.daemonVersion
        )
        return SidecarDaemonReading(
            standing: standing,
            generation: snapshot.generation,
            helpReasonId: snapshot.helpReasonId,
            background: SidecarBackground(
                stateId: snapshot.background, errorId: snapshot.backgroundError, standing: standing
            )
        )
    }

    func sidecar() -> SdkSidecar? {
        daemon.getSidecar()
    }

    func hand(_ device: SdkDeviceRemote, to sidecar: SdkSidecar) {
        let language = SidecarHost.languageTag
        queue.async {
            sidecar.setDisclosureLocale(language)
            sidecar.setForwardingDevice(device)
        }
    }

    func retry() {
        daemon.retry()
    }

    func restart() {
        daemon.restart()
    }

    func pair() {
        daemon.pair()
    }

    func setBackground(_ on: Bool) {
        daemon.setBackground(on)
    }

    func close() {
        changeSub?.close()
        changeSub = nil
        daemon.close()
    }
}

private final class SidecarDaemonChanges: NSObject, SdkSidecarDaemonListenerProtocol {
    private let changed: () -> Void

    init(changed: @escaping () -> Void) {
        self.changed = changed
    }

    func onSidecarDaemonChanged() {
        changed()
    }
}
#endif
