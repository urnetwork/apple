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
//   - the notice is the sdk's pill stack's kill_switch pill, drawn in the
//     pill's square container, stacked under the pill, and in the string
//     catalog.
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

// The notice is the sdk's: the kill_switch pill of the connect screen's pill
// stack (ConnectPillStackViewController), which follows the connect view
// controller's notice (ConnectViewController.GetKillSwitchNoticeVisible). The
// app keeps no flag or rule of its own, and draws the pill's words by its key
// (test-connect-pill-stack_test.go covers the stack's wiring).
func TestKillSwitchNoticeIsThePillStacksEntry(t *testing.T) {
	for rel, code := range killSwitchNoticeAppSources(t) {
		for _, own := range []string{
			"killSwitchNoticeVisible",
			"getKillSwitchNoticeVisible",
			"SdkKillSwitchNoticeListenerProtocol",
			"KillSwitchNoticeHost",
			"KillSwitchNoticeOverlay",
		} {
			if strings.Contains(code, own) {
				t.Errorf("%s: %q, the notice is the pill stack's now", rel, own)
			}
		}
	}

	stack := killSwitchNoticeRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")
	if !strings.Contains(stack, `case "kill_switch_notice": return String(localized: "Kill switch is on")`) {
		t.Error(`ConnectPillText does not draw the sdk's kill_switch_notice as "Kill switch is on"`)
	}
	// drawn by its tone, the notice box for the sdk's notices
	killSwitchNoticeInOrder(t, "ConnectPillView", stack,
		"struct ConnectPillView: View {",
		"if let label = ConnectPillText.string(pill.labelKey) {",
		"let accessibilityLabel = ConnectPillText.string(pill.accessibilityLabelKey) ?? label",
		"switch pill.tone {",
		"default: ConnectPillNotice(label: label, accessibilityLabel: accessibilityLabel)")
}

// On iOS the pill stack stacks under the slow internet pill in the connect
// screen's top right overlay, the pill leaving room under itself only while
// it shows, so the stack alone takes the pill's spot; both hide under the
// can't-reach banner. On the Mac, whose pill is a toolbar item that cannot
// stack, the stack sits at the top right of the connect column, under the
// toolbar.
func TestKillSwitchNoticeStacksUnderTheSlowInternetPill(t *testing.T) {
	ios := killSwitchNoticeRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")
	killSwitchNoticeInOrder(t, "ConnectView-iOS", ios,
		".overlay(alignment: .topTrailing) {",
		"VStack(alignment: .trailing, spacing: 0) {",
		"SlowInternetPillOverlay(spacingBelow: 6)",
		"ConnectPillStackOverlay( stack: connectViewModel.connectPillStack,",
		"}",
		".padding(.top, 8)",
		".padding(.trailing, 16)")

	mac := killSwitchNoticeRead(t, "app/network/Main/Connect/ConnectView-macOS.swift")
	killSwitchNoticeInOrder(t, "ConnectView-macOS", mac,
		"SlowInternetToolbarPill()")
	killSwitchNoticeInOrder(t, "ConnectView-macOS", mac,
		"Spacer().frame(height: 32) } .frame(maxWidth: .infinity)",
		".overlay(alignment: .topTrailing) {",
		"ConnectPillStackView( stack: connectViewModel.connectPillStack,",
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
	stack := killSwitchNoticeRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")
	killSwitchNoticeInOrder(t, "ConnectPillStackOverlay", stack,
		"struct ConnectPillStackOverlay: View {",
		"@ObservedObject private var cantReachPrompt = CantReachUrnetworkPrompt.shared",
		"ConnectPillStackView( stack: stack, hidden: cantReachPrompt.visible || deviceClock.state.style == .prominent, toggleMode: toggleMode )")
}

// The notice is the pill's container: a black rectangle with square corners
// in the 35% amber outline (under the light appearance the raised #E9EBEF,
// its amber the light amber: ThemePalette.noticeBoxColor), at least 30 pt
// tall, its words in amber on one line. It is a readout like the pill, not a
// button, one element, and it fades over the pill's durations.
func TestKillSwitchNoticeIsASquareReadout(t *testing.T) {
	stack := killSwitchNoticeRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")
	notice := killSwitchNoticeSection(t, "ConnectPillStack", stack,
		"struct ConnectPillNotice: View {", "struct ConnectPillIcon: View {")
	killSwitchNoticeInOrder(t, "ConnectPillNotice", notice,
		"Text(label)",
		".font(.system(size: labelSize, weight: .semibold))",
		".foregroundColor(.urAmber)",
		".lineLimit(1)",
		".frame(minHeight: 30)",
		".background(ThemePalette.noticeBoxColor)",
		".overlay(Rectangle().strokeBorder(Color.urAmber.opacity(0.35), lineWidth: 1))",
		".accessibilityElement(children: .ignore)",
		".accessibilityLabel(Text(accessibilityLabel))")
	if !strings.Contains(notice, "@ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 14") {
		t.Error("ConnectPillNotice's label is not the pill's 14 pt, scaled")
	}
	for _, rounded := range []string{"cornerRadius", "RoundedRectangle", "Capsule", "clipShape", "Circle"} {
		if strings.Contains(notice, rounded) {
			t.Errorf("ConnectPillNotice has %q: the notice is square", rounded)
		}
	}
	for _, control := range []string{"Button", "onTapGesture", "Link(", "NavigationLink"} {
		if strings.Contains(notice, control) {
			t.Errorf("ConnectPillNotice has %q: the notice is a readout, as the pill is", control)
		}
	}

	view := killSwitchNoticeSection(t, "ConnectPillStack", stack,
		"struct ConnectPillStackView: View {", "value: pills)")
	killSwitchNoticeInOrder(t, "ConnectPillStackView", view,
		"ForEach(pills) { pill in",
		"ConnectPillView(pill: pill, toggleMode: toggleMode)",
		".transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -6)))",
		".animation(.easeOut(duration: TunnelMotion.fadeInDuration), value: pills)")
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
