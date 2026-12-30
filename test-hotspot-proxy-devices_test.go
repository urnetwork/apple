package main

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The hotspot proxy's devices on iPhone, iPad and Mac (sdk PROXY-DEVICES.md,
// owner request 2026-12-05): the screen's decisions, the device sheet and its
// Disconnect confirmation, the notify switch, and the join notification, which
// exactly one process posts per platform (the tunnel extension on iPhone and
// iPad, the app on the Mac). The pure files are compiled on their own with
// swiftc and a driver; the store, the view, the posters and their wiring need
// the SDK and SwiftUI, so they are read from their sources. No Xcode runs here.
// Run: GOWORK=off go test -count=1 test-hotspot-proxy-devices_test.go

func hotspotProxyDevicesRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

func hotspotProxyDevicesRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(hotspotProxyDevicesRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The part of text from `from` up to the first `to` after it; fatal when
// either is missing, so a contract cannot pass on an empty slice.
func hotspotProxyDevicesBetween(t *testing.T, where, text, from, to string) string {
	t.Helper()
	start := strings.Index(text, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	part := text[start:]
	end := strings.Index(part[len(from):], to)
	if end < 0 {
		t.Fatalf("%s has nothing after %q up to %q", where, from, to)
	}
	return part[:len(from)+end]
}

// Each part appears in text, after the one before it.
func hotspotProxyDevicesInOrder(t *testing.T, where, text string, parts ...string) {
	t.Helper()
	at := 0
	for _, part := range parts {
		i := strings.Index(text[at:], part)
		if i < 0 {
			t.Fatalf("%s does not have %q after %q:\n%s", where, part, text[:at], text)
		}
		at += i + len(part)
	}
}

// One bounded command in its own process group, so a hung compiler or
// program cannot outlive the test.
func hotspotProxyDevicesRun(t *testing.T, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// Compiles the app sources `rels` with `driver` as main.swift and runs it.
func hotspotProxyDevicesDrive(t *testing.T, driver string, rels ...string) string {
	t.Helper()
	root := hotspotProxyDevicesRoot(t)
	tmp := t.TempDir()
	mainFile := filepath.Join(tmp, "main.swift")
	if err := os.WriteFile(mainFile, []byte(driver), 0600); err != nil {
		t.Fatal(err)
	}
	args := []string{"swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(tmp, "module-cache")}
	for _, rel := range rels {
		args = append(args, filepath.Join(root, rel))
	}
	binary := filepath.Join(tmp, "driver")
	args = append(args, mainFile, "-o", binary)
	hotspotProxyDevicesRun(t, "/usr/bin/xcrun", args...)
	return hotspotProxyDevicesRun(t, binary)
}

const (
	hotspotProxyDevicesPresentation = "app/network/Shared/HotspotProxy/HotspotProxyDevices.swift"
	hotspotProxyDevicesNotice       = "app/network/Shared/HotspotProxy/HotspotProxyJoinNotice.swift"
	hotspotProxyDevicesStore        = "app/network/Shared/HotspotProxy/HotspotProxyStore.swift"
	hotspotProxyDevicesMacNotifier  = "app/network/Shared/HotspotProxy/HotspotProxyJoinNotifier.swift"
	hotspotProxyDevicesView         = "app/network/Shared/Views/HotspotProxyView.swift"
	hotspotProxyDevicesExtNotifier  = "app/extension/TunnelHotspotProxyJoinNotifier.swift"
	hotspotProxyDevicesProvider     = "app/extension/PacketTunnelProvider.swift"
	hotspotProxyDevicesRateFormat   = "app/network/Shared/Utilities/RateFormatUtils.swift"
)

// What shows when: the sections only while the proxy is on, the count and
// "N of M devices" at the limit, the empty state, Blocked devices only with
// a block, the enabled states, a row's text and its rate only while it moves
// data, the device sheet's confirmation, and the switches' hold of a tap.
func TestHotspotProxyDevicesScreen(t *testing.T) {
	output := hotspotProxyDevicesDrive(t, hotspotProxyDevicesScreenDriver,
		hotspotProxyDevicesRateFormat, hotspotProxyDevicesPresentation)
	if output != "hotspot proxy devices: 71 checks passed\n" {
		t.Fatalf("unexpected driver result: %q", output)
	}
}

const hotspotProxyDevicesScreenDriver = `var checks = 0
func check(_ condition: Bool, _ what: String) {
    precondition(condition, what)
    checks += 1
}

// a synthetic clock, unix milliseconds, and documentation addresses
let t0: Int64 = 1_000_000_000_000
func device(_ address: String, name: String? = nil, firstSeen: Int64 = 0, up: Int64 = 0, down: Int64 = 0, rateUp: Int64 = 0, rateDown: Int64 = 0) -> HotspotProxyDeviceModel {
    HotspotProxyDeviceModel(id: address, displayName: name ?? address, address: address, firstSeenTime: firstSeen, bytesUp: up, bytesDown: down, rateUp: rateUp, rateDown: rateDown)
}

let on = HotspotProxyScreenProxy(available: true, enabled: true, notRunning: false)
let off = HotspotProxyScreenProxy(available: true, enabled: false, notRunning: false)
let away = HotspotProxyScreenProxy(available: true, enabled: true, notRunning: true)
let none = HotspotProxyScreenProxy()

let a = device("192.0.2.20", name: "Laptop", firstSeen: t0 - 42_000)
let b = device("192.0.2.21")
var model = HotspotProxyDevicesModel()
model.connected = [a, b]
model.deviceCount = 2
model.maxDeviceCount = 64
model.blocked = [HotspotProxyBlockedDeviceModel(id: "192.0.2.30", displayName: "192.0.2.30", address: "192.0.2.30")]
model.totalBytesUp = 1024
model.totalBytesDown = 2 * 1024 * 1024
let empty = HotspotProxyDevicesModel()
var noBlocks = model
noBlocks.blocked = []

// the sections show only while the proxy is on
check(HotspotProxyDevicesScreen(proxy: on, devices: model).sectionsShown, "the sections show while the proxy is on")
check(!HotspotProxyDevicesScreen(proxy: off, devices: model).sectionsShown, "and hide while it is off")
check(!HotspotProxyDevicesScreen(proxy: off, devices: model).blockedShown, "the blocked list with them")
check(!HotspotProxyDevicesScreen(proxy: off, devices: empty).emptyShown, "and the empty state")

// the count, and N of M at the limit
check(HotspotProxyDeviceCount(count: 2, max: 64) == .count(2), "the plain count below the limit")
check(HotspotProxyDeviceCount(count: 64, max: 64) == .full(count: 64, max: 64), "N of M at the limit")
check(HotspotProxyDeviceCount(count: 65, max: 64) == .full(count: 65, max: 64), "and past it")
check(HotspotProxyDeviceCount(count: 63, max: 64) == .count(63), "not one short of it")
check(HotspotProxyDeviceCount(count: 0, max: 0) == .count(0), "no limit before the controller answers")
check(HotspotProxyDevicesScreen(proxy: on, devices: model).count == .count(2), "the controller's count")

// the empty state
check(HotspotProxyDevicesScreen(proxy: on, devices: empty).emptyShown, "No devices connected with none")
check(!HotspotProxyDevicesScreen(proxy: on, devices: model).emptyShown, "not with devices")

// Blocked devices, only with a block
check(HotspotProxyDevicesScreen(proxy: on, devices: model).blockedShown, "Blocked devices with a block")
check(!HotspotProxyDevicesScreen(proxy: on, devices: noBlocks).blockedShown, "hidden with none")

// the enabled states
check(HotspotProxyDevicesScreen(proxy: on, devices: model).actionsAvailable, "the actions with a running proxy")
check(!HotspotProxyDevicesScreen(proxy: away, devices: model).actionsAvailable, "none while the process that runs it is away")
check(!HotspotProxyDevicesScreen(proxy: none, devices: model).actionsAvailable, "none without a proxy")
check(HotspotProxyDevicesScreen(proxy: away, devices: model).notifySwitchEnabled, "the notify switch while it is away: the remote queues it")
check(!HotspotProxyDevicesScreen(proxy: none, devices: model).notifySwitchEnabled, "not without a proxy")

// the session's data usage
let usage = HotspotProxyDevicesScreen(proxy: on, devices: model).dataUsage
check(usage == "↑ 1.00 KiB ↓ 2.00 MiB", "data usage: \(usage)")

// a row: the name, the address and how long, the data, and the rate only
// while it moves data
let row = HotspotProxyDeviceRow(device("192.0.2.20", name: "Laptop", firstSeen: t0 - 42_000, up: 1024), nowMillis: t0)
check(row.title == "Laptop", "the name")
check(row.subtitle == "192.0.2.20 · 42s", "the address and seconds: \(row.subtitle)")
check(row.usage == "↑ 1.00 KiB ↓ 0 B", "the data: \(row.usage)")
check(row.rate == nil, "no rate while it moves nothing")
let minutes = HotspotProxyDeviceRow(device("192.0.2.20", firstSeen: t0 - 24 * 60_000 - 5_000), nowMillis: t0)
check(minutes.subtitle == "192.0.2.20 · 24m", "minutes: \(minutes.subtitle)")
let hours = HotspotProxyDeviceRow(device("192.0.2.20", firstSeen: t0 - (3 * 3600 + 24 * 60 + 9) * 1000), nowMillis: t0)
check(hours.subtitle == "192.0.2.20 · 3h 24m", "hours: \(hours.subtitle)")
let unknown = HotspotProxyDeviceRow(device("192.0.2.21"), nowMillis: t0)
check(unknown.subtitle == "192.0.2.21", "no join time, no duration: \(unknown.subtitle)")
let ahead = HotspotProxyDeviceRow(device("192.0.2.21", firstSeen: t0 + 5_000), nowMillis: t0)
check(ahead.subtitle == "192.0.2.21 · 0s", "a join time ahead of the clock is just now: \(ahead.subtitle)")
let moving = HotspotProxyDeviceRow(device("192.0.2.22", rateUp: 1536), nowMillis: t0)
check(moving.rate?.up == "↑ 1.50 KiB/s", "the rate up: \(String(describing: moving.rate))")
check(moving.rate?.down == "↓ 0 B/s", "and down")
let down = HotspotProxyDeviceRow(device("192.0.2.22", rateDown: 2 * 1024 * 1024), nowMillis: t0)
check(down.rate?.down == "↓ 2.00 MiB/s", "a rate down alone shows too")

// the device sheet and its confirmation: Disconnect asks first, Cancel goes
// back, only the confirm disconnects, once, with the device's id
var sheet = HotspotProxyDeviceSheet()
sheet.open(a, actionsAvailable: false)
check(sheet.device == nil, "no sheet while the actions are away")
sheet.open(a, actionsAvailable: true)
check(sheet.device == a && !sheet.confirming, "a row opens its sheet")
sheet.requestDisconnect()
check(sheet.confirming && sheet.device == a, "Disconnect on the sheet asks first")
sheet.cancelDisconnect()
check(!sheet.confirming && sheet.device == a, "Cancel goes back to the sheet")
sheet.requestDisconnect()
check(sheet.confirmDisconnect(b) == nil, "a confirm for another device disconnects nothing")
check(sheet.confirming && sheet.device == a, "and leaves this one's confirmation")
check(sheet.confirmDisconnect(a) == a.id, "the confirm disconnects the device it names")
check(sheet.device == nil && !sheet.confirming, "and closes the sheet")
check(sheet.confirmDisconnect(a) == nil, "once")
sheet.open(a, actionsAvailable: true)
sheet.requestDisconnect()
sheet.cancelDisconnect()
check(sheet.confirmDisconnect(a) == a.id, "the confirm holds when its dismissal reached the sheet first")
sheet.open(a, actionsAvailable: true)
sheet.requestDisconnect()
sheet.connectedChanged([b])
check(sheet.device == nil && !sheet.confirming, "a sheet whose device left closes, its confirmation with it")
check(sheet.confirmDisconnect(a) == nil, "and its confirm disconnects nothing")
sheet.open(a, actionsAvailable: true)
sheet.connectedChanged([a, b])
check(sheet.device == a, "a sheet whose device stays stays open")
let rename = sheet.rename("Work laptop")
check(rename?.deviceId == a.id && rename?.label == "Work laptop", "Rename writes the label")
check(sheet.device == nil, "and closes the sheet")
check(sheet.rename("Phone") == nil, "a closed sheet renames nothing")
sheet.open(a, actionsAvailable: true)
sheet.dismiss()
check(sheet.device == nil && sheet.confirmDisconnect(a) == nil, "Cancel on the sheet closes it, nothing written")

// a switch shows a tap at once and holds it until an answer agrees
var toggle = HotspotProxySwitch()
check(!toggle.on, "off until the controller answers")
toggle.answered(true)
check(toggle.on, "the controller's answer shows")
toggle.tapped(false)
check(!toggle.on, "a tap shows at once")
toggle.answered(true)
check(!toggle.on, "an answer read before the tap landed does not turn it back")
toggle.answered(false)
check(!toggle.on && toggle.held == nil, "the agreeing answer releases the tap")
toggle.answered(true)
check(toggle.on, "and the answers are followed again")
toggle.reset()
check(!toggle.on && toggle.held == nil, "reset")

// a link's device first, marked: connected or blocked
var focused = model
focused.focusDeviceId = b.id
let focusedScreen = HotspotProxyDevicesScreen(proxy: on, devices: focused)
check(focusedScreen.connectedRows.map(\.id) == [b.id, a.id], "the device a link named first")
check(focusedScreen.isFocused(b.id) && !focusedScreen.isFocused(a.id), "and marked, alone")
check(HotspotProxyDevicesScreen(proxy: on, devices: model).connectedRows.map(\.id) == [a.id, b.id], "with no focus, the order they joined")
check(!HotspotProxyDevicesScreen(proxy: on, devices: model).isFocused(""), "no focus marks nothing")
var blockedFocus = model
blockedFocus.blocked = [HotspotProxyBlockedDeviceModel(id: "192.0.2.30"), HotspotProxyBlockedDeviceModel(id: "192.0.2.31")]
blockedFocus.focusDeviceId = "192.0.2.31"
let blockedFocusScreen = HotspotProxyDevicesScreen(proxy: on, devices: blockedFocus)
check(blockedFocusScreen.blockedRows.map(\.id) == ["192.0.2.31", "192.0.2.30"], "a blocked device a link named first")
check(blockedFocusScreen.connectedRows.map(\.id) == [a.id, b.id], "and the connected ones in their order")
var gone = model
gone.focusDeviceId = "192.0.2.99"
check(HotspotProxyDevicesScreen(proxy: on, devices: gone).connectedRows.map(\.id) == [a.id, b.id], "a focus that left changes no order")

// the line under the notify switch: the controller's answer, while the
// switch shows on
var blocked = model
blocked.notificationsBlocked = true
check(HotspotProxyDevicesScreen(proxy: on, devices: blocked).notificationsBlockedShown(notifyOn: true), "the line while the controller says notifications are blocked")
check(!HotspotProxyDevicesScreen(proxy: on, devices: blocked).notificationsBlockedShown(notifyOn: false), "not once the switch shows off")
check(!HotspotProxyDevicesScreen(proxy: on, devices: model).notificationsBlockedShown(notifyOn: true), "not while they are allowed")
check(!HotspotProxyDevicesScreen(proxy: off, devices: blocked).notificationsBlockedShown(notifyOn: true), "not while the proxy is off")

// what the app reports of the system's permission: with the switch on and
// the user not asked, ask first
check(HotspotProxySystemNotifications(notifyOn: true, authorization: .notDetermined) == .ask, "the switch on, not asked yet: ask")
check(HotspotProxySystemNotifications(notifyOn: false, authorization: .notDetermined) == .report(allowed: true), "the switch off, not asked yet: nothing blocked, the switch asks")
check(HotspotProxySystemNotifications(notifyOn: true, authorization: .denied) == .report(allowed: false), "denied")
check(HotspotProxySystemNotifications(notifyOn: false, authorization: .denied) == .report(allowed: false), "denied with the switch off too")
check(HotspotProxySystemNotifications(notifyOn: true, authorization: .allowed) == .report(allowed: true), "allowed")

print("hotspot proxy devices: \(checks) checks passed")
`

// One notification per join whose Notify is true, tagged with the event's tag
// and carrying its link for the tap; none for a leave or a join the sdk does
// not notify (the setting off, or a rejoin); and the Mac's follower of the
// signed-in device, which listens to one device at a time, so a replaced
// device's listener never posts a join twice.
func TestHotspotProxyJoinNotices(t *testing.T) {
	output := hotspotProxyDevicesDrive(t, hotspotProxyJoinNoticesDriver, hotspotProxyDevicesNotice)
	if output != "hotspot proxy join notices: 27 checks passed\n" {
		t.Fatalf("unexpected driver result: %q", output)
	}
}

const hotspotProxyJoinNoticesDriver = `var checks = 0
func check(_ condition: Bool, _ what: String) {
    precondition(condition, what)
    checks += 1
}

// the notice of one event: a join whose Notify is true, the sdk's answer
// (the setting at the join, false for a rejoin)
let tag = "hotspot-proxy-device:192.0.2.20"
let link = "urnetwork://hotspot-proxy/devices?device_id=192.0.2.20"
let joined = HotspotProxyJoinNotice(joined: true, notify: true, tag: tag, link: link, deviceId: "192.0.2.20", displayName: "Laptop")!
check(joined.identifier == tag, "tagged with the event's tag")
check(joined.deviceName == "Laptop", "named as the screen names it")
check(joined.link == link, "carrying the event's link")
check(joined.userInfo == ["link": link], "in its userInfo, for the tap")
check(HotspotProxyJoinNotice.link(userInfo: ["link": link]) == link, "which the tap reads back")
check(HotspotProxyJoinNotice.link(userInfo: ["kind": "reengage_reminder"]) == nil, "another notification carries none")
check(HotspotProxyJoinNotice(joined: false, notify: true, tag: tag, link: link, deviceId: "192.0.2.20", displayName: "Laptop") == nil, "a leave posts none")
check(HotspotProxyJoinNotice(joined: true, notify: false, tag: tag, link: link, deviceId: "192.0.2.20", displayName: "Laptop") == nil, "a join the sdk does not notify posts none: the setting off, or a rejoin")
check(HotspotProxyJoinNotice(joined: true, notify: true, tag: "", link: link, deviceId: "192.0.2.20", displayName: "Laptop") == nil, "an event without a tag posts none")
check(HotspotProxyJoinNotice(joined: true, notify: true, tag: "hotspot-proxy-device:192.0.2.21", link: link, deviceId: "192.0.2.21", displayName: "")?.deviceName == "192.0.2.21", "a device without a name is named by its id")
let again = HotspotProxyJoinNotice(joined: true, notify: true, tag: tag, link: link, deviceId: "192.0.2.20", displayName: "Work laptop")!
check(again.identifier == joined.identifier, "a device that joins again replaces its notification")
let other = HotspotProxyJoinNotice(joined: true, notify: true, tag: "hotspot-proxy-device:192.0.2.21", link: link, deviceId: "192.0.2.21", displayName: "Phone")!
check(other.identifier != joined.identifier, "another device's stands beside it")

// the follower
final class Device {
    let name: String
    init(_ name: String) {
        self.name = name
    }
}
var listens: [String] = []
var stops: [String] = []
var delivers: [String: (HotspotProxyJoinNotice) -> Void] = [:]
var posted: [String] = []
var onListen: ((String) -> Void)? = nil
let follower = HotspotProxyJoinFollower<Device>(
    listen: { device, deliver in
        listens.append(device.name)
        delivers[device.name] = deliver
        onListen?(device.name)
        return {
            stops.append(device.name)
        }
    },
    post: { notice in
        posted.append(notice.identifier)
    }
)
let a = Device("a")
let b = Device("b")
follower.follow(a)
check(listens == ["a"], "a device is listened to")
delivers["a"]!(joined)
check(posted == [joined.identifier], "a join posts one notification")
delivers["a"]!(other)
check(posted == [joined.identifier, other.identifier], "each join posts its own")
follower.follow(a)
check(listens == ["a"] && stops.isEmpty, "following the same device again changes nothing")
follower.follow(b)
check(stops == ["a"], "a replaced device is stopped")
check(listens == ["a", "b"], "and the next listened to")
delivers["a"]!(joined)
check(posted.count == 2, "the replaced device's listener posts nothing")
delivers["b"]!(joined)
check(posted.count == 3, "the current one's posts")
follower.follow(nil)
check(stops == ["a", "b"], "a sign out stops the device")
delivers["b"]!(joined)
check(posted.count == 3, "and its listener posts nothing")

// a follow that comes while a listener starts, as from another thread
let c = Device("c")
let d = Device("d")
onListen = { name in
    if name == "c" {
        onListen = nil
        follower.follow(d)
    }
}
follower.follow(c)
check(listens == ["a", "b", "c", "d"], "both are listened to")
check(stops == ["a", "b", "c"], "the listener of the device followed past is stopped")
delivers["c"]!(joined)
check(posted.count == 3, "and posts nothing")
delivers["d"]!(joined)
check(posted.count == 4, "the newer one posts")
follower.follow(nil)
check(stops == ["a", "b", "c", "d"], "and is stopped at the sign out")

print("hotspot proxy join notices: \(checks) checks passed")
`

// The store opens the sdk's ProxyViewController on the device work queue,
// reads every getter on each change, starts it only while the app presents
// the screen, and closes it through the device; each action reaches the
// controller, Disconnect only from the confirmation; the notify switch writes
// the setting and asks for permission when turned on.
func TestHotspotProxyDevicesStoreWiring(t *testing.T) {
	store := hotspotProxyDevicesRead(t, hotspotProxyDevicesStore)

	open := hotspotProxyDevicesBetween(t, "ProxyViewControllerOpenWork", store,
		"private struct ProxyViewControllerOpenWork", "\n}\n")
	if !strings.Contains(open, "device.openProxyViewController()") {
		t.Fatalf("the open work no longer opens the controller on the device:\n%s", open)
	}
	storeOpen := hotspotProxyDevicesBetween(t, "HotspotProxyStore.open", store, "private func open()", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyStore.open", storeOpen,
		"ProxyViewControllerOpenWork(device: device)", "readOnDeviceWorkQueue(deviceWorkQueue, work.run)",
		"self.generation == generation", "closeProxyViewController(controller, device: device, on: deviceWorkQueue)",
		"self.adopt(controller)")
	closeWork := hotspotProxyDevicesBetween(t, "ProxyViewControllerCloseWork", store,
		"private struct ProxyViewControllerCloseWork", "\n}\n")
	if !strings.Contains(closeWork, "device.close(controller)") {
		t.Fatalf("the controller no longer closes through the device that opened it:\n%s", closeWork)
	}
	closeOn := hotspotProxyDevicesBetween(t, "closeProxyViewController", store,
		"private func closeProxyViewController(", "\n}\n")
	if !strings.Contains(closeOn, "closeOnDeviceWorkQueue(queue, [])") {
		t.Fatalf("the controller no longer closes on the device work queue:\n%s", closeOn)
	}

	adopt := hotspotProxyDevicesBetween(t, "HotspotProxyStore.adopt", store, "private func adopt(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyStore.adopt", adopt,
		"controller.add(ProxyDevicesListener", "self.generation == generation", "self.update()",
		"updateStarted()", "update()", "reportSystemNotifications()", "openPendingLink()")
	started := hotspotProxyDevicesBetween(t, "HotspotProxyStore.updateStarted", store,
		"private func updateStarted()", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyStore.updateStarted", started,
		"let start = presentationActive", "deviceWorkQueue.async", "work.start()", "work.stop()")

	reads := hotspotProxyDevicesBetween(t, "HotspotProxyDevicesModel.init", store,
		"init(_ controller: SdkProxyViewController)", "\n    }\n")
	for _, getter := range []string{"controller.getDevices()", "controller.getBlockedDevices()",
		"controller.getDeviceCount()", "controller.getMaxDeviceCount()", "controller.getTotalBytesUp()",
		"controller.getTotalBytesDown()", "controller.getNotifyOnJoin()", "controller.getFocusDeviceId()",
		"controller.getNotificationsBlocked()"} {
		if !strings.Contains(reads, getter) {
			t.Errorf("a read of the controller no longer has %s", getter)
		}
	}
	update := hotspotProxyDevicesBetween(t, "HotspotProxyStore.update", store, "private func update()", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyStore.update", update,
		"controller.getStatus()", "HotspotProxyDevicesModel(controller)",
		"nextProxySwitch.answered(nextStatus.enabled)", "nextNotifySwitch.answered(nextDevices.notifyOnJoin)",
		"nextDeviceSheet.connectedChanged(nextDevices.connected)")
	if !strings.Contains(store, "errorId == SdkHotspotProxyErrorNotRunning") {
		t.Error("the status no longer reads the sdk's not-running id")
	}

	for signature, order := range map[string][]string{
		"func setEnabled(_ enabled: Bool)":     {"proxySwitch.tapped(enabled)", "controller.setEnabled(enabled)"},
		"func regenerateCredentials()":         {"controller?.regenerateCredentials()"},
		"func setNotifyOnJoin(_ on: Bool)":     {"notifySwitch.tapped(on)", "controller.setNotifyOnJoin(on)", "if on {", "reportSystemNotifications()"},
		"func openDevice(":                     {"deviceSheet.open(device, actionsAvailable: screen.actionsAvailable)"},
		"func requestDisconnect()":             {"deviceSheet.requestDisconnect()"},
		"func confirmDisconnect(":              {"deviceSheet.confirmDisconnect(presented)", "controller?.disconnectDevice(deviceId)"},
		"func renameDevice(":                   {"deviceSheet.rename(label)", "controller?.setDeviceLabel(rename.deviceId, label: rename.label)"},
		"func allow(":                          {"guard screen.actionsAvailable", "controller?.allowDevice(blocked.id)"},
		"func setPresentationActive(_ active:": {"presentationActive = active", "updateStarted()", "if active {", "reportSystemNotifications()"},
		"func reportSystemNotifications()":     {"guard controller != nil", "let notifyOn = notifySwitch.on", "self.generation == generation", "self.controller?.setSystemNotificationsAllowed(allowed)", "getNotificationSettings", "case .notDetermined:", "case .denied:", "HotspotProxySystemNotifications(notifyOn: notifyOn, authorization: authorization)", "case .ask:", "requestAuthorization(", "report(granted)", "case .report(let allowed):", "report(allowed)"},
		"func openPendingLink()":               {"HotspotProxyLinks.shared.consumeLink()", "controller.openLink(link)"},
	} {
		body := hotspotProxyDevicesBetween(t, "HotspotProxyStore", store, signature, "\n    }\n")
		hotspotProxyDevicesInOrder(t, signature, body, order...)
	}
	requestDisconnect := hotspotProxyDevicesBetween(t, "HotspotProxyStore", store, "func requestDisconnect()", "\n    }\n")
	if strings.Contains(requestDisconnect, "controller") {
		t.Fatalf("Disconnect on the sheet must only ask:\n%s", requestDisconnect)
	}

	// the controller's Disconnect is made in one place in the app: the confirm
	appSources := hotspotProxyDevicesSwiftSources(t, "app/network")
	count := 0
	for rel, source := range appSources {
		if n := strings.Count(source, ".disconnectDevice("); n != 0 {
			count += n
			if rel != hotspotProxyDevicesStore {
				t.Errorf("%s disconnects a hotspot proxy device", rel)
			}
		}
	}
	if count != 1 {
		t.Errorf("the app disconnects a hotspot proxy device in %d places, want 1: the confirm", count)
	}
}

// The view draws the decisions and their strings, in the interface's order;
// the device sheet's Disconnect only asks, and only the confirmation's
// Disconnect confirms. Every literal is a key of the string catalog, in every
// language the catalog carries.
func TestHotspotProxyDevicesViewWiring(t *testing.T) {
	view := hotspotProxyDevicesRead(t, hotspotProxyDevicesView)

	hotspotProxyDevicesInOrder(t, "HotspotProxyView", view,
		`Text("Share with hotspot devices")`, "if store.proxySwitch.on {", `text: "New password"`,
		"if screen.sectionsShown {", "devicesSections(screen)")
	sections := hotspotProxyDevicesBetween(t, "HotspotProxyView.devicesSections", view,
		"private func devicesSections(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "devicesSections", sections,
		"connectedDevices(screen", `Text("Data usage")`, "Text(verbatim: screen.dataUsage)",
		"if screen.blockedShown {", "blockedDevices(screen)",
		"get: { store.notifySwitch.on }", "set: { store.setNotifyOnJoin($0) }",
		"isEnabled: screen.notifySwitchEnabled", `Text("Notify when a device joins")`,
		`Text("Get a notification when a device starts using your proxy.")`)
	connected := hotspotProxyDevicesBetween(t, "HotspotProxyView.connectedDevices", view,
		"private func connectedDevices(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "connectedDevices", connected,
		`Text("Connected devices")`, "deviceCount(screen.count)", "if screen.emptyShown {",
		`Text("No devices connected")`, "ForEach(screen.connectedRows)",
		"HotspotProxyDeviceRow(device, nowMillis: nowMillis)", "focused: screen.isFocused(device.id)")
	count := hotspotProxyDevicesBetween(t, "HotspotProxyView.deviceCount", view,
		"private func deviceCount(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "deviceCount", count,
		"case .count(let count):", `Text(verbatim: "\(count)")`,
		"case .full(let count, let max):", `Text("\(count) of \(max) devices")`)
	row := hotspotProxyDevicesBetween(t, "HotspotProxyView.deviceRow", view, "private func deviceRow(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "deviceRow", row,
		"Text(verbatim: row.title)", "Text(verbatim: row.subtitle)", "Text(verbatim: row.usage)",
		"if let rate = row.rate {", ".overlay(focusMark(focused))", "store.openDevice(device)")
	blocked := hotspotProxyDevicesBetween(t, "HotspotProxyView.blockedDevices", view,
		"private func blockedDevices(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "blockedDevices", blocked,
		`Text("Blocked devices")`, "ForEach(screen.blockedRows)",
		`label: String(localized: "Allow"), isEnabled: screen.actionsAvailable`, "store.allow(blocked)", "focusMark(screen.isFocused(blocked.id))",
		`Text("A blocked device that gets a new address can connect again.")`)

	// the sheet: Disconnect asks, the confirmation's Disconnect confirms
	sheet := hotspotProxyDevicesBetween(t, "HotspotProxyDeviceSheetView", view,
		"struct HotspotProxyDeviceSheetView: View {", "\n}\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyDeviceSheetView", sheet,
		"TextField(text: $label", `Text("Rename")`, ".onSubmit(rename)", `text: "Rename"`, "action: rename",
		"Button(role: .destructive) {", "store.requestDisconnect()", `Text("Disconnect")`,
		"store.dismissDevice()", `Text("Cancel")`,
		`.confirmationDialog(`, `Text("Disconnect \(device.displayName)? It can't reconnect until you allow it.")`,
		"get: { store.deviceSheet.confirming }", "store.cancelDisconnect()", "presenting: device",
		"Button(role: .destructive) {", "store.confirmDisconnect(presented)", `Text("Disconnect")`,
		"Button(role: .cancel) {", "store.cancelDisconnect()", `Text("Cancel")`)
	// the return key and the button do the same: the name is saved, and the
	// text kept for a closed sheet (SheetDrafts) is dropped
	rename := hotspotProxyDevicesBetween(t, "HotspotProxyDeviceSheetView.rename", sheet, "private func rename() {", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "rename", rename, "SheetDrafts.shared.clear(draftName)", "store.renameDevice(label)")
	if n := strings.Count(view, "confirmDisconnect("); n != 1 {
		t.Errorf("the view confirms a disconnect in %d places, want 1: the confirmation's Disconnect", n)
	}
	presenting := hotspotProxyDevicesBetween(t, "HotspotProxyView", view, ".sheet(\n", "HotspotProxyDeviceSheetView(store: store, device: device)")
	hotspotProxyDevicesInOrder(t, "the device sheet's presentation", presenting,
		"get: { store.deviceSheet.device }", "store.dismissDevice()")
	hotspotProxyDevicesInOrder(t, "HotspotProxyView", view,
		".onAppear {", "store.setPresentationActive(presentationActive)", "attach()",
		".onChange(of: presentationActive)", "store.setPresentationActive(active)",
		".onDisappear {", "store.reset()")

	// apple keys a string by its literal: each is the catalog's, translated
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(hotspotProxyDevicesRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{
		"Connected devices",
		"No devices connected",
		"%lld of %lld devices",
		"Data usage",
		"Blocked devices",
		"Disconnect",
		"Disconnect %@? It can't reconnect until you allow it.",
		"Allow",
		"A blocked device that gets a new address can connect again.",
		"Rename",
		"Notify when a device joins",
		"Get a notification when a device starts using your proxy.",
		"Device joined your proxy",
		"%@ is using your hotspot proxy.",
		"Notifications are off for URnetwork. Turn them on in Settings to be told when a device joins.",
		"Open Settings",
		"Cancel",
		"%llds",
		"%lldm",
		"%1$lldh %2$lldm",
	} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("Localizable.xcstrings has no %q", key)
			continue
		}
		for _, locale := range []string{"ar", "de", "es", "fa", "fr", "he", "ja", "ko", "pt-BR", "ru", "tr", "uk", "zh-Hans", "zh-HK"} {
			if _, ok := entry.Localizations[locale]; !ok {
				t.Errorf("Localizable.xcstrings has %q without %s", key, locale)
			}
		}
	}
	duration := hotspotProxyDevicesRead(t, hotspotProxyDevicesPresentation)
	for _, literal := range []string{`String(localized: "%1$lldh %2$lldm")`, `String(localized: "%lldm")`, `String(localized: "%llds")`} {
		if !strings.Contains(duration, literal) {
			t.Errorf("HotspotProxyDevices.swift no longer formats with %s", literal)
		}
	}
}

// Exactly one process posts each join: the tunnel extension on iPhone and
// iPad, listening before the proxy starts and closed with the device; the app
// on the Mac, following the signed-in device for its life. The app's own
// foreground presentation shows it.
func TestHotspotProxyJoinNotificationPosters(t *testing.T) {
	// iPhone and iPad: the extension's notifier, iOS only
	ext := hotspotProxyDevicesRead(t, hotspotProxyDevicesExtNotifier)
	if !hotspotProxyDevicesWrappedIn(ext, "#if os(iOS)") {
		t.Fatal("TunnelHotspotProxyJoinNotifier.swift must be iOS only: the Mac's app posts there")
	}
	hotspotProxyDevicesInOrder(t, "TunnelHotspotProxyJoinNotifier.start", ext,
		"func start()", "device.add(TunnelHotspotProxyDeviceEventListener", "HotspotProxyJoinNotice(event)", "Self.post(notice)")
	hotspotProxyDevicesInOrder(t, "TunnelHotspotProxyJoinNotifier.post", ext,
		"static func post(_ notice: HotspotProxyJoinNotice)",
		`localizedUserNotificationString(forKey: "Device joined your proxy"`,
		`forKey: "%@ is using your hotspot proxy."`, "arguments: [notice.deviceName]",
		"content.userInfo = notice.userInfo",
		"UNNotificationRequest(identifier: notice.identifier")
	hotspotProxyDevicesInOrder(t, "the extension's event", ext,
		"joined: event.eventType == SdkHotspotProxyDeviceEventJoined", "notify: event.notify",
		"tag: event.notificationTag", "link: event.link",
		`deviceId: event.device?.deviceId ?? ""`, `displayName: event.device?.displayName ?? ""`)

	provider := hotspotProxyDevicesRead(t, hotspotProxyDevicesProvider)
	if n := strings.Count(provider, "TunnelHotspotProxyJoinNotifier("); n != 1 {
		t.Fatalf("PacketTunnelProvider makes %d join notifiers, want 1, with its device", n)
	}
	start := hotspotProxyDevicesBetween(t, "PacketTunnelProvider", provider,
		"#if os(iOS)\n        // The hotspot proxy's join notification", "_ = HotspotStartHotspotProxy(device)")
	hotspotProxyDevicesInOrder(t, "the notifier before the proxy", start,
		"let hotspotProxyJoinNotifier = TunnelHotspotProxyJoinNotifier(device: device)",
		"hotspotProxyJoinNotifier.start()", "#endif",
		"let startupCleanup = TunnelStartupCleanup {", "#if os(iOS)", "hotspotProxyJoinNotifier.close()", "#endif",
		"device.close()")

	// the Mac: the app's notifier, macOS only, following the device
	mac := hotspotProxyDevicesRead(t, hotspotProxyDevicesMacNotifier)
	if !hotspotProxyDevicesWrappedIn(mac, "#if os(macOS)") {
		t.Fatal("HotspotProxyJoinNotifier.swift must be macOS only: the tunnel extension posts on iPhone and iPad")
	}
	hotspotProxyDevicesInOrder(t, "HotspotProxyJoinNotifier", mac,
		"HotspotProxyJoinFollower(", "deviceWorkQueue.async {", "listening.start()",
		"deviceWorkQueue.async {", "listening.stop()",
		"post: HotspotProxyJoinNotifier.post",
		"func follow(_ device: SdkDeviceRemote?)", "follower.follow(device)",
		".authorized, .provisional",
		`String(localized: "Device joined your proxy")`,
		`String(format: String(localized: "%@ is using your hotspot proxy."), notice.deviceName)`,
		"content.userInfo = notice.userInfo",
		"UNNotificationRequest(identifier: notice.identifier",
		"device.add(HotspotProxyDeviceEventListener",
		"joined: event.eventType == SdkHotspotProxyDeviceEventJoined", "notify: event.notify",
		"tag: event.notificationTag", "link: event.link",
		`deviceId: event.device?.deviceId ?? ""`)
	app := hotspotProxyDevicesRead(t, "app/network/NetworkApp.swift")
	declaration := hotspotProxyDevicesBetween(t, "NetworkApp", app,
		"@StateObject private var menuBarTransportDelayStore", "#endif")
	if !strings.Contains(declaration, "private let hotspotProxyJoinNotifier = HotspotProxyJoinNotifier()") {
		t.Fatal("NetworkApp no longer keeps the Mac's join notifier beside the menu bar's stores")
	}
	follow := hotspotProxyDevicesBetween(t, "NetworkApp", app,
		"updateMenuBarTransportDelay(device)\n", "\n                }\n")
	if !strings.Contains(follow, "hotspotProxyJoinNotifier.follow(device)") {
		t.Fatalf("the Mac's scene no longer follows the device with the join notifier:\n%s", follow)
	}
	if n := strings.Count(app, "hotspotProxyJoinNotifier.follow("); n != 1 {
		t.Fatalf("NetworkApp follows the device with the join notifier in %d places, want 1: the Mac's scene", n)
	}

	// one poster in each process: nothing else listens to the device events
	// or posts a join notice
	for rel, source := range hotspotProxyDevicesSwiftSources(t, "app/network") {
		if rel == hotspotProxyDevicesMacNotifier {
			continue
		}
		for _, marker := range []string{"SdkHotspotProxyDeviceEventListenerProtocol", "UNNotificationRequest(identifier: notice.identifier", "addHotspotProxyDeviceEventListener"} {
			if strings.Contains(source, marker) {
				t.Errorf("%s has %s: only the Mac's join notifier posts from the app", rel, marker)
			}
		}
	}
	for rel, source := range hotspotProxyDevicesSwiftSources(t, "app/extension") {
		if rel == hotspotProxyDevicesExtNotifier {
			continue
		}
		for _, marker := range []string{"SdkHotspotProxyDeviceEventListenerProtocol", "HotspotProxyJoinNotice", "addHotspotProxyDeviceEventListener"} {
			if strings.Contains(source, marker) {
				t.Errorf("%s has %s: only TunnelHotspotProxyJoinNotifier posts from the extension", rel, marker)
			}
		}
	}

	// the extension compiles the notice it shares with the app
	if !hotspotProxyDevicesTargetCompiles(t, "URnetworkVPN", "network/Shared/HotspotProxy/HotspotProxyJoinNotice.swift") {
		t.Fatal("the URnetworkVPN target does not compile HotspotProxyJoinNotice.swift")
	}

	// it shows while the app is in front, as it fires once, at the join
	delegate := hotspotProxyDevicesRead(t, "app/network/AppDelegate.swift")
	present := hotspotProxyDevicesBetween(t, "AppNotificationDelegate", delegate,
		"willPresent notification: UNNotification,", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "AppNotificationDelegate.willPresent", present,
		"Self.hotspotProxyLink(notification) != nil", "[.banner, .list]")

	// a post follows the event's Notify alone: no source decides from Rejoin,
	// which is a value to read. A call is another rejoin (the Top 200 claim's)
	rejoin := regexp.MustCompile(`\.rejoin(?:[^\w(]|$)`)
	for _, read := range []string{"if event.rejoin {", "rejoin: event.rejoin)", "event.rejoin"} {
		if !rejoin.MatchString(read) {
			t.Fatalf("%q isn't seen as a read of the event's Rejoin", read)
		}
	}
	for _, dir := range []string{"app/network", "app/extension"} {
		for rel, source := range hotspotProxyDevicesSwiftSources(t, dir) {
			if rejoin.MatchString(source) {
				t.Errorf("%s reads the event's Rejoin: the sdk's Notify already answers it", rel)
			}
		}
	}
}

// A tap on a join notification opens the Hotspot proxy screen on its device,
// on iPhone and iPad, where the tunnel extension posted it, and on the Mac,
// where the app did: the notification carries the event's link, the app's
// delegate takes it when the sdk parses it as the devices screen's, holds it
// until a tab view opens the screen (a cold launch too) and the screen's
// controller opens it, which marks the device for the showing that shows it.
func TestHotspotProxyJoinNotificationTap(t *testing.T) {
	delegate := hotspotProxyDevicesRead(t, "app/network/AppDelegate.swift")
	received := hotspotProxyDevicesBetween(t, "AppNotificationDelegate", delegate,
		"didReceive response: UNNotificationResponse,", "completionHandler()")
	hotspotProxyDevicesInOrder(t, "AppNotificationDelegate.didReceive", received,
		"} else if let link = Self.hotspotProxyLink(response.notification) {",
		"Task { @MainActor in", "HotspotProxyLinks.shared.open(link)")
	parse := hotspotProxyDevicesBetween(t, "AppNotificationDelegate", delegate,
		"private static func hotspotProxyLink(_ notification: UNNotification) -> String? {", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "AppNotificationDelegate.hotspotProxyLink", parse,
		"HotspotProxyJoinNotice.link(userInfo: notification.request.content.userInfo)",
		"SdkParseHotspotProxyDevicesLink(link) != nil", "return nil", "return link")

	store := hotspotProxyDevicesRead(t, hotspotProxyDevicesStore)
	links := hotspotProxyDevicesBetween(t, "HotspotProxyLinks", store,
		"final class HotspotProxyLinks: ObservableObject {", "\n}\n")
	hotspotProxyDevicesInOrder(t, "HotspotProxyLinks", links,
		"static let shared = HotspotProxyLinks()",
		"@Published private(set) var pendingScreen = false", "@Published private(set) var pendingLink: String? = nil",
		"func open(_ link: String)", "pendingLink = link", "pendingScreen = true",
		"func consumeScreen() -> Bool", "pendingScreen = false",
		"func consumeLink() -> String?", "pendingLink = nil")

	for _, tabView := range []string{"app/network/iOS/Navigation/MainTabView.swift", "app/network/mac0S/Navigation/MainNavigationSplitView.swift"} {
		source := hotspotProxyDevicesRead(t, tabView)
		route := hotspotProxyDevicesBetween(t, tabView, source,
			".onReceive(HotspotProxyLinks.shared.$pendingScreen) { pending in", "\n        }\n")
		hotspotProxyDevicesInOrder(t, tabView, route,
			"guard pending, HotspotProxyLinks.shared.consumeScreen() else { return }", "selectedTab = ",
			"deepLinkRouter.pushAccount(.hotspotProxy)")
		// the account tab, as the trial reminder's tap shows it
		trial := hotspotProxyDevicesBetween(t, tabView, source,
			".onReceive(TrialReminderTaps.shared.$pending) { pending in", "\n        }\n")
		tab := hotspotProxyDevicesBetween(t, tabView, route, "selectedTab = ", "\n")
		if !strings.Contains(trial+"\n", tab+"\n") {
			t.Errorf("%s: the join tap shows %q, not the account tab the trial reminder's tap shows:\n%s", tabView, tab, trial)
		}
	}

	account := hotspotProxyDevicesRead(t, "app/network/Main/Account/AccountNavStackView.swift")
	hotspotProxyDevicesInOrder(t, "AccountNavStackView", account,
		".onReceive(deepLinkRouter.$pendingAccountPath) { path in", "deepLinkRouter.consumeAccountPath()",
		"case .hotspotProxy:", "HotspotProxyView()")

	// the screen opens the link once its controller is open, and a link that
	// comes while it shows; its device stays marked for the showing, which the
	// sdk controller ends (sdk proxy_focus_seen_test.go): the view keeps no
	// clock of its own and never clears it
	view := hotspotProxyDevicesRead(t, hotspotProxyDevicesView)
	hotspotProxyDevicesInOrder(t, "HotspotProxyView", view,
		".onReceive(HotspotProxyLinks.shared.$pendingLink) { link in", "if link != nil {", "store.openPendingLink()")
	for _, own := range []string{"focusSeenSeconds", "clearFocus", "setFocusDeviceId", "Task.sleep"} {
		if strings.Contains(view, own) || strings.Contains(store, own) {
			t.Errorf("the screen clears the link's mark itself (%s)", own)
		}
	}
}

// While the notify switch is on and the system blocks the app's
// notifications, as the controller answers (GetNotificationsBlocked) from the
// permission the app reports, the switch says so and offers the system's
// notification settings for the app. The app reports the permission as the
// screen opens, as it comes back to the front, and as the switch turns on
// (the store's wiring), asking first when the user has not been asked.
func TestHotspotProxyNotificationsBlockedLine(t *testing.T) {
	view := hotspotProxyDevicesRead(t, hotspotProxyDevicesView)
	sections := hotspotProxyDevicesBetween(t, "HotspotProxyView.devicesSections", view,
		"private func devicesSections(", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "the notify switch's line", sections,
		`Text("Notify when a device joins")`, `Text("Get a notification when a device starts using your proxy.")`,
		"if screen.notificationsBlockedShown(notifyOn: store.notifySwitch.on) {",
		`Text("Notifications are off for URnetwork. Turn them on in Settings to be told when a device joins.")`,
		`label: String(localized: "Open Settings"), run: openNotificationSettings`)
	settings := hotspotProxyDevicesBetween(t, "HotspotProxyView.openNotificationSettings", view,
		"private func openNotificationSettings()", "\n    }\n")
	hotspotProxyDevicesInOrder(t, "openNotificationSettings", settings,
		"#if os(iOS)", "URL(string: UIApplication.openNotificationSettingsURLString)", "UIApplication.shared.open(url)",
		"#elseif os(macOS)", "Bundle.main.bundleIdentifier",
		`"x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleId)"`,
		"NSWorkspace.shared.open(url)", "#endif")
	hotspotProxyDevicesInOrder(t, "HotspotProxyView", view,
		".onReceive(NotificationCenter.default.publisher(for: Self.didBecomeActive)) { _ in",
		"store.reportSystemNotifications()")
	hotspotProxyDevicesInOrder(t, "HotspotProxyView.didBecomeActive", view,
		"#if os(iOS)", "private static let didBecomeActive = UIApplication.didBecomeActiveNotification",
		"#else", "private static let didBecomeActive = NSApplication.didBecomeActiveNotification", "#endif")
}

// Every Swift file under dir, by its path from the repository root.
func hotspotProxyDevicesSwiftSources(t *testing.T, dir string) map[string]string {
	t.Helper()
	root := hotspotProxyDevicesRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, dir), func(path string, entry os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		sources[filepath.ToSlash(rel)] = string(data)
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return sources
}

// Whether the file's code is all inside one condition: its first line past
// the header comment opens it and its last line closes it.
func hotspotProxyDevicesWrappedIn(source, condition string) bool {
	lines := strings.Split(strings.TrimSpace(source), "\n")
	for _, line := range lines {
		line = strings.TrimSpace(line)
		if line == "" || strings.HasPrefix(line, "//") {
			continue
		}
		if line != condition {
			return false
		}
		break
	}
	return strings.TrimSpace(lines[len(lines)-1]) == "#endif" && strings.Count(source, "\n#endif") == 1
}

// Whether the Xcode target builds the file in its Sources phase, read from
// the project as json (plutil).
func hotspotProxyDevicesTargetCompiles(t *testing.T, target, path string) bool {
	t.Helper()
	root := hotspotProxyDevicesRoot(t)
	data := hotspotProxyDevicesRun(t, "/usr/bin/plutil", "-convert", "json", "-o", "-",
		filepath.Join(root, "app/app.xcodeproj/project.pbxproj"))
	var project struct {
		Objects map[string]map[string]any `json:"objects"`
	}
	if err := json.Unmarshal([]byte(data), &project); err != nil {
		t.Fatal(err)
	}
	strs := func(value any) []string {
		var out []string
		list, _ := value.([]any)
		for _, item := range list {
			if s, ok := item.(string); ok {
				out = append(out, s)
			}
		}
		return out
	}
	for _, object := range project.Objects {
		if object["isa"] != "PBXNativeTarget" || object["name"] != target {
			continue
		}
		for _, phaseId := range strs(object["buildPhases"]) {
			phase := project.Objects[phaseId]
			if phase["isa"] != "PBXSourcesBuildPhase" {
				continue
			}
			for _, buildFileId := range strs(phase["files"]) {
				fileRef, _ := project.Objects[buildFileId]["fileRef"].(string)
				if project.Objects[fileRef]["path"] == path {
					return true
				}
			}
		}
	}
	return false
}
