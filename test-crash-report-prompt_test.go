package main

import (
	"encoding/json"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strings"
	"testing"
)

// The crash report prompt (owner, 2026-12-08: "Store the recent crash reports
// by default, and then on next start if there are any stored, ask the user if
// they want to send."). The sdk decides all of it: its CrashReportStore keeps
// the reports and its CrashReportViewController says when the dialog shows
// and sends or forgets them (crash_reports_test.go). The app only hands the
// store MetricKit's payloads, opens the controller, draws its dialog and calls
// its actions. Swift that cannot be compiled here, so this reads its sources:
//   - the store opens at launch, in the app's own Application Support, before
//     the MetricKit subscriber starts, and the subscriber hands it every
//     diagnostic payload, past and new, on its queue;
//   - the controller opens once the first screen shows, on the network
//     space's api, and closes with the space and at the app's quit;
//   - the dialog, on the root view of the iOS, macOS and direct-download
//     apps, draws only the sdk's ShowPrompt, and its buttons call only Send
//     and Don't send;
//   - nothing else in the app sends a report, no extension keeps one, and no
//     setting turns any of it on or off;
//   - the three strings are in the catalog, translated.
// Run: GOWORK=off go test -count=1 test-crash-report-prompt_test.go

const (
	crashReportPromptSourcePath = "app/network/Shared/ViewModels/CrashReportPrompt.swift"
	crashReportPromptAppPath    = "app/network/NetworkApp.swift"
	crashReportPromptExitPath   = "app/network/Shared/AppExitDiagnostics.swift"

	crashReportPromptMessage  = "The app closed unexpectedly. Send the crash report to help us fix it?"
	crashReportPromptSend     = "Send"
	crashReportPromptDontSend = "Don't send"
)

// The root of the apple repo.
func crashReportPromptRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func crashReportPromptReadFile(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(crashReportPromptRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// A Swift source as code: comments gone, every run of white space one space.
func crashReportPromptRead(t *testing.T, rel string) string {
	t.Helper()
	return crashReportPromptCode(crashReportPromptReadFile(t, rel))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func crashReportPromptCode(source string) string {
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
func crashReportPromptSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s has no %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end+len(to)]
}

// Each part occurs after the one before it.
func crashReportPromptInOrder(t *testing.T, where, code string, parts ...string) {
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

// Every Swift source under app/ as code, by path from the repo root: the
// apps, the extensions, the widgets and the helpers, not the test targets.
func crashReportPromptAppSources(t *testing.T) map[string]string {
	t.Helper()
	root := crashReportPromptRoot(t)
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
		sources[filepath.ToSlash(rel)] = crashReportPromptCode(string(data))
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

// The store opens once, at launch, before the MetricKit subscriber starts,
// with the same gate as the subscriber; the prompt and the subscriber share
// it, so a report the subscriber keeps reaches the prompt's controller. Its
// directory is the app's own Application Support/crash-reports, not the app
// group container, left out of the device's backups (the reports stay on the
// device until the user answers Send), and its platform is the app's: macos on
// the Mac app, ios on iPhone and iPad (and the iOS app on a Mac).
func TestCrashReportStoreOpensAtLaunchBeforeTheSubscriber(t *testing.T) {
	app := crashReportPromptRead(t, crashReportPromptAppPath)
	if !strings.Contains(app, "@StateObject private var crashReportPrompt: CrashReportPrompt") {
		t.Error("NetworkApp keeps no CrashReportPrompt for the app's run")
	}
	crashReportPromptInOrder(t, "NetworkApp.init", app,
		"DiagnosticsLogLocation.configure(processName: DiagnosticsLogLocation.appProcessName)",
		`let hostsUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil`,
		"let crashReportStore = startupMode.allowsStartupInitialization && !hostsUnitTests && !CrashReportPrompt.launchedByUITest(ProcessInfo.processInfo.arguments) ? CrashReportPrompt.openStore() : nil",
		"_crashReportPrompt = StateObject(wrappedValue: CrashReportPrompt(store: crashReportStore))",
		"#if canImport(MetricKit)",
		"if startupMode.allowsStartupInitialization && !hostsUnitTests { AppExitDiagnostics.shared.start(crashReportStore: crashReportStore) }",
		"#endif")

	opens := 0
	for rel, code := range crashReportPromptAppSources(t) {
		opens += strings.Count(code, "CrashReportPrompt.openStore()")
		if strings.Contains(code, "SdkNewCrashReportStore(") && rel != crashReportPromptSourcePath {
			t.Errorf("%s opens a crash report store: only CrashReportPrompt.openStore does", rel)
		}
	}
	if opens != 1 {
		t.Errorf("the store is opened %d times; want once, at launch", opens)
	}

	prompt := crashReportPromptRead(t, crashReportPromptSourcePath)
	openStore := crashReportPromptSection(t, "CrashReportPrompt", prompt,
		"static func openStore() -> SdkCrashReportStore? {", "return SdkNewCrashReportStore(")
	crashReportPromptInOrder(t, "openStore", prompt,
		"static func openStore() -> SdkCrashReportStore? {",
		"guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }",
		`var directory = base.appendingPathComponent("crash-reports", isDirectory: true)`,
		// kept on the device only: never in an iCloud or computer backup
		"try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)",
		"var backup = URLResourceValues() backup.isExcludedFromBackup = true try? directory.setResourceValues(backup)",
		"#if os(macOS) let platform = SdkEventPlatformMacos #else let platform = SdkEventPlatformIos #endif",
		"return SdkNewCrashReportStore(directory.path(percentEncoded: false), platform) }")
	for _, shared := range []string{"containerURL(", "SecurityApplicationGroup", "appGroup", "AppGroup"} {
		if strings.Contains(openStore, shared) {
			t.Errorf("openStore uses %q: the store is the app process's own, not the app group's", shared)
		}
	}
}

// Every diagnostic payload also goes to the store: the past ones MetricKit
// kept, read once at start, and each new one, with its json and its own
// times, on the subscriber's queue. The exit diagnostics log stays as it was.
func TestCrashReportSubscriberHandsEveryPayloadToTheStore(t *testing.T) {
	exit := crashReportPromptRead(t, crashReportPromptExitPath)

	start := crashReportPromptSection(t, "AppExitDiagnostics", exit,
		"func start(crashReportStore: SdkCrashReportStore?) {", "Self.log(metricPayloads: metricManager.pastPayloads)")
	crashReportPromptInOrder(t, "start", start,
		"guard !started else { return }",
		"started = true",
		"self.crashReportStore = crashReportStore",
		"MXMetricManager.shared.add(self)",
		"queue.async {",
		"let metricManager = MXMetricManager.shared",
		"let pastDiagnosticPayloads = metricManager.pastDiagnosticPayloads",
		"Self.log(diagnosticPayloads: pastDiagnosticPayloads)")
	crashReportPromptInOrder(t, "start", exit,
		"Self.log(metricPayloads: metricManager.pastPayloads)",
		"Self.keep(diagnosticPayloads: pastDiagnosticPayloads, in: crashReportStore) } }")

	crashReportPromptInOrder(t, "didReceive", exit,
		"func didReceive(_ payloads: [MXDiagnosticPayload]) { queue.async { Self.log(diagnosticPayloads: payloads) Self.keep(diagnosticPayloads: payloads, in: self.crashReportStore) } }")
	// the metric payloads carry no crash or hang
	metrics := crashReportPromptSection(t, "AppExitDiagnostics", exit,
		"func didReceive(_ payloads: [MXMetricPayload]) {", "} }")
	if strings.Contains(metrics, "keep(") {
		t.Error("the metric payloads go to the crash report store")
	}
	if count := strings.Count(exit, "Self.keep(diagnosticPayloads:"); count != 2 {
		t.Errorf("the payloads reach the store from %d places; want start's past payloads and didReceive's new ones", count)
	}

	crashReportPromptInOrder(t, "keep", exit,
		"private static func keep(diagnosticPayloads: [MXDiagnosticPayload], in crashReportStore: SdkCrashReportStore?) {",
		"guard let crashReportStore else { return }",
		"for payload in diagnosticPayloads {",
		"guard let payloadJson = String(data: payload.jsonRepresentation(), encoding: .utf8) else { continue }",
		"_ = crashReportStore.addMetricKitDiagnosticPayload( payloadJson, beginMillis: unixMillis(payload.timeStampBegin), endMillis: unixMillis(payload.timeStampEnd) )",
		"} }")

	// the exit diagnostics log, as it was
	crashReportPromptInOrder(t, "log", exit,
		"private static func log(diagnosticPayloads: [MXDiagnosticPayload]) {",
		"SdkLogMetricKitDiagnosticPayload( payloadJson, unixMillis(payload.timeStampBegin), unixMillis(payload.timeStampEnd) )")
}

// The dialog draws only the sdk's ShowPrompt, in the owner's words, and its
// buttons call only Send and Don't send; only they answer it. The app reads
// nothing else of the snapshot and keeps no rule of its own.
func TestCrashReportDialogDrawsOnlyTheSdkPrompt(t *testing.T) {
	prompt := crashReportPromptRead(t, crashReportPromptSourcePath)

	dialog := crashReportPromptSection(t, "CrashReportPrompt", prompt,
		"struct CrashReportPromptDialog: ViewModifier {", "#endif } }")
	crashReportPromptInOrder(t, "CrashReportPromptDialog", dialog,
		"@ObservedObject var prompt: CrashReportPrompt",
		"let deviceManager: DeviceManager",
		".alert( String(localized: \""+crashReportPromptMessage+"\"), isPresented: Binding( get: { prompt.showPrompt }, set: { _ in } ) ) {",
		"Button(String(localized: \""+crashReportPromptSend+"\")) { prompt.send() }",
		"Button(String(localized: \""+crashReportPromptDontSend+"\"), role: .cancel) { prompt.dontSend() }",
		"}")
	if count := strings.Count(dialog, "Button("); count != 2 {
		t.Errorf("the dialog has %d buttons; want Send and Don't send", count)
	}
	if count := strings.Count(dialog, ".alert("); count != 1 {
		t.Errorf("%d alerts; want the one dialog", count)
	}

	// the dialog shows while the snapshot says, read from the controller; it
	// starts hidden and goes with a closed controller
	const declaration = "@Published private(set) var showPrompt = false"
	if strings.Count(prompt, declaration) != 1 {
		t.Errorf("CrashReportPrompt has no %q", declaration)
	}
	assignments := regexp.MustCompile(`showPrompt = (\w+)`).FindAllStringSubmatch(strings.Replace(prompt, declaration, "", 1), -1)
	set := []string{}
	for _, assignment := range assignments {
		set = append(set, assignment[1])
	}
	sort.Strings(set)
	if strings.Join(set, ",") != "false,next" {
		t.Errorf("showPrompt is set to %v; want the snapshot's value, and false as the controller closes", set)
	}
	crashReportPromptInOrder(t, "update", prompt,
		"private func update(generation: Int) {",
		"guard generation == self.generation, let controller else { return }",
		"let next = controller.getSnapshot()?.showPrompt ?? false",
		"if next != showPrompt { showPrompt = next }")
	for _, rule := range []string{"reportCount", "sendingCount", "ReportCount", "SendingCount"} {
		if strings.Contains(prompt, rule) {
			t.Errorf("CrashReportPrompt reads %q: the sdk decides when the dialog shows", rule)
		}
	}

	// the buttons' actions are the controller's, and nothing else
	crashReportPromptInOrder(t, "send", prompt,
		"func send() {", "controller?.send()", "update(generation: generation) }")
	crashReportPromptInOrder(t, "dontSend", prompt,
		"func dontSend() {", "controller?.dontSend()", "update(generation: generation) }")
	for _, call := range []string{"controller?.send()", "controller?.dontSend()", "prompt.send()", "prompt.dontSend()"} {
		if count := strings.Count(prompt, call); count != 1 {
			t.Errorf("%q occurs %d times; want once", call, count)
		}
	}
}

// The controller opens on the store once the first screen shows and the
// network space is bound, on the space's api, and starts; a replaced space
// closes it and opens the next; the app's quit closes it. The listener hops
// to the main actor and reads the newest snapshot.
func TestCrashReportControllerFollowsTheAppsScope(t *testing.T) {
	prompt := crashReportPromptRead(t, crashReportPromptSourcePath)

	if !strings.Contains(prompt, "@MainActor final class CrashReportPrompt: ObservableObject {") {
		t.Error("CrashReportPrompt is not a main actor observable object")
	}
	crashReportPromptInOrder(t, "screenShown", prompt,
		"func screenShown(networkSpace: SdkNetworkSpace?) {",
		"shown = true",
		"follow(networkSpace: networkSpace) }")
	crashReportPromptInOrder(t, "follow", prompt,
		"func follow(networkSpace: SdkNetworkSpace?) {",
		"guard shown, networkSpace !== self.networkSpace else { return }",
		"close()",
		"self.networkSpace = networkSpace",
		"guard let store, let api = networkSpace?.getApi(), let controller = api.openCrashReportViewController(store) else { return }",
		"self.controller = controller",
		"let generation = self.generation",
		"listenerSub = controller.add(CrashReportListener { [weak self] in",
		"DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(generation: generation) } }",
		"})",
		"controller.start()",
		"update(generation: generation) }")
	crashReportPromptInOrder(t, "close", prompt,
		"func close() {",
		"generation += 1",
		"networkSpace = nil",
		"listenerSub?.close()",
		"listenerSub = nil",
		"controller?.close()",
		"controller = nil",
		"if showPrompt { showPrompt = false } }")
	crashReportPromptInOrder(t, "CrashReportListener", prompt,
		"private final class CrashReportListener: NSObject, SdkCrashReportListenerProtocol {",
		"func crashReportChanged(_ snapshot: SdkCrashReportSnapshot?) { callback() }")

	dialog := crashReportPromptSection(t, "CrashReportPrompt", prompt,
		"struct CrashReportPromptDialog: ViewModifier {", "#endif } }")
	crashReportPromptInOrder(t, "CrashReportPromptDialog", dialog,
		".onAppear { prompt.screenShown(networkSpace: deviceManager.networkSpace) }",
		".onReceive(deviceManager.$networkSpace) { networkSpace in prompt.follow(networkSpace: networkSpace) }",
		"#if os(macOS) .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in prompt.close() }",
		"#else .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in prompt.close() }",
		"#endif")
	if count := strings.Count(prompt, "controller.start()"); count != 1 {
		t.Errorf("the controller is started in %d places; want once, as it opens", count)
	}
}

// The dialog is on the root view of the iOS app and of the Mac app, whose
// branch the direct-download build compiles too; both app targets compile
// the file.
func TestCrashReportDialogOnTheRootViewOfEveryApp(t *testing.T) {
	source := crashReportPromptReadFile(t, crashReportPromptAppPath)
	body := source[strings.Index(source, "var body: some Scene {"):]
	ios := strings.Index(body, "#if os(iOS)")
	mac := strings.Index(body, "#elseif os(macOS)")
	end := strings.Index(body, ".defaultSize(")
	if ios < 0 || mac < ios || end < mac {
		t.Fatal("NetworkApp's scene no longer has its iOS and macOS root views")
	}
	const dialog = ".modifier(CrashReportPromptDialog(prompt: crashReportPrompt, deviceManager: deviceManager))"
	if count := strings.Count(body[ios:mac], dialog); count != 1 {
		t.Errorf("the iOS root view has the dialog %d times; want once", count)
	}
	macRoot := body[mac:end]
	if count := strings.Count(macRoot, dialog); count != 1 {
		t.Errorf("the macOS root view has the dialog %d times; want once", count)
	}
	// in every build of each app: under no #if of its own
	for name, root := range map[string]string{"iOS": body[ios+len("#if os(iOS)") : mac], "macOS": macRoot} {
		at := strings.Index(root, dialog)
		if at >= 0 && strings.Count(root[:at], "#if ") != strings.Count(root[:at], "#endif") {
			t.Errorf("the %s dialog is inside an #if block (such as DIRECT_DOWNLOAD or DEBUG): every build draws it", name)
		}
	}
	if strings.Count(source, dialog) != 2 {
		t.Errorf("NetworkApp draws the dialog %d times; want once per root view", strings.Count(source, dialog))
	}

	project := crashReportPromptReadFile(t, "app/app.xcodeproj/project.pbxproj")
	targets := regexp.MustCompile(`fileSystemSynchronizedGroups = \(\n\t\t\t\tD1B95A512CEBDD6900542E0E /\* network \*/,\n\t\t\t\);\n\t\t\tname = (\w+);`).FindAllStringSubmatch(project, -1)
	names := []string{}
	for _, target := range targets {
		names = append(names, target[1])
	}
	if strings.Join(names, ",") != "URnetworkDirect,URnetwork" {
		t.Fatalf("app/network is compiled by %v, want both app targets", names)
	}
	if !strings.HasPrefix(crashReportPromptSourcePath, "app/network/") {
		t.Fatal("CrashReportPrompt is outside app/network")
	}
}

// Only the prompt sends: the app opens the controller once, calls its Send
// once (the dialog's Send) and hands the store payloads from one place (the
// subscriber); nothing else opens the controller, keeps or reads the store,
// or names the upload's route; no extension or widget touches crash reports
// (only the app process keeps them); and no setting turns the store or the
// dialog on or off.
func TestCrashReportsHaveNoOtherSendPathAndNoSwitch(t *testing.T) {
	sources := crashReportPromptAppSources(t)
	for call, want := range map[string]int{
		"openCrashReportViewController(":  1,
		"controller?.send()":              1,
		"controller?.dontSend()":          1,
		".addMetricKitDiagnosticPayload(": 1,
		"SdkNewCrashReportStore(":         1,
	} {
		count := 0
		for _, code := range sources {
			count += strings.Count(code, call)
		}
		if count != want {
			t.Errorf("the app calls %q %d times; want %d", call, count, want)
		}
	}
	only := map[string][]string{
		"openCrashReportViewController": {crashReportPromptSourcePath},
		"SdkCrashReportViewController":  {crashReportPromptSourcePath},
		"SdkNewCrashReportStore":        {crashReportPromptSourcePath},
		`"crash-reports"`:               {crashReportPromptSourcePath},
		"addMetricKitDiagnosticPayload": {crashReportPromptExitPath},
		"CrashReportPrompt":             {crashReportPromptSourcePath, crashReportPromptAppPath},
		"SdkCrashReportStore":           {crashReportPromptSourcePath, crashReportPromptExitPath},
	}
	for rel, code := range sources {
		for symbol, allowed := range only {
			if !strings.Contains(code, symbol) {
				continue
			}
			ok := false
			for _, path := range allowed {
				ok = ok || rel == path
			}
			if !ok {
				t.Errorf("%s uses %s: only %v do", rel, symbol, allowed)
			}
		}
		if strings.Contains(code, "client/crash-reports") || strings.Contains(code, "crash-report-") {
			t.Errorf("%s names the crash reports' upload or their files: only the sdk does", rel)
		}
		if !strings.HasPrefix(rel, "app/network/") && regexp.MustCompile(`(?i)crash.?report`).MatchString(code) {
			t.Errorf("%s touches crash reports: only the app process keeps them", rel)
		}
	}

	// no switch: no stored preference, toggle or Settings row for it
	setting := regexp.MustCompile(`(?i)(@AppStorage|UserDefaults|forKey:|Toggle\()[^;\n]{0,200}crash`)
	for rel, code := range sources {
		if match := setting.FindString(code); match != "" {
			t.Errorf("%s: %q: there is no crash report setting", rel, match)
		}
		if strings.Contains(rel, "/Settings/") && strings.Contains(strings.ToLower(code), "crash") {
			t.Errorf("%s mentions crashes: Settings has no crash report switch", rel)
		}
	}
}

// The dialog's three strings are in the catalog, translated into every
// language "Not now" is, the dialog's own words included.
func TestCrashReportPromptStringsAreInTheCatalog(t *testing.T) {
	data := crashReportPromptReadFile(t, "app/network/Shared/Resources/Localizable.xcstrings")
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
	if err := json.Unmarshal([]byte(data), &catalog); err != nil {
		t.Fatal(err)
	}
	reference, ok := catalog.Strings["Not now"]
	if !ok || len(reference.Localizations) < 20 {
		t.Fatal(`the catalog's "Not now" is missing or in few languages`)
	}
	for _, key := range []string{crashReportPromptMessage, crashReportPromptSend, crashReportPromptDontSend} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("the catalog has no %q", key)
			continue
		}
		for locale := range reference.Localizations {
			unit := entry.Localizations[locale].StringUnit
			if unit.Value == "" || unit.State != "translated" {
				t.Errorf("%s: %q is not translated (%q, %q)", locale, key, unit.State, unit.Value)
			}
		}
	}
	for key, want := range map[string]string{
		crashReportPromptMessage:  "Die App wurde unerwartet beendet. Absturzbericht senden, damit wir den Fehler beheben können?",
		crashReportPromptDontSend: "Nicht senden",
	} {
		if value := catalog.Strings[key].Localizations["de"].StringUnit.Value; value != want {
			t.Errorf("de %q: %q, want %q", key, value, want)
		}
	}
}

// A UI test's app keeps no crash reports and never shows the dialog, which
// would cover what the test drives: every UI test launch of the app passes
// CrashReportPrompt.uiTestLaunchArgument (the hardware startup lane passes
// its own argument, which counts too), and the store opens only without one.
func TestCrashReportPromptIsSkippedUnderUITests(t *testing.T) {
	prompt := crashReportPromptRead(t, crashReportPromptSourcePath)
	crashReportPromptInOrder(t, "CrashReportPrompt", prompt,
		`static let uiTestLaunchArgument = "--urnetwork-ui-test"`,
		"static func launchedByUITest(_ arguments: [String]) -> Bool { arguments.contains(uiTestLaunchArgument) || arguments.contains(HardwareNoVPNLaunchContract.launchArgument) }")

	// every launch of the app under test in the UI test targets passes one
	entries, err := os.ReadDir(filepath.Join(crashReportPromptRoot(t), "app", "networkUITests"))
	if err != nil {
		t.Fatal(err)
	}
	launches := 0
	for _, entry := range entries {
		if !strings.HasSuffix(entry.Name(), ".swift") {
			continue
		}
		rel := filepath.Join("app", "networkUITests", entry.Name())
		code := crashReportPromptRead(t, rel)
		for _, part := range strings.Split(code, "XCUIApplication()")[1:] {
			launches += 1
			// the statements right after the app is made, up to its launch
			before, _, _ := strings.Cut(part, ".launch()")
			if !strings.Contains(before, `.launchArguments.append("--urnetwork-ui-test")`) && !strings.Contains(before, ".launchArguments = [launchArgument]") {
				t.Errorf("%s launches the app without the UI test argument: %.160s", rel, part)
			}
		}
	}
	if launches < 3 {
		t.Errorf("found %d UI test launches of the app, expected networkUITests, its cold relaunch and the launch test", launches)
	}
}
