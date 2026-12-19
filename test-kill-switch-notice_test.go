package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The kill switch stays off by default (product decision 2026-10-02; owner,
// 2026-12-07: "It should never default to on"), and while it is on and the
// network is disconnected the connect screen says so, top right, in a square
// notice under the slow internet pill (owner, 2026-12-07). The sdk pins its
// own defaults and decides the notice (kill_switch_default_test.go,
// connect_view_controller_kill_switch_test.go); Swift that cannot be compiled
// here, so this reads its sources:
//   - every value the app starts the kill switch from is off, a device that
//     goes takes the toggles back to off, and only the user's toggle turns it
//     on;
//   - the app turns on no system setting that blocks traffic by itself;
//   - the notice is the sdk's flag, drawn in the pill's square container,
//     stacked under the pill, and in the string catalog.
// Run: GOWORK=off go test -count=1 test-kill-switch-notice_test.go

// The root of the apple repo.
func killSwitchNoticeRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func killSwitchNoticeRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(killSwitchNoticeRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return killSwitchNoticeCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func killSwitchNoticeCode(source string) string {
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
func killSwitchNoticeSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end+len(to)]
}

// Each part occurs after the one before it.
func killSwitchNoticeInOrder(t *testing.T, where, code string, parts ...string) {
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

// The app's own Swift, by path from the repo root: the app, the extensions,
// the widgets and the launch helper, not the test targets.
func killSwitchNoticeAppSources(t *testing.T) map[string]string {
	t.Helper()
	root := killSwitchNoticeRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			switch entry.Name() {
			case "networkTests", "networkUITests":
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		sources[filepath.ToSlash(rel)] = killSwitchNoticeCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) < 100 {
		t.Fatalf("read %d Swift sources under app/, expected the whole app", len(sources))
	}
	return sources
}

// Every value the app starts the kill switch from is off (route local on),
// and a device that goes takes the settings toggles back to off.
func TestKillSwitchDefaultsOffOnApple(t *testing.T) {
	manager := killSwitchNoticeRead(t, "app/network/Shared/ViewModels/DeviceManager.swift")

	// the published value the toggles read
	if !strings.Contains(manager, "@Published var routeLocal: Bool = true {") {
		t.Error("DeviceManager.routeLocal no longer starts true, the kill switch off")
	}
	// the bring-up seeds the device from the account's local state, whose
	// unsaved value is off (sdk LocalState.GetRouteLocal)
	killSwitchNoticeInOrder(t, "DeviceBringUp.run", manager,
		"let routeLocal = localState.getRouteLocal()",
		"device.setRouteLocal(routeLocal)")
	// and publishes what it seeded, without writing it back
	publish := killSwitchNoticeSection(t, "DeviceManager", manager,
		"private func publishDevice(", "self.device = device")
	killSwitchNoticeInOrder(t, "publishDevice", publish,
		"withDeviceStateLoad {", "self.routeLocal = built.routeLocal", "}")

	// with no device, the toggles show the defaults again: a sign-out wipes
	// the settings, and the last account's kill switch stayed on before
	setDevice := killSwitchNoticeSection(t, "DeviceManager", manager,
		"func setDevice(device: SdkDeviceRemote?) {", "self.deviceInitialized = false")
	killSwitchNoticeInOrder(t, "setDevice, no device", setDevice,
		"} else {",
		"withDeviceStateLoad {",
		"self.provideControlMode = ProvideControlMode.Never",
		"self.allowProvidingCell = false",
		"self.routeLocal = true",
		"self.blockerEnabled = false",
		"}",
		"self.deviceInitialized = false")

	// the tunnel's desired state, and the purchase notice's question
	reconcile := killSwitchNoticeRead(t, "app/network/Shared/ViewModels/VPNReconciliationSupport.swift")
	killSwitchNoticeInOrder(t, "VPNDesiredState", reconcile, "struct VPNDesiredState {", "var routeLocal = true")
	model := killSwitchNoticeRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")
	if !strings.Contains(model, "var killSwitchOn: @MainActor () -> Bool = { false }") {
		t.Error("ConnectViewModel.killSwitchOn no longer answers off by default")
	}

	// the settings toggles show the kill switch as route local off, and write
	// only the user's choice
	for _, rel := range []string{
		"app/network/Main/Account/Settings/SettingsForm-iOS.swift",
		"app/network/Main/Account/Settings/SettingsForm-macOS.swift",
	} {
		form := killSwitchNoticeRead(t, rel)
		killSwitchNoticeInOrder(t, rel, form,
			"get: { !deviceManager.routeLocal },",
			"set: { deviceManager.routeLocal = !$0 }",
			"KillSwitchLabel()")
	}
}

// Nothing in the app turns the kill switch, or a system setting that blocks
// traffic like it, on by itself: no literal kill switch on, no
// includeAllNetworks or enforceRoutes, and Connect On Demand only with a
// connect (the automatic recovery policy, and the widget's connect).
func TestNothingOnAppleTurnsTheKillSwitchOnByItself(t *testing.T) {
	onDemandOn := map[string]int{}
	for rel, code := range killSwitchNoticeAppSources(t) {
		for _, forbidden := range []string{
			"setRouteLocal(false)",
			"routeLocal = false",
			"routeLocal: false",
			"includeAllNetworks",
			"enforceRoutes",
		} {
			if strings.Contains(code, forbidden) {
				t.Errorf("%s: %q", rel, forbidden)
			}
		}
		if count := strings.Count(code, "isOnDemandEnabled = true"); 0 < count {
			onDemandOn[rel] = count
		}
	}
	if len(onDemandOn) != 2 ||
		onDemandOn["app/network/Shared/ViewModels/VPNManager.swift"] != 1 ||
		onDemandOn["app/widgets/Control/TunnelControlSupport.swift"] != 1 {
		t.Fatalf("Connect On Demand turned on in %v; want once in VPNManager and once in the widget", onDemandOn)
	}

	vpn := killSwitchNoticeRead(t, "app/network/Shared/ViewModels/VPNManager.swift")
	killSwitchNoticeInOrder(t, "VPNManager", vpn,
		"private static func applyAutomaticRecoveryPolicy(",
		"let connectRule = NEOnDemandRuleConnect()",
		"manager.onDemandRules = [connectRule]",
		"manager.isOnDemandEnabled = true")
	// a stopped tunnel's profile takes it away again
	killSwitchNoticeInOrder(t, "VPNManager", vpn,
		"tunnelManager.isOnDemandEnabled = false",
		"tunnelManager.onDemandRules = nil")

	widget := killSwitchNoticeRead(t, "app/widgets/Control/TunnelControlSupport.swift")
	killSwitchNoticeInOrder(t, "TunnelControlSupport", widget,
		"if on {",
		"let connectRule = NEOnDemandRuleConnect()",
		"manager.isOnDemandEnabled = true",
		"try manager.connection.startVPNTunnel(")
}

// The view model publishes the sdk's flag: its listener, added and closed
// with the controller's other listeners, and a read at setup, since the
// listener reports only changes. A retired controller's notice goes with it.
func TestKillSwitchNoticeFollowsTheSdkFlag(t *testing.T) {
	model := killSwitchNoticeRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")

	killSwitchNoticeInOrder(t, "KillSwitchNoticeListener", model,
		"private class KillSwitchNoticeListener: NSObject, SdkKillSwitchNoticeListenerProtocol {",
		"func killSwitchNoticeChanged() {", "callback()")
	if !strings.Contains(model, "@Published private(set) var killSwitchNoticeVisible: Bool = false") {
		t.Error("ConnectViewModel.killSwitchNoticeVisible is not published, off until the sdk says")
	}

	setup := killSwitchNoticeSection(t, "ConnectViewModel", model,
		"func setup(api: SdkApi?, device: SdkDeviceRemote, connectViewController: SdkConnectViewController?) {",
		"self.selectedProvider = device.getConnectLocation()")
	killSwitchNoticeInOrder(t, "setup", setup,
		"self.connectViewController = connectViewController",
		"self.addKillSwitchNoticeListener()",
		"self.updateConnectionStatus()",
		"self.updateKillSwitchNotice()")

	add := killSwitchNoticeSection(t, "ConnectViewModel", model,
		"private func addKillSwitchNoticeListener() {", "connectViewController?.add(listener) }")
	killSwitchNoticeInOrder(t, "addKillSwitchNoticeListener", add,
		"let listener = KillSwitchNoticeListener { [weak self] in",
		"DispatchQueue.main.async {",
		"self?.updateKillSwitchNotice()",
		"killSwitchNoticeListenerSub = connectViewController?.add(listener)")

	update := killSwitchNoticeSection(t, "ConnectViewModel", model,
		"func updateKillSwitchNotice() {", "killSwitchNoticeVisible = visible } }")
	killSwitchNoticeInOrder(t, "updateKillSwitchNotice", update,
		"let visible = connectViewController?.getKillSwitchNoticeVisible() ?? false",
		"if visible != killSwitchNoticeVisible {",
		"killSwitchNoticeVisible = visible")
	// the sdk decides: the app keeps no rule of its own
	if strings.Contains(update, "routeLocal") || strings.Contains(update, "connectionStatus") {
		t.Error("updateKillSwitchNotice decides the notice itself instead of reading the sdk's flag")
	}

	closeListeners := killSwitchNoticeSection(t, "ConnectViewModel", model,
		"private func closeListeners() {", "#if os(macOS)")
	killSwitchNoticeInOrder(t, "closeListeners", closeListeners,
		"killSwitchNoticeListenerSub?.close()",
		"killSwitchNoticeListenerSub = nil",
		"killSwitchNoticeVisible = false")
}

// On iOS the notice stacks under the slow internet pill in the connect
// screen's top right overlay, the pill leaving room under itself only while
// it shows, so the notice alone takes the pill's spot; both hide under the
// can't-reach banner. On the Mac, whose pill is a toolbar item that cannot
// stack, it sits at the top right of the connect column, under the toolbar.
func TestKillSwitchNoticeStacksUnderTheSlowInternetPill(t *testing.T) {
	ios := killSwitchNoticeRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")
	killSwitchNoticeInOrder(t, "ConnectView-iOS", ios,
		".overlay(alignment: .topTrailing) {",
		"VStack(alignment: .trailing, spacing: 0) {",
		"SlowInternetPillOverlay(spacingBelow: 8)",
		"KillSwitchNoticeOverlay(visible: connectViewModel.killSwitchNoticeVisible)",
		"}",
		".padding(.top, 8)",
		".padding(.trailing, 16)")

	mac := killSwitchNoticeRead(t, "app/network/Main/Connect/ConnectView-macOS.swift")
	killSwitchNoticeInOrder(t, "ConnectView-macOS", mac,
		"SlowInternetToolbarPill()")
	killSwitchNoticeInOrder(t, "ConnectView-macOS", mac,
		"Spacer().frame(height: 32) } .frame(maxWidth: .infinity)",
		".overlay(alignment: .topTrailing) {",
		"KillSwitchNoticeHost(visible: connectViewModel.killSwitchNoticeVisible)",
		".padding(.top, 8)",
		".padding(.trailing, 16)",
		"}",
		"Divider()")

	indicator := killSwitchNoticeRead(t, "app/network/Shared/Views/Connect/SlowInternetIndicator.swift")
	host := killSwitchNoticeSection(t, "SlowInternetIndicator", indicator,
		"struct SlowInternetPillHost: View {", "var body: some View {")
	if !strings.Contains(host, "var spacingBelow: CGFloat = 0") {
		t.Error("SlowInternetPillHost keeps no room under itself, or keeps it by default")
	}
	killSwitchNoticeInOrder(t, "SlowInternetPillHost", indicator,
		"if visible {",
		"SlowInternetPill(level: shownLevel, content: content)",
		".padding(.bottom, spacingBelow)",
		".transition(")
	killSwitchNoticeInOrder(t, "SlowInternetPillOverlay", indicator,
		"struct SlowInternetPillOverlay: View {",
		"var spacingBelow: CGFloat = 0",
		// hidden under the can't-reach banner, or the device clock message
		// in its place (test-device-clock-message_test.go)
		"SlowInternetPillHost( hidden: cantReachPrompt.visible || deviceClock.state.style == .prominent, spacingBelow: spacingBelow )")
	killSwitchNoticeInOrder(t, "KillSwitchNoticeOverlay", indicator,
		"struct KillSwitchNoticeOverlay: View {",
		"@ObservedObject private var cantReachPrompt = CantReachUrnetworkPrompt.shared",
		"KillSwitchNoticeHost( visible: visible && !cantReachPrompt.visible && deviceClock.state.style != .prominent )")
}

// The notice is the pill's container: a black rectangle with square corners
// in the 35% amber outline (under the light appearance the raised #E9EBEF,
// its amber the light amber: ThemePalette.noticeBoxColor), at least 30 pt
// tall, "Kill switch is on" in amber on one line. It is a readout like the
// pill, not a button, one element, and it fades over the pill's durations.
func TestKillSwitchNoticeIsASquareReadout(t *testing.T) {
	indicator := killSwitchNoticeRead(t, "app/network/Shared/Views/Connect/SlowInternetIndicator.swift")
	notice := killSwitchNoticeSection(t, "SlowInternetIndicator", indicator,
		"struct KillSwitchNotice: View {", "struct KillSwitchNoticeHost: View {")
	killSwitchNoticeInOrder(t, "KillSwitchNotice", notice,
		`Text("Kill switch is on")`,
		".font(.system(size: labelSize, weight: .semibold))",
		".foregroundColor(.urAmber)",
		".lineLimit(1)",
		".frame(minHeight: 30)",
		".background(ThemePalette.noticeBoxColor)",
		".overlay(Rectangle().strokeBorder(Color.urAmber.opacity(0.35), lineWidth: 1))",
		".accessibilityElement(children: .ignore)",
		`.accessibilityLabel(Text("Kill switch is on"))`)
	if !strings.Contains(notice, "@ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14") {
		t.Error("KillSwitchNotice's label is not the pill's 14 pt, scaled")
	}
	for _, rounded := range []string{"cornerRadius", "RoundedRectangle", "Capsule", "clipShape", "Circle"} {
		if strings.Contains(notice, rounded) {
			t.Errorf("KillSwitchNotice has %q: the notice is square", rounded)
		}
	}
	for _, control := range []string{"Button", "onTapGesture", "Link(", "NavigationLink"} {
		if strings.Contains(notice, control) {
			t.Errorf("KillSwitchNotice has %q: the notice is a readout, as the pill is", control)
		}
	}

	host := killSwitchNoticeSection(t, "SlowInternetIndicator", indicator,
		"struct KillSwitchNoticeHost: View {", "value: visible )")
	killSwitchNoticeInOrder(t, "KillSwitchNoticeHost", host,
		"if visible {",
		"KillSwitchNotice()",
		".transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))",
		".animation(",
		".easeOut(duration: visible ? TunnelMotion.fadeInDuration : TunnelMotion.fadeOutDuration),")
}

// "Kill switch is on" is in the string catalog, translated into every
// language the app carries.
func TestKillSwitchNoticeIsLocalized(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(killSwitchNoticeRoot(t), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]struct {
				StringUnit struct {
					State string `json:"state"`
					Value string `json:"value"`
				} `json:"stringUnit"`
			} `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	entry, ok := catalog.Strings["Kill switch is on"]
	if !ok {
		t.Fatal(`the catalog has no "Kill switch is on"`)
	}
	// the languages "Poor signal", the pill's label, is in
	pill, ok := catalog.Strings["Poor signal"]
	if !ok {
		t.Fatal(`the catalog has no "Poor signal"`)
	}
	for locale := range pill.Localizations {
		unit := entry.Localizations[locale].StringUnit
		if unit.Value == "" || unit.State != "translated" {
			t.Errorf("%s: %q is not translated (%q, %q)", locale, "Kill switch is on", unit.State, unit.Value)
		}
	}
	if value := entry.Localizations["de"].StringUnit.Value; value != "Kill switch ist an" {
		t.Errorf("de: %q", value)
	}
}
