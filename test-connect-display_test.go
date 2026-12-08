package main

import (
	"encoding/json"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The connect screen's status line draws the sdk's display state (owner,
// 2026-12-08: "Fix now, through the SDK"; for Connected, "Extras for all
// apps"). With one provider added and the window minimum unmet this app said
// "Connecting to providers" from the controller's status, windows said
// "Connected" and linux "Finding providers…", and only the desktop apps held
// Connected through a blip and said "Connection degraded" after it. The sdk
// now decides all of it (ConnectViewController.getSnapshot().displayState;
// sdk connect_view_controller_snapshot_test.go pins the rule and the hold on
// a manual clock). Swift cannot be compiled here, so this reads its sources
// with the comments blanked:
//   - the view model reads the snapshot's display state with the status,
//     hears the snapshot listener (the hold ends with no status event), and
//     holds it over a tap as it holds the status;
//   - the status line draws it, with finding providers and degraded in this
//     app's words, and no longer decides connected from the status itself;
//   - both views hand it down, and both words are in the string catalog.
// Run: GOWORK=off go test -count=1 test-connect-display_test.go

func connectDisplayRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func connectDisplayRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(connectDisplayRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// Swift with its comments blanked: line comments and (nested) block
// comments, outside string literals. Line breaks are kept.
func connectDisplayCode(source string) string {
	var code strings.Builder
	inLineComment := false
	blockDepth := 0
	inString := false
	for i := 0; i < len(source); i++ {
		c := source[i]
		switch {
		case inLineComment:
			if c == '\n' {
				inLineComment = false
				code.WriteByte(c)
			}
		case blockDepth > 0:
			if strings.HasPrefix(source[i:], "/*") {
				blockDepth++
				i++
			} else if strings.HasPrefix(source[i:], "*/") {
				blockDepth--
				i++
			} else if c == '\n' {
				code.WriteByte(c)
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				code.WriteByte(source[i+1])
				i++
			} else if c == '"' || c == '\n' {
				inString = false
			}
		default:
			if strings.HasPrefix(source[i:], "//") {
				inLineComment = true
				i++
			} else if strings.HasPrefix(source[i:], "/*") {
				blockDepth = 1
				i++
			} else {
				if c == '"' {
					inString = true
				}
				code.WriteByte(c)
			}
		}
	}
	return code.String()
}

func connectDisplaySwift(t *testing.T, rel string) string {
	t.Helper()
	return connectDisplayCode(connectDisplayRead(t, filepath.Join("app/network", rel)))
}

// Each needle occurs in text, each after the one before it.
func connectDisplayInOrder(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	from := 0
	for _, needle := range needles {
		at := strings.Index(text[from:], needle)
		if at < 0 {
			t.Errorf("%s is missing %q (after the needles before it)", where, needle)
			return
		}
		from += at + len(needle)
	}
}

func connectDisplayNone(t *testing.T, where, text string, needles ...string) {
	t.Helper()
	for _, needle := range needles {
		if strings.Contains(text, needle) {
			t.Errorf("%s must not contain %q", where, needle)
		}
	}
}

// The declaration that starts at signature, through its closing brace.
func connectDisplayBody(t *testing.T, where, text, signature string) string {
	t.Helper()
	start := strings.Index(text, signature)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, signature)
	}
	open := strings.Index(text[start:], "{")
	if open < 0 {
		t.Fatalf("%s: %q has no body", where, signature)
	}
	depth := 0
	for i := start + open; i < len(text); i++ {
		switch text[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return text[start : i+1]
			}
		}
	}
	t.Fatalf("%s: %q does not close", where, signature)
	return ""
}

// The view model reads the snapshot's display state with the status, hears
// the snapshot listener, and holds it over a tap.
func TestConnectDisplayViewModelHoldsTheSdkDisplayState(t *testing.T) {
	model := connectDisplaySwift(t, "Shared/ViewModels/ConnectViewModel.swift")
	connectDisplayInOrder(t, "ConnectViewModel.swift", model,
		"enum ConnectDisplayState: String {",
		`case findingProviders = "FINDING_PROVIDERS"`,
		`case degraded = "DEGRADED"`,
		"private class ConnectSnapshotListener: NSObject, SdkConnectSnapshotListenerProtocol {",
		"func connectSnapshotChanged(_ snapshot: SdkConnectSnapshot?) {")
	connectDisplayInOrder(t, "ConnectViewModel.swift", model,
		"@Published private(set) var displayState: ConnectDisplayState?")
	read := connectDisplayBody(t, "ConnectViewModel.swift", model, "private func readReportedDisplayState() -> Bool")
	connectDisplayInOrder(t, "readReportedDisplayState", read,
		"connectViewController?.getSnapshot()?.displayState",
		"ConnectDisplayState(rawValue: rawDisplayState)",
		"reportedDisplayState = display")
	update := connectDisplayBody(t, "ConnectViewModel.swift", model, "func updateConnectionStatus()")
	connectDisplayInOrder(t, "updateConnectionStatus", update,
		"if readReportedDisplayState() {", "publishConnectionStatus()",
		"readConnectionStatus()")
	listener := connectDisplayBody(t, "ConnectViewModel.swift", model, "private func addSnapshotListener()")
	connectDisplayInOrder(t, "addSnapshotListener", listener,
		"ConnectSnapshotListener {", "self?.updateConnectionStatus()",
		"snapshotListenerSub = connectViewController?.add(listener)")
	connectDisplayInOrder(t, "ConnectViewModel.swift", model,
		"self.addConnectionStatusListener()", "self.addSnapshotListener()")
	publish := connectDisplayBody(t, "ConnectViewModel.swift", model, "private func publishConnectionStatus()")
	connectDisplayInOrder(t, "publishConnectionStatus", publish,
		"if startConnectTask == nil && pendingConnectCommandStatus == nil",
		"!reportedConnectionStatusFromLocation, let reportedDisplayState {",
		"display = reportedDisplayState",
		"display = status.map { ConnectDisplayState(shownStatus: $0) }",
		"displayState = display")
}

// The status line draws the sdk's display state in this app's words, and both
// connect views hand it down.
func TestConnectDisplayStatusLineDrawsTheSdkDisplayState(t *testing.T) {
	indicator := connectDisplaySwift(t, "Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift")
	message := connectDisplayBody(t, "ConnectStatusIndicator.swift", indicator, "var statusMsg: String")
	connectDisplayInOrder(t, "ConnectStatusIndicator.statusMsg", message,
		"switch displayState {",
		`case .connecting: return String(localized: "Connecting to providers")`,
		`case .findingProviders: return String(localized: "Finding providers…")`,
		"case .connected:",
		`case .degraded: return String(localized: "Connection degraded — reconnecting")`,
		`case .failed: return String(localized: "Couldn't connect")`)
	connectDisplayNone(t, "ConnectStatusIndicator.statusMsg", message, "switch connectionStatus")
	color := connectDisplayBody(t, "ConnectStatusIndicator.swift", indicator, "var statusMsgIconColor: Color")
	connectDisplayNone(t, "ConnectStatusIndicator.statusMsgIconColor", color, "switch connectionStatus", "switch displayState")

	button := connectDisplaySwift(t, "Main/Connect/ConnectButton/ConnectButtonView.swift")
	connectDisplayInOrder(t, "ConnectButtonView.swift", button,
		"var displayState: ConnectDisplayState? = nil",
		"ConnectStatusIndicator(", "displayState: displayState")
	for _, view := range []string{"Main/Connect/ConnectView-iOS.swift", "Main/Connect/ConnectView-macOS.swift"} {
		connectDisplayInOrder(t, view, connectDisplaySwift(t, view),
			"ConnectButtonView(", "displayState: connectViewModel.displayState,")
	}
}

// Both words are in the string catalog, translated into every language.
func TestConnectDisplayStringsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	data := connectDisplayRead(t, "app/network/Shared/Resources/Localizable.xcstrings")
	if err := json.Unmarshal([]byte(data), &catalog); err != nil {
		t.Fatal(err)
	}
	connected, ok := catalog.Strings["Connected to %d providers"]
	languages := len(connected.Localizations)
	if !ok || languages < 2 {
		t.Fatalf("the catalog's connected line is missing or untranslated (%d languages)", languages)
	}
	for _, key := range []string{"Finding providers…", "Connection degraded — reconnecting", "Connected"} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("Localizable.xcstrings has no %q", key)
			continue
		}
		if len(entry.Localizations) < languages {
			t.Errorf("%q is in %d languages, the connected line in %d", key, len(entry.Localizations), languages)
		}
	}
}

// The processing line and the dot's tone are the sdk's (owner, 2026-12-08:
// every app shows the same "Processing subscription balance..." while a
// purchase is confirmed, and degraded takes the failure colour as failed
// does): the indicator asks SdkConnectStatusNoticeFor and SdkConnectDotToneFor
// with the display state it shows, and colours each tone.
func TestConnectDisplayProcessingAndToneAreTheSdks(t *testing.T) {
	indicator := connectDisplaySwift(t, "Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift")
	connectDisplayInOrder(t, "ConnectStatusIndicator.swift", indicator,
		"var statusNotice: String {", "SdkConnectStatusNoticeFor(isPollingSubscriptionBalance)",
		"var dotTone: String {", `SdkConnectDotToneFor(displayState?.rawValue ?? "", statusNotice)`)
	color := connectDisplayBody(t, "ConnectStatusIndicator.swift", indicator, "var statusMsgIconColor: Color")
	connectDisplayInOrder(t, "ConnectStatusIndicator.statusMsgIconColor", color,
		"if statusNotice == SdkConnectStatusNoticeProcessing {", "return toneColor",
		"} else {", "return toneColor")
	tone := connectDisplayBody(t, "ConnectStatusIndicator.swift", indicator, "private var toneColor: Color")
	connectDisplayInOrder(t, "ConnectStatusIndicator.toneColor", tone,
		"case SdkConnectDotToneConnected: return ThemePalette.connectAddedColor",
		"case SdkConnectDotToneConnecting: return ThemePalette.connectingStatusColor",
		"case SdkConnectDotToneFailure: return ThemePalette.connectFailedColor",
		"default: return ThemePalette.accentDotColor")
	message := connectDisplayBody(t, "ConnectStatusIndicator.swift", indicator, "var statusMsg: String")
	connectDisplayInOrder(t, "ConnectStatusIndicator.statusMsg", message,
		"if statusNotice == SdkConnectStatusNoticeProcessing {",
		`return String(localized: "Processing subscription balance...")`)
	connectDisplayNone(t, "ConnectStatusIndicator.statusMsg", message, "if (isPollingSubscriptionBalance)")
}
