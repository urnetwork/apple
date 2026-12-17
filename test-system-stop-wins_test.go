package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// SYSTEM STOP ALWAYS WINS (owner decision 2026-12-17; monitor alert 243,
// support 10544; android follows the same sdk rule, vpn_system_stop.go).
//
// A stop iOS or macOS makes outside the app (the VPN switch in Settings, the
// system's VPN control in Control Center, another VPN) turns Connect On
// Demand off, so iOS never starts again a tunnel the user stopped; the app
// says why it is disconnected; and On Demand comes back only with the user's
// next connect.
//
// The root causes on main:
//   - the extension only recorded the stop as a disconnect: Connect On Demand
//     stayed on in the profile, and iOS started the tunnel again under its
//     connect-any rule;
//   - that start ran the whole session, which read the stop as a disconnect
//     and came up with no destination: connected for iOS, disconnected in the
//     app, the traffic held by the kill switch with nowhere to go;
//   - a stopped tunnel counted as stopped whatever its On Demand, so the app
//     never turned On Demand off, and with the kill switch or provide on the
//     app wanted the tunnel again at once (shouldRun knew nothing of the
//     stop).
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-system-stop-wins_test.go

func systemStopRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return systemStopCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func systemStopCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// The text from `from` to the first `to` after it.
func systemStopSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s has no %q", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end+len(to)]
}

// Each part occurs after the one before it.
func systemStopInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Errorf("%s: missing %q, or out of order", where, part)
			return
		}
		from += at + len(part)
	}
}

// The tunnel is wanted by the sdk's rule for every app, which a system stop
// overrides: neither the kill switch nor provide keeps it after the stop.
func TestSystemStopKeepsTheTunnelUnwanted(t *testing.T) {
	support := systemStopRead(t, "app/network/Shared/ViewModels/VPNReconciliationSupport.swift")
	desired := systemStopSection(t, "VPNReconciliationSupport", support,
		"struct VPNDesiredState {", "func vpnStoppedProfileMatches(")
	systemStopInOrder(t, "VPNDesiredState", desired,
		"var systemStopped = false",
		"var shouldRun: Bool {",
		"#if os(macOS)",
		"SdkVpnServiceRequired(false, connectEnabled, routeLocal, systemStopped)",
		"#else",
		"SdkVpnServiceRequired(provideEnabled, connectEnabled, routeLocal, systemStopped)",
		"#endif",
		"var capturesTraffic: Bool {",
		"!systemStopped && (connectEnabled || !routeLocal)")
	if strings.Contains(desired, "provideEnabled || connectEnabled || !routeLocal") {
		t.Error("VPNDesiredState.shouldRun keeps its own rule, which a system stop does not override")
	}

	stop := systemStopRead(t, "app/network/Shared/ViewModels/VPNSystemStop.swift")
	systemStopInOrder(t, "VPNSystemStop", stop,
		"static let stoppedKey =",
		"let stopped = defaults.bool(forKey: Self.stoppedKey)",
		"SdkNewVpnSystemStop(stopped)",
		"func systemStopped() {", "if rule.stop() {", "persist()",
		"func connectChanged(_ connectEnabled: Bool) -> Bool {", "if rule.connectChanged(connectEnabled) {", "persist()",
		"private func persist() {", "defaults.set(rule.stopped(), forKey: Self.stoppedKey)",
		"NotificationCenter.default.post(name: Self.changedNotification")

	manager := systemStopRead(t, "app/network/Shared/ViewModels/VPNManager.swift")
	follow := systemStopSection(t, "VPNManager", manager,
		"private func followSystemStop() {", "}")
	if !strings.Contains(follow, "desiredState.systemStopped = VPNSystemStop.shared.connectChanged(desiredState.connectEnabled)") {
		t.Error("followSystemStop does not set the desired state's system stop from the app's stop and the connect request")
	}
	systemStopInOrder(t, "VPNManager.init", manager,
		"self.desiredState = follow.attach(self, started: started)", "followSystemStop()")
	systemStopInOrder(t, "VPNManager.deviceReported", manager,
		"func deviceReported(_ update: (inout VPNDesiredState) -> Void) {",
		"update(&desiredState)", "followSystemStop()", "requestVpnServiceUpdate()")
	refresh := systemStopSection(t, "VPNManager", manager,
		"private func refreshDesiredStateFromDevice() {", "stopForSystemStop(adopted) }")
	systemStopInOrder(t, "refreshDesiredStateFromDevice", refresh,
		"let adopted = TunnelIntentAdoption.adoptPending(",
		"desiredState = VPNDesiredState(",
		"followSystemStop()",
		"stopForSystemStop(adopted)")
}

// A system stop the app adopts turns Connect On Demand off on the profile,
// even though the tunnel is already stopped, and a stopped profile with On
// Demand on no longer counts as stopped while the stop holds.
func TestSystemStopTurnsConnectOnDemandOff(t *testing.T) {
	store := systemStopRead(t, "app/network/Shared/Widgets/TunnelIntentStore.swift")
	isStop := systemStopSection(t, "TunnelIntent", store, "var isSystemStop: Bool {", "}")
	if !strings.Contains(isStop, "!connect && source == TunnelIntentStore.sourceSystem") {
		t.Errorf("TunnelIntent.isSystemStop is not a disconnect from the source system: %s", isStop)
	}

	adoption := systemStopRead(t, "app/network/Shared/ViewModels/TunnelIntentAdoption.swift")
	adopt := systemStopSection(t, "TunnelIntentAdoption", adoption,
		"static func adoptPending(", "static func bestAvailableLocation()")
	systemStopInOrder(t, "adoptPending", adopt,
		"markApplied(intent.changedAt)",
		"if intent.isSystemStop {",
		"VPNSystemStop.shared.systemStopped()",
		"return intent")

	manager := systemStopRead(t, "app/network/Shared/ViewModels/VPNManager.swift")
	stopFor := systemStopSection(t, "VPNManager", manager,
		"private func stopForSystemStop(_ adopted: TunnelIntent?) {", "coalesceBurst: false) }")
	systemStopInOrder(t, "stopForSystemStop", stopFor,
		"guard let adopted, adopted.isSystemStop else {", "return",
		"requestVpnServiceUpdate(force: true, coalesceBurst: false)")
	// the status change that reports the stop while the app runs
	status := systemStopSection(t, "VPNManager", manager,
		"if state != lastWidgetReloadState {", "let shouldRun = desiredState.shouldRun")
	systemStopInOrder(t, "VPNManager status change", status,
		"let adopted = TunnelIntentAdoption.adoptPending(",
		"if adopted != nil {",
		"refreshDesiredStateFromDevice()",
		"stopForSystemStop(adopted)",
		"let shouldRun = desiredState.shouldRun")

	matches := systemStopSection(t, "VPNManager", manager,
		"private func liveTunnelStateMatches(expectedStarted: Bool) -> Bool {", "return observedVpnManagers.contains")
	systemStopInOrder(t, "liveTunnelStateMatches", matches,
		"if !expectedStarted {",
		"let systemStopped = desiredState.systemStopped",
		"vpnTunnelConnectionIsStopped(",
		"&& vpnStoppedProfileMatches(",
		"systemStopped: systemStopped,",
		"onDemandEnabled: $0.isOnDemandEnabled")

	support := systemStopRead(t, "app/network/Shared/ViewModels/VPNReconciliationSupport.swift")
	rule := systemStopSection(t, "VPNReconciliationSupport", support,
		"func vpnStoppedProfileMatches(systemStopped: Bool, onDemandEnabled: Bool) -> Bool {", "}")
	if !strings.Contains(rule, "!(systemStopped && onDemandEnabled)") {
		t.Errorf("vpnStoppedProfileMatches: %s", rule)
	}

	// the stop path the forced reconcile runs turns On Demand off
	stopPath := systemStopSection(t, "VPNManager", manager,
		"private func stopVpnTunnel(", "VPNProfileSystem.stopVPNTunnel(tunnelManager)")
	systemStopInOrder(t, "stopVpnTunnel", stopPath,
		"TunnelIntentStore.markAppInitiatedStop()",
		"tunnelManager.isOnDemandEnabled = false",
		"tunnelManager.onDemandRules = nil",
		"self.saveVpnManager(")
}

// A start iOS makes on its own after a system stop (On Demand, before the app
// turned it off) comes up with no routes and no device: the device keeps its
// internet, and nothing provides.
func TestOnDemandStartAfterSystemStopCarriesNoTraffic(t *testing.T) {
	store := systemStopRead(t, "app/network/Shared/Widgets/TunnelIntentStore.swift")
	holds := systemStopSection(t, "TunnelIntentStore", store,
		"static func systemStopHoldsStart(", "intent.applies(to: owner) }")
	systemStopInOrder(t, "systemStopHoldsStart", holds,
		"guard startSource == sourceSystem, let intent else {", "return false",
		"return intent.isSystemStop && intent.applies(to: owner)")

	provider := systemStopRead(t, "app/extension/PacketTunnelProvider.swift")
	start := systemStopSection(t, "PacketTunnelProvider", provider,
		"override func startTunnel(options: [String : NSObject]? = nil, completionHandler: @escaping ((any Error)?) -> Void) {",
		"private func startHeldBySystemStop(")
	systemStopInOrder(t, "startTunnel", start,
		"#if !DIRECT_DOWNLOAD",
		"if TunnelIntentStore.systemStopHoldsStart(",
		"startSource: TunnelIntentStore.startSource(options: options),",
		"intent: TunnelIntentStore.load(),",
		"owner: providerConfiguration.flatMap(TunnelIntentOwner.fromProviderConfiguration)",
		"startHeldBySystemStop(completionHandler: completionHandler)",
		"return",
		"#endif",
		"startSession(")

	held := systemStopSection(t, "PacketTunnelProvider", provider,
		"private func startHeldBySystemStop(completionHandler: @escaping ((any Error)?) -> Void) {",
		"private var startIsHeldBySystemStop: Bool {")
	// the plan of a tunnel that takes no traffic, from the one settings
	// builder, applied by the one apply path (test-tunnel-local-routes)
	systemStopInOrder(t, "startHeldBySystemStop", held,
		"heldBySystemStop = true",
		"guard let inputs = TunnelEarlyCaptureStore.load() else {", "completionHandler(heldError)", "return",
		"let build = tunnelNetworkSettings(",
		"capture: false,",
		"excludedRoutesIpv4: [],",
		"excludedRoutesIpv6: [],",
		"dnsServers: [],",
		"let plan = TunnelNetworkSettingsPlan(settings: build.settings,",
		"self.applyToNetworkExtension(plan) { error in",
		"completionHandler(error)")
	for _, forbidden := range []string{"startSession(", "capture: true", "SdkDeviceLocal", "device.", "setTunnelNetworkSettings(", "NEPacketTunnelNetworkSettings("} {
		if strings.Contains(held, forbidden) {
			t.Errorf("a start held by a system stop must carry no traffic and run no device, found %q", forbidden)
		}
	}

	// the app taking such a start for its session ends it, so the app's
	// reconcile starts the tunnel again instead of reconnecting nothing
	reconnect := systemStopSection(t, "PacketTunnelProvider", provider,
		"if let request = TunnelReconnectRequest.decode(messageData) {",
		"completionHandler?(reconnectInPlace(request).encode())")
	systemStopInOrder(t, "handleAppMessage reconnect", reconnect,
		"if startIsHeldBySystemStop {",
		"completionHandler?(TunnelInPlaceReply.noSession.encode())",
		"cancelTunnelWithError(nil)",
		"return")
	// and the app's in-place session restart runs its session there
	restart := systemStopSection(t, "PacketTunnelProvider", provider,
		"private func restartSessionInPlace(", "reply(.restarted)")
	systemStopInOrder(t, "restartSessionInPlace", restart,
		"startSession(", "self.heldBySystemStop = false", "reply(.restarted)")
}

// The connect screen says why it is disconnected: the sdk's notice, from the
// app's stop, in the kill switch notice's spot on iOS and macOS.
func TestSystemStopNoticeFollowsTheSdkFlag(t *testing.T) {
	model := systemStopRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")
	systemStopInOrder(t, "SystemStopNoticeListener", model,
		"private class SystemStopNoticeListener: NSObject, SdkSystemStopNoticeListenerProtocol {",
		"func systemStopNoticeChanged() {", "callback()")
	if !strings.Contains(model, "@Published private(set) var systemStopNoticeVisible: Bool = false") {
		t.Error("ConnectViewModel.systemStopNoticeVisible is not published, off until the sdk says")
	}
	setup := systemStopSection(t, "ConnectViewModel", model,
		"func setup(api: SdkApi?, device: SdkDeviceRemote, connectViewController: SdkConnectViewController?) {",
		"self.selectedProvider = device.getConnectLocation()")
	systemStopInOrder(t, "setup", setup,
		"self.connectViewController = connectViewController",
		"self.addSystemStopNoticeListener()",
		"self.updateConnectionStatus()",
		"self.updateSystemStopNotice()")

	add := systemStopSection(t, "ConnectViewModel", model,
		"private func addSystemStopNoticeListener() {", "func updateSystemStopNotice() {")
	systemStopInOrder(t, "addSystemStopNoticeListener", add,
		"let listener = SystemStopNoticeListener { [weak self] in",
		"self?.updateSystemStopNotice()",
		"systemStopNoticeListenerSub = connectViewController?.add(listener)",
		"connectViewController?.setVpnSystemStopped(VPNSystemStop.shared.stopped)",
		"forName: VPNSystemStop.changedNotification",
		"self.connectViewController?.setVpnSystemStopped(VPNSystemStop.shared.stopped)",
		"self.updateSystemStopNotice()",
		"self.updateKillSwitchNotice()")
	update := systemStopSection(t, "ConnectViewModel", model,
		"func updateSystemStopNotice() {", "systemStopNoticeVisible = visible } }")
	systemStopInOrder(t, "updateSystemStopNotice", update,
		"let visible = connectViewController?.getSystemStopNoticeVisible() ?? false",
		"systemStopNoticeVisible = visible")

	closeListeners := systemStopSection(t, "ConnectViewModel", model,
		"private func closeListeners() {", "#if os(macOS)")
	systemStopInOrder(t, "closeListeners", closeListeners,
		"systemStopNoticeListenerSub?.close()",
		"NotificationCenter.default.removeObserver(systemStopObserver)",
		"systemStopNoticeListenerSub = nil",
		"systemStopNoticeVisible = false")

	ios := systemStopRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")
	systemStopInOrder(t, "ConnectView-iOS", ios,
		"KillSwitchNoticeOverlay(visible: connectViewModel.killSwitchNoticeVisible)",
		"SystemStopNoticeOverlay(visible: connectViewModel.systemStopNoticeVisible)")
	mac := systemStopRead(t, "app/network/Main/Connect/ConnectView-macOS.swift")
	systemStopInOrder(t, "ConnectView-macOS", mac,
		"KillSwitchNoticeHost(visible: connectViewModel.killSwitchNoticeVisible)",
		"SystemStopNoticeHost(visible: connectViewModel.systemStopNoticeVisible)")

	views := systemStopRead(t, "app/network/Shared/Views/Connect/SlowInternetIndicator.swift")
	notice := systemStopSection(t, "SlowInternetIndicator", views,
		"struct SystemStopNotice: View {", "struct SystemStopNoticeHost: View {")
	systemStopInOrder(t, "SystemStopNotice", notice,
		"Text(\"VPN turned off outside the app\")",
		".background(ThemePalette.noticeBoxColor)",
		".accessibilityLabel(Text(\"VPN turned off outside the app. Connect to turn it back on.\"))")
}
