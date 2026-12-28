package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The connect screen's pill stack (owner, 2026-12-21; the design is mmm
// design/pro-quality-speed-pill.html): the sdk's ConnectPillStackViewController
// decides every status pill of the connect screen's top right corner, its
// words, icons and order, and the mode pill's switch between Auto and Speed
// with its toast (connect_pill_stack_view_controller.go). The Apple apps only
// draw it:
//   - ConnectViewModel opens the controller with the window's connect
//     controller and closes it just before that one, tells it the platform
//     and the plan, and publishes its newest snapshot;
//   - a tap applies the window type the sdk answers through the connect
//     drawer's own setter (DeviceManager.selectedWindowType), the profile's
//     one writer;
//   - the views draw the visible pills by their tone, with the catalog's
//     words for the sdk's keys, square, on one right edge, and the toast near
//     the bottom, read to a screen reader; they decide no visibility.
// Swift that cannot be compiled here, so this reads its sources, with
// comments blanked. Run: GOWORK=off go test -count=1 test-connect-pill-stack_test.go

func pillStackRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return pillStackCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func pillStackCode(source string) string {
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
func pillStackSection(t *testing.T, where, code, from, to string) string {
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
func pillStackInOrder(t *testing.T, where, code string, parts ...string) {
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

// The words the sdk's keys name (localizations keys/), by the catalog's
// English source: Apple looks each key up by its English source, "Speed"
// being the existing advanced_speed entry.
var pillStackKeyWords = map[string]string{
	"connect_pill_quality":                         "Quality",
	"connect_pill_speed":                           "Speed",
	"window_type_auto":                             "Auto",
	"connect_pill_auto_accessibility":              "Connection mode Auto, using Quality providers. Switch to Speed.",
	"connect_pill_speed_accessibility":             "Connection mode Speed. Switch back to Auto, which uses Quality.",
	"connect_pill_post_quantum":                    "Post-quantum",
	"connect_pill_toast_speed":                     "Speed: connects to more providers for the fastest setup. Tap again for Auto.",
	"connect_pill_toast_auto":                      "Auto: as a Pro member, Auto uses Quality providers.",
	"kill_switch_notice":                           "Kill switch is on",
	"system_stop_notice_outside_app":               "VPN turned off outside the app",
	"system_stop_notice_outside_app_accessibility": "VPN turned off outside the app. Connect to turn it back on.",
}

// The view model opens the stack's controller with the window's connect
// controller, tells it the platform and the plan, listens, reads its
// snapshot, and keeps the newest; it closes it with the controller's
// listeners and just before the connect controller.
func TestConnectPillStackFollowsTheSdkController(t *testing.T) {
	model := pillStackRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")

	pillStackInOrder(t, "ConnectPillStackListener", model,
		"private class ConnectPillStackListener: NSObject, SdkConnectPillStackListenerProtocol {",
		"func connectPillStackChanged(_ snapshot: SdkConnectPillStackSnapshot?) {", "callback(snapshot)")
	if !strings.Contains(model, "@Published private(set) var connectPillStack = ConnectPillStack()") {
		t.Error("ConnectViewModel.connectPillStack is not published, empty until the sdk says")
	}

	setup := pillStackSection(t, "ConnectViewModel", model,
		"func setup(api: SdkApi?, device: SdkDeviceRemote, connectViewController: SdkConnectViewController?) {",
		"self.selectedProvider = device.getConnectLocation()")
	pillStackInOrder(t, "setup", setup,
		"closeListeners()",
		"closeConnectViewController()",
		"self.device = device",
		"self.connectViewController = connectViewController",
		"self.followVpnSystemStop()",
		"self.openConnectPillStack()")

	open := pillStackSection(t, "ConnectViewModel", model,
		"private func openConnectPillStack() {", "private func showConnectPillStack(")
	pillStackInOrder(t, "openConnectPillStack", open,
		"guard let device, let connectViewController, let controller = device.openConnectPillStackViewController(connectViewController) else {",
		"connectPillStackViewController = controller",
		"#if os(macOS)", "controller.setPlatform(SdkSplitPlatformMacos)",
		"#else", "controller.setPlatform(SdkSplitPlatformIos)", "#endif",
		"controller.setAccountPro(connectPillStackPro)",
		"connectPillStackListenerSub = controller.add(ConnectPillStackListener { [weak self] snapshot in",
		"let stack = snapshot.map { ConnectPillStack($0) }",
		"DispatchQueue.main.async {",
		"self?.showConnectPillStack(stack, from: controller)",
		"showConnectPillStack(controller.getSnapshot().map { ConnectPillStack($0) }, from: controller)")

	show := pillStackSection(t, "ConnectViewModel", model,
		"private func showConnectPillStack(", "connectPillStack = stack")
	if !strings.Contains(show, "guard let stack, controller === connectPillStackViewController, connectPillStack.version < stack.version else { return }") {
		t.Errorf("showConnectPillStack does not keep the open controller's highest Version: %s", show)
	}

	pro := pillStackSection(t, "ConnectViewModel", model,
		"func setConnectPillStackPro(_ pro: Bool) {", "}")
	pillStackInOrder(t, "setConnectPillStackPro", pro,
		"connectPillStackPro = pro",
		"connectPillStackViewController?.setAccountPro(pro)")

	closeListeners := pillStackSection(t, "ConnectViewModel", model,
		"private func closeListeners() {", "#if os(macOS)")
	pillStackInOrder(t, "closeListeners", closeListeners,
		"connectPillStackListenerSub?.close()",
		"connectPillStackListenerSub = nil",
		"connectPillStack = ConnectPillStack()")

	closeController := pillStackSection(t, "ConnectViewModel", model,
		"private func closeConnectViewController() {", "connectViewController = nil }")
	pillStackInOrder(t, "closeConnectViewController", closeController,
		"let connectPillStackViewController = self.connectPillStackViewController",
		"self.connectPillStackViewController = nil",
		"let work = ConnectViewControllerCloseWork( viewController: connectViewController, pillStackViewController: connectPillStackViewController, device: device )",
		"connectCommandQueue.async {", "work.run()")
	work := pillStackSection(t, "ConnectViewModel", model,
		"private struct ConnectViewControllerCloseWork: @unchecked Sendable {", "private struct ExcludedExitLocationsChangedWork")
	pillStackInOrder(t, "ConnectViewControllerCloseWork.run", work,
		"func run() {",
		"if let pillStackViewController {", "device.close(pillStackViewController)", "pillStackViewController.close()",
		"if let viewController {", "device.close(viewController)", "viewController.close()")

	// the app hands over the plan the device manager decides, now and at each
	// change, on both roots
	app := pillStackRead(t, "app/network/NetworkApp.swift")
	if n := strings.Count(app, ".onReceive(deviceManager.$isPro) { isPro in connectViewModel.setConnectPillStackPro(isPro) }"); n != 2 {
		t.Errorf("NetworkApp hands the pill stack the plan %d times, expected the iOS and the macOS root", n)
	}

	// the view model's test device opens no stack: nothing reaches the Go side
	tests := pillStackRead(t, "app/networkTests/ConnectTapStateTests.swift")
	pillStackInOrder(t, "ConnectTapStateTests.FakeDevice", tests,
		"override func openConnectPillStackViewController(_ connectViewController: SdkConnectViewController?) -> SdkConnectPillStackViewController? {",
		`record("openConnectPillStackViewController")`, "return nil")
}

// A tap on the mode pill: the sdk switches and shows the toast, and the app
// applies the window type it answers through the connect drawer's setter, so
// the drawer stays the profile's one writer. Nothing else writes the profile.
func TestConnectPillModeAppliesThroughTheDrawer(t *testing.T) {
	model := pillStackRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")
	toggle := pillStackSection(t, "ConnectViewModel", model,
		"func toggleConnectPillMode(applyingTo deviceManager: DeviceManager) {", "deviceManager.selectedWindowType = windowType }")
	pillStackInOrder(t, "toggleConnectPillMode", toggle,
		"guard let controller = connectPillStackViewController, let windowType = ConnectPillStack.windowType(controller.toggleMode()) else {",
		"return",
		"deviceManager.selectedWindowType = windowType")
	if strings.Contains(toggle, "setPerformanceProfile") || strings.Contains(toggle, "buildPerformanceProfile") {
		t.Error("the mode pill writes the profile itself, not through the connect drawer")
	}

	stack := pillStackRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")
	windowType := pillStackSection(t, "ConnectPillStack", stack,
		"static func windowType(_ sdkWindowType: String) -> WindowType? {", "default: return nil")
	pillStackInOrder(t, "ConnectPillStack.windowType", windowType,
		"case SdkWindowTypeSpeed: return .speed",
		"case SdkWindowTypeAuto: return .auto")
	if strings.Contains(windowType, ".quality") {
		t.Error("a tap on the mode pill can pick Quality: the sdk switches Auto and Speed only")
	}

	// both connect screens hand the tap to the view model with the device
	// manager the drawer binds
	for _, rel := range []string{
		"app/network/Main/Connect/ConnectView-iOS.swift",
		"app/network/Main/Connect/ConnectView-macOS.swift",
	} {
		view := pillStackRead(t, rel)
		pillStackInOrder(t, rel, view,
			"stack: connectViewModel.connectPillStack,",
			"toggleMode: { connectViewModel.toggleConnectPillMode(applyingTo: deviceManager) }")
		if !strings.Contains(view, "selectedWindowType: $deviceManager.selectedWindowType,") {
			t.Errorf("%s's connect drawer no longer binds DeviceManager.selectedWindowType", rel)
		}
	}
}

// The views draw the sdk's snapshot: its visible pills, in its order, each by
// its tone, with the catalog's words for its keys. They decide nothing of
// their own: no plan, mode, connection or kill switch is read there.
func TestConnectPillStackDrawsOnlyTheSnapshot(t *testing.T) {
	stack := pillStackRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")

	read := pillStackSection(t, "ConnectPillStack", stack,
		"init(_ snapshot: SdkConnectPillStackSnapshot) {", "toastId: snapshot.toastId )")
	pillStackInOrder(t, "ConnectPillStack.init", read,
		"if let list = snapshot.pills {",
		"for i in 0..<list.len() {",
		"guard let pill = list.get(i), pill.visible else {", "continue",
		"pills.append(ConnectPillItem(",
		"version: snapshot.version,",
		"toastKey: snapshot.toastKey,")

	pillStackInOrder(t, "ConnectPillView", stack,
		"struct ConnectPillView: View {",
		"switch pill.tone {",
		"case SdkConnectPillToneControl: ConnectModePill(",
		"case SdkConnectPillToneStatus: ConnectStatusPill(",
		"default: ConnectPillNotice(")

	for _, own := range []string{"isPro", "routeLocal", "connectionStatus", "selectedWindowType", "postQuantumEncryption", "killSwitch"} {
		if strings.Contains(stack, own) {
			t.Errorf("ConnectPillStack.swift reads %q: the sdk decides what the stack shows", own)
		}
	}

	// one switch maps the sdk's keys to the catalog's words
	text := pillStackSection(t, "ConnectPillStack", stack, "enum ConnectPillText {", "default: return nil")
	mapped := map[string]string{}
	for _, m := range regexp.MustCompile(`case "([a-z_]+)": return String\(localized: "([^"]+)"\)`).FindAllStringSubmatch(text, -1) {
		mapped[m[1]] = m[2]
	}
	for key, words := range pillStackKeyWords {
		if mapped[key] != words {
			t.Errorf("ConnectPillText draws %q as %q, want %q", key, mapped[key], words)
		}
	}
	for key := range mapped {
		if _, ok := pillStackKeyWords[key]; !ok {
			t.Errorf("ConnectPillText maps %q, which the sdk's pill stack does not name", key)
		}
	}

	// each in the catalog, translated into every language the app carries
	data, err := os.ReadFile(filepath.Join(filepath.Dir(pillStackSelf(t)), "app/network/Shared/Resources/Localizable.xcstrings"))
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
	languages, ok := catalog.Strings["Poor signal"]
	if !ok {
		t.Fatal(`the catalog has no "Poor signal"`)
	}
	for _, words := range pillStackKeyWords {
		entry, ok := catalog.Strings[words]
		if !ok {
			t.Errorf("the catalog has no %q", words)
			continue
		}
		for locale := range languages.Localizations {
			unit := entry.Localizations[locale].StringUnit
			if unit.Value == "" || unit.State != "translated" {
				t.Errorf("%s: %q is not translated (%q, %q)", locale, words, unit.State, unit.Value)
			}
		}
	}
}

func pillStackSelf(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return source
}

// The design: one stack, aligned right, 8 pt apart, 12 round as the guide has
// every shape that stands free. The mode
// pill is a 44 pt button on the card with the hairline, its icon, words, tag
// (a hairline on its left, muted) and the two arrows; the post-quantum pill a
// 32 pt muted readout with the lock; the toast the guide's snackbar, near the
// bottom, read to a screen reader and taking no touches.
func TestConnectPillStackFollowsTheDesign(t *testing.T) {
	stack := pillStackRead(t, "app/network/Shared/Views/Connect/ConnectPillStack.swift")

	view := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectPillStackView: View {", "value: pills)")
	pillStackInOrder(t, "ConnectPillStackView", view,
		"let pills = hidden ? [] : stack.pills",
		"VStack(alignment: .trailing, spacing: KitSpace.s) {",
		"ForEach(pills) { pill in")

	mode := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectModePill: View {", "struct ConnectStatusPill: View {")
	pillStackInOrder(t, "ConnectModePill", mode,
		"if pill.tappable {",
		"Button(action: toggleMode) {",
		".accessibilityLabel(Text(accessibilityLabel))",
		"HStack(spacing: KitSpace.s) {",
		"ConnectPillIcon(iconId: pill.iconId, size: iconSize)",
		"Text(label) .font(Theme.standard.kitDetailBoldFont) .foregroundColor(ThemePalette.textColor)",
		"if let tag = ConnectPillText.string(pill.tagKey) {",
		"Text(tag) .font(Theme.standard.kitCaptionFont) .foregroundColor(ThemePalette.textMutedColor)",
		".padding(.leading, KitSpace.s)",
		".overlay(alignment: .leading) { Rectangle() .fill(ThemePalette.borderBaseColor) .frame(width: 1) }",
		"ConnectPillIcon(iconId: pill.trailingIconId, size: trailingIconSize)",
		".padding(.horizontal, KitSpace.m)",
		".frame(minHeight: 44)",
		".background(ThemePalette.raisedColor)",
		".clipShape(RoundedRectangle(cornerRadius: KitRadius.group))",
		".overlay(RoundedRectangle(cornerRadius: KitRadius.group).strokeBorder(ThemePalette.borderBaseColor, lineWidth: KitSpace.hairline))")
	for _, size := range []string{
		"private var iconSize: CGFloat = 18",
		"private var trailingIconSize: CGFloat = 14",
	} {
		if !strings.Contains(mode, size) {
			t.Errorf("ConnectModePill: no %q", size)
		}
	}

	status := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectStatusPill: View {", "struct ConnectPillNotice: View {")
	pillStackInOrder(t, "ConnectStatusPill", status,
		"private var iconSize: CGFloat = 14",
		"HStack(spacing: KitSpace.s) {",
		"ConnectPillIcon(iconId: pill.iconId, size: iconSize)",
		"Text(label) .font(Theme.standard.kitCaptionFont) .foregroundColor(ThemePalette.textMutedColor)",
		".padding(.horizontal, KitSpace.m)",
		".frame(minHeight: 32)",
		".background(ThemePalette.raisedColor)",
		".clipShape(RoundedRectangle(cornerRadius: KitRadius.group))",
		".overlay(RoundedRectangle(cornerRadius: KitRadius.group).strokeBorder(ThemePalette.borderBaseColor, lineWidth: KitSpace.hairline))",
		".accessibilityElement(children: .ignore)",
		".accessibilityLabel(Text(accessibilityLabel))")
	for _, control := range []string{"Button", "onTapGesture"} {
		if strings.Contains(status, control) {
			t.Errorf("ConnectStatusPill has %q: the post-quantum pill is a readout", control)
		}
	}

	// every pill has the guide's corners, never its own and never a capsule
	pills := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectPillStackView: View {", "struct ConnectPillToast: View {")
	for _, corner := range []string{"Capsule", "Circle()"} {
		if strings.Contains(pills, corner) {
			t.Errorf("the pill stack has %q: its pills are 12 round", corner)
		}
	}
	if strings.Count(pills, "cornerRadius:") != strings.Count(pills, "cornerRadius: KitRadius.group") {
		t.Error("a pill has a corner that is not the kit's 12")
	}

	icons := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectPillIcon: View {", "struct ConnectPillGemShape: Shape {")
	pillStackInOrder(t, "ConnectPillIcon", icons,
		"case SdkConnectPillIconQuality: ConnectPillGemShape() .stroke( ThemePalette.connectPillQualityColor,",
		`case SdkConnectPillIconSpeed: symbol("bolt", ThemePalette.connectPillSpeedColor)`,
		`case SdkConnectPillIconSwap: symbol("arrow.left.arrow.right", ThemePalette.textMutedColor)`,
		`case SdkConnectPillIconPostQuantum: symbol("lock", ThemePalette.textMutedColor)`,
		"default: EmptyView()",
		".accessibilityHidden(true)")

	toast := pillStackSection(t, "ConnectPillStack", stack,
		"struct ConnectPillToast: View {", ".allowsHitTesting(false)")
	pillStackInOrder(t, "ConnectPillToast", toast,
		"if let text = ConnectPillText.string(stack.toastKey) {",
		"Text(text) .font(Theme.standard.kitDetailFont) .foregroundColor(ThemePalette.snackbarTextColor)",
		".padding(.vertical, KitSpace.m)",
		".padding(.horizontal, KitSpace.l)",
		"RoundedRectangle(cornerRadius: KitRadius.group, style: .continuous) .fill(ThemePalette.snackbarColor)",
		".id(stack.toastId)",
		".onAppear { ProductUpdatesRow.announce(text) }")

	// near the bottom of the connect screen, 20 pt from the sides, above the
	// location row
	ios := pillStackRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")
	pillStackInOrder(t, "ConnectView-iOS", ios,
		".frame(width: slot.size.width, height: slot.size.height)",
		".overlay(alignment: .bottom) {",
		"ConnectPillToast(stack: connectViewModel.connectPillStack)",
		".padding(.horizontal, KitSpace.xl)",
		".padding(.bottom, (arrangement == .drawer ? max(0, slot.size.height - drawerTop) : 0) + 12)")
	mac := pillStackRead(t, "app/network/Main/Connect/ConnectView-macOS.swift")
	pillStackInOrder(t, "ConnectView-macOS", mac,
		"ConnectButtonView(",
		".frame(maxHeight: .infinity)",
		".overlay(alignment: .bottom) {",
		"ConnectPillToast(stack: connectViewModel.connectPillStack)",
		".frame(maxWidth: 600)",
		".padding(.horizontal, KitSpace.xl)",
		"Spacer().frame(height: KitSpace.xl)",
		"ConnectActions(")

	// the mock's colours, from the theme
	theme := pillStackRead(t, "app/network/Shared/Theme/ThemeManager.swift")
	for _, want := range []string{
		"static let connectPillQualityColor = Color.urPink",
		"static let connectPillSpeedColor = Color( dark: Color(hex: 0x87FB67), light: Color(hex: 0x1B8308) )",
		"static let snackbarColor = Color( dark: Color(hex: 0x1C1C1C), light: Color(hex: 0x101010) )",
		"static let snackbarTextColor = Color( dark: Color.white, light: Color(hex: 0xE9EBEF) )",
	} {
		if !strings.Contains(theme, want) {
			t.Errorf("ThemePalette is not %s", want)
		}
	}
}
