//
//  HotspotProxyStore.swift
//  URnetwork
//
//  The hotspot proxy screen's store: the sdk's ProxyViewController
//  (proxy_view_controller.go, PROXY-DEVICES.md) on the signed-in device,
//  mirrored into value types on the main actor. The controller is the screen's
//  model: the proxy's status, switch and credentials, the devices using it,
//  their data, the blocked devices and the notify setting, and every action.
//  The proxy runs in the packet tunnel extension, next to the device, which
//  the app reaches through the device rpc.
//
//  The controller opens while the screen shows, on the device work queue,
//  since opening it adds its listeners on the device remote, which take the
//  remote's state lock that a connect command holds through its rpc; it
//  closes there too (DeviceStores). It is started, so the device pushes the
//  devices' usage about once a second, only while the app presents the
//  screen. Its getters read the controller's own copy and its actions return
//  at once, so the store calls both on the main actor.
//

import Foundation
import UserNotifications
import URnetworkSdk

/// One address the proxy listens on, as the screen draws it.
struct HotspotProxyEndpointModel: Equatable, Identifiable {
    let interfaceName: String
    let host: String
    let httpPort: Int
    let socksPort: Int
    let httpProxyUrl: String
    let socksProxyUrl: String

    var id: String {
        "\(interfaceName) \(host)"
    }

    init(_ endpoint: SdkHotspotProxyEndpoint) {
        interfaceName = endpoint.interfaceName
        host = endpoint.host
        httpPort = endpoint.httpPort
        socksPort = endpoint.socksPort
        httpProxyUrl = endpoint.httpProxyUrl
        socksProxyUrl = endpoint.socksProxyUrl
    }
}

/// The proxy's status, as the screen draws it.
struct HotspotProxyStatusModel: Equatable {
    /// the device process runs a proxy; false before a controller, and with a
    /// device process too old to have one
    var available: Bool = false
    var enabled: Bool = false
    var listening: Bool = false
    /// one of the SdkHotspotProxyError ids, empty for none
    var errorId: String = ""
    var username: String = ""
    var password: String = ""
    var endpoints: [HotspotProxyEndpointModel] = []

    init() {}

    init(_ status: SdkHotspotProxyStatus) {
        available = status.available
        enabled = status.enabled
        listening = status.listening
        errorId = status.errorId
        username = status.username
        password = status.password
        if let list = status.endpoints {
            for i in 0..<list.len() {
                if let endpoint = list.get(i) {
                    endpoints.append(HotspotProxyEndpointModel(endpoint))
                }
            }
        }
    }

    /// The details another device needs, as proxy urls with the credentials:
    /// the same text in every language, since tools read them.
    var connectionDetails: String {
        endpoints.flatMap { [$0.httpProxyUrl, $0.socksProxyUrl] }.joined(separator: "\n")
    }

    /// The process that runs the proxy cannot be reached: on apple the VPN is
    /// off, so the extension is not running.
    var notRunning: Bool {
        errorId == SdkHotspotProxyErrorNotRunning
    }
}

extension HotspotProxyDeviceModel {
    init(_ device: SdkHotspotProxyDevice) {
        self.init(
            id: device.deviceId,
            displayName: device.displayName,
            label: device.label,
            hostName: device.hostName,
            address: device.address,
            firstSeenTime: device.firstSeenTime,
            bytesUp: device.bytesUp,
            bytesDown: device.bytesDown,
            rateUp: device.rateUp,
            rateDown: device.rateDown
        )
    }
}

extension HotspotProxyBlockedDeviceModel {
    init(_ device: SdkHotspotProxyBlockedDevice) {
        self.init(id: device.deviceId, displayName: device.displayName, address: device.address)
    }
}

extension HotspotProxyDevicesModel {
    /// One read of the controller's getters.
    init(_ controller: SdkProxyViewController) {
        self.init()
        if let list = controller.getDevices() {
            for i in 0..<list.len() {
                if let device = list.get(i) {
                    connected.append(HotspotProxyDeviceModel(device))
                }
            }
        }
        if let list = controller.getBlockedDevices() {
            for i in 0..<list.len() {
                if let device = list.get(i) {
                    blocked.append(HotspotProxyBlockedDeviceModel(device))
                }
            }
        }
        deviceCount = controller.getDeviceCount()
        maxDeviceCount = controller.getMaxDeviceCount()
        totalBytesUp = controller.getTotalBytesUp()
        totalBytesDown = controller.getTotalBytesDown()
        notifyOnJoin = controller.getNotifyOnJoin()
        focusDeviceId = controller.getFocusDeviceId()
        notificationsBlocked = controller.getNotificationsBlocked()
    }
}

private class ProxyDevicesListener: NSObject, SdkProxyDevicesListenerProtocol {
    private let callback: () -> Void
    init(callback: @escaping () -> Void) {
        self.callback = callback
    }
    func proxyDevicesChanged() {
        callback()
    }
}

@MainActor
final class HotspotProxyStore: ObservableObject {

    @Published private(set) var status = HotspotProxyStatusModel()
    @Published private(set) var devices = HotspotProxyDevicesModel()
    /// the proxy's switch and the notify switch, each showing a tap at once
    @Published private(set) var proxySwitch = HotspotProxySwitch()
    @Published private(set) var notifySwitch = HotspotProxySwitch()
    /// a connected device's sheet and its Disconnect confirmation
    @Published private(set) var deviceSheet = HotspotProxyDeviceSheet()
    @Published private(set) var hasController = false

    private var device: SdkDeviceRemote?
    private var controller: SdkProxyViewController?
    // the controller's own listener
    private var listenerSub: SdkSubProtocol?
    // an open is queued on the device work queue
    private var opening = false
    // the app presents the screen: the controller is started only then
    private var presentationActive = false
    private var started = false
    // advanced by every close: a controller opened, or a report made, for a
    // screen or a device since retired changes nothing
    private var generation = 0
    // the controller opens, starts, stops and closes here (DeviceStores)
    private let deviceWorkQueue: DispatchQueue

    init(deviceWorkQueue: DispatchQueue = newDeviceWorkQueue()) {
        self.deviceWorkQueue = deviceWorkQueue
    }

    /// The screen's decisions over the current read.
    var screen: HotspotProxyDevicesScreen {
        HotspotProxyDevicesScreen(
            proxy: HotspotProxyScreenProxy(
                available: hasController && status.available,
                enabled: proxySwitch.on,
                notRunning: status.notRunning
            ),
            devices: devices
        )
    }

    /// the switch works with a device whose process has a proxy
    var canChange: Bool {
        hasController && status.available
    }

    /// new credentials need the running proxy: they disconnect its devices
    var canRegenerate: Bool {
        canChange && !status.notRunning
    }

    func setup(_ device: SdkDeviceRemote) {
        reset()

        self.device = device
        open()
    }

    /// Closes the controller, on the device work queue, and drops what it read.
    func reset() {
        close()
        device = nil
    }

    /// The app presents the screen (scene active, window shown) or not: the
    /// device pushes the devices' usage only while it does.
    func setPresentationActive(_ active: Bool) {
        guard presentationActive != active else {
            return
        }
        presentationActive = active
        updateStarted()
        if active {
            // back from the system's settings, say
            reportSystemNotifications()
        }
    }

    /// Tells the controller whether the system lets the app post
    /// notifications, from which it answers the notify switch's line: as the
    /// screen opens, as the app comes back to the front, and as the switch
    /// turns on. With the switch on and the user not asked yet it asks first,
    /// then reports the answer (HotspotProxySystemNotifications). On iPhone the
    /// tunnel extension posts under the app's permission.
    func reportSystemNotifications() {
        guard controller != nil else {
            return
        }
        let generation = self.generation
        let notifyOn = notifySwitch.on
        let report: @Sendable (Bool) -> Void = { [weak self] allowed in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.controller?.setSystemNotificationsAllowed(allowed)
            }
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let authorization: HotspotProxySystemNotifications.Authorization
            switch settings.authorizationStatus {
            case .notDetermined:
                authorization = .notDetermined
            case .denied:
                authorization = .denied
            default:
                // authorized, provisional, ephemeral
                authorization = .allowed
            }
            switch HotspotProxySystemNotifications(notifyOn: notifyOn, authorization: authorization) {
            case .ask:
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    report(granted)
                }
            case .report(let allowed):
                report(allowed)
            }
        }
    }

    // MARK: Actions

    func setEnabled(_ enabled: Bool) {
        guard let controller, proxySwitch.on != enabled else {
            return
        }
        proxySwitch.tapped(enabled)
        controller.setEnabled(enabled)
    }

    func regenerateCredentials() {
        controller?.regenerateCredentials()
    }

    /// Turned on, asks for notification permission when the user has not been
    /// asked yet, and reports the answer (reportSystemNotifications).
    func setNotifyOnJoin(_ on: Bool) {
        guard let controller, notifySwitch.on != on else {
            return
        }
        notifySwitch.tapped(on)
        controller.setNotifyOnJoin(on)
        if on {
            reportSystemNotifications()
        }
    }

    /// A join notification's link, tapped: the controller makes its device the
    /// focus, shown first and marked. A link only names a device to show; it
    /// never acts on one.
    func openPendingLink() {
        guard let controller, let link = HotspotProxyLinks.shared.consumeLink() else {
            return
        }
        _ = controller.openLink(link)
    }

    /// The marked device has been seen.
    func clearFocus() {
        controller?.setFocusDeviceId("")
    }

    /// A row was tapped: its sheet, while the actions are available.
    func openDevice(_ device: HotspotProxyDeviceModel) {
        deviceSheet.open(device, actionsAvailable: screen.actionsAvailable)
    }

    /// Disconnect on the sheet: the confirmation first.
    func requestDisconnect() {
        deviceSheet.requestDisconnect()
    }

    func cancelDisconnect() {
        deviceSheet.cancelDisconnect()
    }

    /// Disconnect on the confirmation: the device's connections close and its
    /// address is blocked until Allow.
    func confirmDisconnect(_ presented: HotspotProxyDeviceModel) {
        guard let deviceId = deviceSheet.confirmDisconnect(presented) else {
            return
        }
        controller?.disconnectDevice(deviceId)
    }

    func renameDevice(_ label: String) {
        guard let rename = deviceSheet.rename(label) else {
            return
        }
        controller?.setDeviceLabel(rename.deviceId, label: rename.label)
    }

    func dismissDevice() {
        deviceSheet.dismiss()
    }

    /// The device can connect again, and joins as new.
    func allow(_ blocked: HotspotProxyBlockedDeviceModel) {
        guard screen.actionsAvailable else {
            return
        }
        controller?.allowDevice(blocked.id)
    }

    // MARK: The controller

    private func open() {
        guard let device, controller == nil, !opening else {
            return
        }
        opening = true
        let generation = self.generation
        let deviceWorkQueue = self.deviceWorkQueue
        let work = ProxyViewControllerOpenWork(device: device)
        readOnDeviceWorkQueue(deviceWorkQueue, work.run) { [weak self] controller in
            guard let self, self.generation == generation else {
                // the screen closed, or the device changed, while it opened
                if let controller {
                    closeProxyViewController(controller, device: device, on: deviceWorkQueue)
                }
                return
            }
            self.opening = false
            if let controller {
                self.adopt(controller)
            }
        }
    }

    /// Listens to the opened controller and reads it.
    private func adopt(_ controller: SdkProxyViewController) {
        self.controller = controller
        hasController = true
        let generation = self.generation
        // `AddProxyDevicesListener` binds as `add(_:)`: the selector names the
        // listener type, which swift strips
        listenerSub = controller.add(ProxyDevicesListener { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.update()
            }
        })
        updateStarted()
        // the listener reports changes only
        update()
        reportSystemNotifications()
        // a tap that opened the screen
        openPendingLink()
    }

    /// Starts the controller while the app presents the screen, else stops
    /// it; a stopped one keeps its last answer.
    private func updateStarted() {
        guard let controller else {
            return
        }
        let start = presentationActive
        guard started != start else {
            return
        }
        started = start
        let work = ProxyViewControllerStartWork(controller: controller)
        deviceWorkQueue.async {
            if start {
                work.start()
            } else {
                work.stop()
            }
        }
    }

    /// Retires the controller and what it read. The controller's own listener
    /// closes at once; the controller, which removes its listeners from the
    /// device, on the device work queue.
    private func close() {
        generation += 1
        opening = false
        listenerSub?.close()
        listenerSub = nil
        if let controller {
            closeProxyViewController(controller, device: device, on: deviceWorkQueue)
        }
        controller = nil
        started = false
        hasController = false
        status = HotspotProxyStatusModel()
        devices = HotspotProxyDevicesModel()
        proxySwitch.reset()
        notifySwitch.reset()
        deviceSheet.dismiss()
    }

    private func update() {
        guard let controller else {
            return
        }
        let nextStatus = controller.getStatus().map(HotspotProxyStatusModel.init) ?? HotspotProxyStatusModel()
        let nextDevices = HotspotProxyDevicesModel(controller)
        var nextProxySwitch = proxySwitch
        nextProxySwitch.answered(nextStatus.enabled)
        var nextNotifySwitch = notifySwitch
        nextNotifySwitch.answered(nextDevices.notifyOnJoin)
        var nextDeviceSheet = deviceSheet
        nextDeviceSheet.connectedChanged(nextDevices.connected)
        // the usage pushes read the getters about once a second: publish
        // only what changed
        if nextStatus != status {
            status = nextStatus
        }
        if nextDevices != devices {
            devices = nextDevices
        }
        if nextProxySwitch != proxySwitch {
            proxySwitch = nextProxySwitch
        }
        if nextNotifySwitch != notifySwitch {
            notifySwitch = nextNotifySwitch
        }
        if nextDeviceSheet != deviceSheet {
            deviceSheet = nextDeviceSheet
        }
    }
}

/// Opens the controller on the device work queue. Unchecked: the device is a
/// gomobile proxy that may be called from any thread, and nothing here
/// changes after the hand off.
private struct ProxyViewControllerOpenWork: @unchecked Sendable {
    let device: SdkDeviceRemote

    func run() -> SdkProxyViewController? {
        device.openProxyViewController()
    }
}

/// Starts or stops the controller on the device work queue. Unchecked, as
/// ProxyViewControllerOpenWork.
private struct ProxyViewControllerStartWork: @unchecked Sendable {
    let controller: SdkProxyViewController

    func start() {
        controller.start()
    }

    func stop() {
        controller.stop()
    }
}

/// Closes `controller` on `queue`, through the device that opened it, as
/// DnsLookupsStore closes its controller. Close stops it.
private func closeProxyViewController(
    _ controller: SdkProxyViewController,
    device: SdkDeviceRemote?,
    on queue: DispatchQueue
) {
    let work = ProxyViewControllerCloseWork(controller: controller, device: device)
    closeOnDeviceWorkQueue(queue, []) {
        work.run()
    }
}

/// Unchecked, as ProxyViewControllerOpenWork.
private struct ProxyViewControllerCloseWork: @unchecked Sendable {
    let controller: SdkProxyViewController
    let device: SdkDeviceRemote?

    func run() {
        if let device {
            device.close(controller)
        } else {
            controller.close()
        }
    }
}

/// A tapped join notification's link (urnetwork://hotspot-proxy/devices?...,
/// which the sdk's ParseHotspotProxyDevicesLink accepts), held twice: until a
/// tab view opens the Hotspot proxy screen (MainTabView,
/// MainNavigationSplitView), and until the screen's controller opens the link
/// (HotspotProxyStore.openPendingLink). A cold launch from the notification
/// lands there too. On iPhone and iPad the tunnel extension posted it.
@MainActor
final class HotspotProxyLinks: ObservableObject {

    static let shared = HotspotProxyLinks()

    /// a tab view opens the screen
    @Published private(set) var pendingScreen = false
    /// the screen's controller opens the link
    @Published private(set) var pendingLink: String? = nil

    func open(_ link: String) {
        pendingLink = link
        pendingScreen = true
    }

    func consumeScreen() -> Bool {
        guard pendingScreen else { return false }
        pendingScreen = false
        return true
    }

    func consumeLink() -> String? {
        guard let link = pendingLink else { return nil }
        pendingLink = nil
        return link
    }
}
