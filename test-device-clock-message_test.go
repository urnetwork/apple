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

// THE DEVICE CLOCK MESSAGE (owner 2026-12-18, "Server-clock offset + tell the
// user"; sdk device_clock.go and cant_reach.go DeviceClockWrongOnStall).
//
// connect judges signed deadlines on URnetwork's clock as the device measures
// it, so a device whose clock is hours off still connects; the clock is still
// wrong, and other checks fail for it. The sdk says so in the window status:
// DeviceClockWrong and DeviceClockSkewMillis, and the diagnosis
// device-clock-wrong where it would have said platform-unreachable. The apps
// draw it:
//   - a turn of the diagnosis to device-clock-wrong (the sdk's
//     DeviceClockWrongOnStall, once per turn) shows the message prominently,
//     in place of the "Can't reach URnetwork" prompt, and never opens the
//     connection region picker;
//   - while connected, DeviceClockWrong shows the same message as a quieter
//     banner in the connect drawer;
//   - the words are the localizations keys device_clock_ahead and
//     device_clock_behind, with the skew's magnitude in the platform's own
//     duration words; a tap opens the date and time settings where the
//     platform allows it (macOS), the app's page in Settings on iOS.
//
// The sdk owns the state, so no app rule of its own: the turn is the sdk's
// function, and the diagnosis's name appears nowhere in the app.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-device-clock-message_test.go

func deviceClockRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func deviceClockReadRaw(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(deviceClockRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func deviceClockRead(t *testing.T, rel string) string {
	t.Helper()
	return deviceClockCode(deviceClockReadRaw(t, rel))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func deviceClockCode(source string) string {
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
func deviceClockSection(t *testing.T, where, code, from, to string) string {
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
func deviceClockInOrder(t *testing.T, where, code string, parts ...string) {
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

const deviceClockModel = "app/network/Shared/ViewModels/DeviceClockMessage.swift"

// The message's state is the sdk's: the turn is DeviceClockWrongOnStall, the
// banner WindowStatus.DeviceClockWrong, the duration DeviceClockSkewMillis.
func TestDeviceClockMessageDrawsTheSdkState(t *testing.T) {
	model := deviceClockRead(t, deviceClockModel)

	report := deviceClockSection(t, "DeviceClockMessage", model, "struct WindowReport: Equatable {", "enum DeviceClockMessageStyle")
	deviceClockInOrder(t, "WindowReport", report,
		"init(_ windowStatus: SdkWindowStatus?) {",
		"stallReason: windowStatus?.stallReason ?? \"\"",
		"deviceClockWrong: windowStatus?.deviceClockWrong ?? false",
		"deviceClockSkewMillis: windowStatus?.deviceClockSkewMillis ?? 0")

	state := deviceClockSection(t, "DeviceClockMessage", model, "struct DeviceClockMessageState: Equatable {", "final class DeviceClockMessage")
	deviceClockInOrder(t, "DeviceClockMessageState", state,
		"mutating func noteWindow(previousStallReason: String, report: WindowReport) {",
		"deviceClockWrong = report.deviceClockWrong",
		"skewMillis = report.deviceClockSkewMillis",
		"if SdkDeviceClockWrongOnStall(previousStallReason, report.stallReason) {",
		"prominent = true",
		"} else if prominent && !SdkDeviceClockWrongOnStall(\"\", report.stallReason) {",
		"prominent = false",
		"var style: DeviceClockMessageStyle? {",
		"if prominent {", "return .prominent",
		"if connected && deviceClockWrong {", "return .banner",
		"return nil")

	// no rule of the app's own: the diagnosis's name is nowhere in the app
	err := filepath.WalkDir(filepath.Join(deviceClockRoot(t), "app/network"), func(path string, entry os.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if strings.Contains(deviceClockCode(string(data)), "device-clock-wrong") {
			t.Errorf("%s names device-clock-wrong: the sdk's DeviceClockWrongOnStall decides", path)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// Every window report reaches the message with the diagnosis before it, as it
// reaches the can't-reach prompt, and the connection decides the banner.
func TestWindowReportsReachTheDeviceClockMessage(t *testing.T) {
	viewModel := deviceClockRead(t, "app/network/Shared/ViewModels/ConnectViewModel.swift")

	listener := deviceClockSection(t, "ConnectViewModel", viewModel,
		"func makeWindowStatusListener() -> CantReachWindowStatusListener {", "private func refreshWindowStatus()")
	deviceClockInOrder(t, "makeWindowStatusListener", listener,
		"let report = WindowReport(windowStatus)",
		"DispatchQueue.main.async {",
		"self.applyWindowDiagnosis(report)")

	refresh := deviceClockSection(t, "ConnectViewModel", viewModel,
		"private func refreshWindowStatus() {", "func makeContractStatusListener()")
	deviceClockInOrder(t, "refreshWindowStatus", refresh,
		"let read = WindowReportReadWork(device: device)",
		"let report = read.run()",
		"self.applyWindowDiagnosis(report)",
		"private func applyWindowDiagnosis(_ report: WindowReport) {",
		"CantReachUrnetworkPrompt.shared.reportStall( previousStallReason: windowStallReason, stallReason: report.stallReason )",
		"DeviceClockMessage.shared.report(previousStallReason: windowStallReason, report)",
		"windowStallReason = report.stallReason",
		"noteReach()")

	read := deviceClockSection(t, "ConnectViewModel", viewModel,
		"private struct WindowReportReadWork: @unchecked Sendable {", "}")
	deviceClockInOrder(t, "WindowReportReadWork", read,
		"let device: SdkDeviceRemote",
		"func run() -> WindowReport {",
		"WindowReport(device.getWindowStatus())")

	// another device's window starts from nothing: no diagnosis, no measure
	end := deviceClockSection(t, "ConnectViewModel", viewModel,
		"private func endWindowDiagnosis(unlessOf device: SdkDeviceRemote?) {", "private func closeOnCommandQueue(")
	deviceClockInOrder(t, "endWindowDiagnosis", end, "applyWindowDiagnosis(WindowReport())")

	reach := deviceClockSection(t, "ConnectViewModel", viewModel, "private func noteReach() {", "private func addSelectedLocationListener()")
	deviceClockInOrder(t, "noteReach", reach,
		"DeviceClockMessage.shared.noteConnection(connected: connectionStatus == .connected)")
}

// The prominent message shows where the can't-reach prompt does, in its place,
// and offers no connection region: the clock branch opens no picker. The
// notices at the top right make way for it as they do for the prompt.
func TestTheDeviceClockMessageTakesTheCantReachPromptsPlace(t *testing.T) {
	picker := deviceClockRead(t, "app/network/Shared/Views/ConnectionRegionPicker.swift")
	overlay := deviceClockSection(t, "ConnectionRegionPicker", picker,
		"struct CantReachUrnetworkOverlay: View {", "struct ConnectionRegionSettingsSection")
	deviceClockInOrder(t, "CantReachUrnetworkOverlay", overlay,
		"@ObservedObject var deviceClock: DeviceClockMessage = .shared",
		"if deviceClock.state.style == .prominent {",
		"DeviceClockMessageBanner( style: .prominent, skewMillis: deviceClock.state.skewMillis, dismiss: deviceClock.dismiss )",
		"} else if prompt.visible {",
		"CantReachUrnetworkBanner(")
	clockBranch := deviceClockSection(t, "CantReachUrnetworkOverlay", overlay,
		"if deviceClock.state.style == .prominent {", "} else if prompt.visible {")
	if strings.Contains(clockBranch, "presentPicker") || strings.Contains(clockBranch, "store.setup") {
		t.Error("the device clock message opens the connection region picker: no region helps a wrong clock")
	}

	indicator := deviceClockRead(t, "app/network/Shared/Views/Connect/SlowInternetIndicator.swift")
	for _, overlay := range []struct{ from, to, hidden string }{
		{"struct SlowInternetPillOverlay: View {", "struct KillSwitchNoticeOverlay",
			"hidden: cantReachPrompt.visible || deviceClock.state.style == .prominent"},
		{"struct KillSwitchNoticeOverlay: View {", "struct SystemStopNoticeOverlay",
			"visible: visible && !cantReachPrompt.visible && deviceClock.state.style != .prominent"},
		{"struct SystemStopNoticeOverlay: View {", "#endif",
			"visible: visible && !cantReachPrompt.visible && deviceClock.state.style != .prominent"},
	} {
		section := deviceClockSection(t, "SlowInternetIndicator", indicator, overlay.from, overlay.to)
		deviceClockInOrder(t, overlay.from, section,
			"@ObservedObject private var deviceClock = DeviceClockMessage.shared", overlay.hidden)
	}
}

// While connected the quieter banner shows in the connect drawer, above its
// buttons, on the phone, the split screen and the Mac alike (ConnectActions).
func TestConnectedDeviceClockBannerInTheConnectDrawer(t *testing.T) {
	actions := deviceClockRead(t, "app/network/Main/Connect/ConnectActions/ConnectActions.swift")
	section := deviceClockSection(t, "ConnectActions", actions,
		"private var actionButtonsSection: some View {", "if actionButtons.upgrade {")
	deviceClockInOrder(t, "actionButtonsSection", section, "DeviceClockConnectedBanner()")

	views := deviceClockRead(t, "app/network/Shared/Views/DeviceClockMessageViews.swift")
	banner := deviceClockSection(t, "DeviceClockMessageViews", views,
		"struct DeviceClockConnectedBanner: View {", "DeviceClockMessageBanner(style: .banner, skewMillis: message.state.skewMillis)")
	deviceClockInOrder(t, "DeviceClockConnectedBanner", banner,
		"@ObservedObject var message: DeviceClockMessage = .shared",
		"if message.state.style == .banner {")

	// both styles draw the one message and open the settings on a tap
	message := deviceClockSection(t, "DeviceClockMessageViews", views,
		"struct DeviceClockMessageBanner: View {", "struct DeviceClockConnectedBanner")
	deviceClockInOrder(t, "DeviceClockMessageBanner", message,
		"Button(action: DeviceClockSettings.open) {",
		"Text(DeviceClockMessageText.message(skewMillis: skewMillis))",
		".accessibilityHint(Text(\"Open Settings\"))",
		"if let dismiss {")
}

// The two strings, word for word as the store's device_clock_ahead and
// device_clock_behind, which apple looks up by their English with %@: the
// duration is the platform's formatter's, in full words, at most its two
// largest units down to the minute (owner 2026-12-19, "Two largest units":
// "8 hours", "1 hour, 12 minutes", "55 years, 11 months"), of the skew's
// magnitude; "behind" for a negative skew.
func TestDeviceClockMessageWordsAreTheStores(t *testing.T) {
	const ahead = "This device's clock is %@ ahead. Turn on setting the date and time automatically, then connect again."
	const behind = "This device's clock is %@ behind. Turn on setting the date and time automatically, then connect again."

	model := deviceClockRead(t, deviceClockModel)
	text := deviceClockSection(t, "DeviceClockMessage", model, "enum DeviceClockMessageText {", "enum DeviceClockSettings {")
	swiftCall := func(key string) string {
		return "String(localized: \"" + strings.Replace(key, "%@", `\(duration)`, 1) + "\")"
	}
	deviceClockInOrder(t, "DeviceClockMessageText", text,
		"static func duration(skewMillis: Int64, locale: Locale = DeviceClockMessageText.messageLocale) -> String {",
		"let formatter = DateComponentsFormatter()",
		"calendar.locale = locale",
		"formatter.unitsStyle = .full",
		"formatter.allowedUnits = [.year, .month, .day, .hour, .minute]",
		"formatter.maximumUnitCount = 2",
		"TimeInterval(skewMillis.magnitude) / 1000",
		// the formatter rounds the last unit it shows ("55 years, 12
		// months"): the units under the two largest go first
		"calendar.dateComponents(Set(durationUnits), from: now, to: now.addingTimeInterval(seconds))",
		"if shown < 2 {",
		"components.setValue(0, for: unit)",
		"formatter.string(from: components)",
		"static func message(skewMillis: Int64, locale: Locale = DeviceClockMessageText.messageLocale) -> String {",
		"let duration = Self.duration(skewMillis: skewMillis, locale: locale)",
		"if skewMillis < 0 {",
		"return "+swiftCall(behind),
		"return "+swiftCall(ahead))
	if strings.Contains(text, ".second") {
		t.Error("the duration is to the minute at the finest, never in seconds")
	}

	// the catalog, generated from the store, has both, translated
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(deviceClockReadRaw(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{ahead, behind} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("Localizable.xcstrings has no %q: regenerate it from the localizations store", key)
			continue
		}
		for _, locale := range []string{"en", "de", "ja", "ru", "zh-Hans"} {
			if _, ok := entry.Localizations[locale]; !ok {
				t.Errorf("Localizable.xcstrings %q has no %s", key, locale)
			}
		}
	}

	// and the store beside this checkout, when there is one, says the same
	for name, key := range map[string]string{"device_clock_ahead": ahead, "device_clock_behind": behind} {
		data, err := os.ReadFile(filepath.Join(deviceClockRoot(t), "..", "localizations", "keys", name+".yaml"))
		if err != nil {
			t.Logf("no localizations store beside this checkout (%v): the catalog alone checked", err)
			continue
		}
		source := regexp.MustCompile(`(?m)^source: "(.*)"$`).FindStringSubmatch(string(data))
		if source == nil || source[1] != key {
			t.Errorf("localizations %s source is not %q", name, key)
		}
		if !regexp.MustCompile(`(?m)^  - apple$`).Match(data) {
			t.Errorf("localizations %s is not tagged apple", name)
		}
	}
}

// A tap opens System Settings > Date & Time on the Mac. iOS has no public
// link to Date & Time, only the app's own page in Settings; a private
// Settings URL (App-prefs:, prefs:root) is refused by App Review.
func TestTappingTheDeviceClockMessageOpensTheDateAndTimeSettings(t *testing.T) {
	model := deviceClockRead(t, deviceClockModel)
	open := deviceClockSection(t, "DeviceClockMessage", model, "enum DeviceClockSettings {", "#endif")
	deviceClockInOrder(t, "DeviceClockSettings.open", open,
		"static func open() {",
		"#if os(iOS)",
		"URL(string: UIApplication.openSettingsURLString)",
		"UIApplication.shared.open(url)",
		"#elseif os(macOS)",
		`URL(string: "x-apple.systempreferences:com.apple.Date-Time-Settings.extension")`,
		"NSWorkspace.shared.open(url)")
	lower := strings.ToLower(model)
	for _, private := range []string{"app-prefs:", "prefs:root"} {
		if strings.Contains(lower, private) {
			t.Errorf("DeviceClockSettings uses the private Settings URL %q", private)
		}
	}
}
