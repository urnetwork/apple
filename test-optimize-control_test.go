// The connect screen's Optimize line (owner, 2026-12-26): "a subtle
// "optimize" button under "connected to N providers"", with "a spinner to
// show the overall progress". One tap tests the connected providers and
// replaces the slow ones; after a location change the sdk does it by itself.
//
// Every rule is the sdk's (OptimizeViewController): when the line shows, when
// it can be tapped, the progress, the result and how long it stays. The app
// draws the snapshot. These check:
//   - the app's own store and line, compiled as they are with a stand-in for
//     the sdk: the controller is opened and closed off the main thread and
//     none is left open, a report older than the one shown is dropped, the
//     words and the mark of each state, and what a screen reader is told;
//   - the line sits right under the status line and its place is always kept,
//     inside the height the canvas is sized from, so the canvas does not move
//     when the line comes, goes or changes;
//   - the view has no rule or timer of its own;
//   - the store is set up, suspended and reset with the device's other stores;
//   - the words are in the catalog, in every language.
//
// The view tree needs a device, so the last ones read the sources.
// Run: GOWORK=off go test -count=1 test-optimize-control_test.go
package main

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"slices"
	"strings"
	"syscall"
	"testing"
	"time"
)

const (
	optimizeLineDirectory = "app/network/Main/Connect/ConnectButton/Optimize"
	optimizeStoreFile     = "app/network/Shared/ViewModels/OptimizeStore.swift"
)

func optimizeRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func optimizeRead(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(optimizeRoot(t), name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone and every run of white
// space one space.
func optimizeCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			continue
		}
		if i := strings.Index(line, " // "); 0 <= i {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// The code from head to the brace that closes it.
func optimizeDeclaration(t *testing.T, code string, head string) string {
	t.Helper()
	start := strings.Index(code, head)
	if start < 0 {
		t.Fatalf("missing %q", head)
	}
	depth := 0
	for i := start; i < len(code); i++ {
		switch code[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return code[start : i+1]
			}
		}
	}
	t.Fatalf("unterminated %q", head)
	return ""
}

func optimizeInOrder(t *testing.T, what string, code string, parts ...string) {
	t.Helper()
	rest := code
	for _, part := range parts {
		i := strings.Index(rest, part)
		if i < 0 {
			t.Errorf("%s: missing %q, or out of order", what, part)
			return
		}
		rest = rest[i+len(part):]
	}
}

// One bounded command in its own process group.
func optimizeRun(t *testing.T, name string, args ...string) string {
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

const optimizeExpected = `before: nil
opened: v7 ready Optimize
reported: v9 running Optimizing…
an older report: v9 running Optimizing…
suspended: v9 running Optimizing…
the controller: taps=1 closed=true listening=false
set up again: v9 running Optimizing…
and opened: v1 ready Optimize
suspended while it opened: v1 ready Optimize
closed: [true, true, true]
another device: nil
and opened: v1 hidden -
reset: nil
closed: [true] device calls on the main thread: 0
hidden : - gauge
waiting : - gauge
ready : Optimize gauge
running : Optimizing… ring(0.4)
done removed: Removed 3 slow providers check
done none: No slow providers to remove check
done failed: Couldn't test the providers notice
every text: 5
shown: -
tapped: Optimizing…
further: -
in the Advanced panel: -
by itself: -
its result: Removed 3 slow providers
opened on a result: -
ready again: -
gone: -
`

func TestOptimizeStoreAndLine(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("swiftc runs on macOS")
	}
	root := optimizeRoot(t)
	native := filepath.Join(root, "tests/native/optimize-line")
	temporary := t.TempDir()

	// the device work queue's helpers, as DeviceStores.swift has them; the
	// rest of that file needs the other stores
	stores := optimizeRead(t, "app/network/Shared/ViewModels/DeviceStores.swift")
	start := strings.Index(stores, "func newDeviceWorkQueue()")
	last := strings.Index(stores, "private struct DeviceReadAnswer<Value>")
	if start < 0 || last < start {
		t.Fatal("the device work queue's helpers are not where they were in DeviceStores.swift")
	}
	end := strings.Index(stores[last:], "\n}\n")
	if end < 0 {
		t.Fatal("unterminated DeviceReadAnswer")
	}
	helpers := filepath.Join(temporary, "DeviceWorkQueue.swift")
	text := "import Foundation\nimport URnetworkSdk\n\n" + stores[start:last+end+3]
	if err := os.WriteFile(helpers, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}

	cache := filepath.Join(temporary, "module-cache")
	optimizeRun(t, "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2", "-module-cache-path", cache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkSdk.swiftmodule"),
		"-o", filepath.Join(temporary, "libURnetworkSdk.dylib"),
		filepath.Join(native, "URnetworkSdk.swift"))
	program := filepath.Join(temporary, "optimize-line")
	optimizeRun(t, "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2", "-module-cache-path", cache,
		"-parse-as-library", "-I", temporary, "-L", temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", temporary,
		filepath.Join(root, optimizeStoreFile),
		filepath.Join(root, optimizeLineDirectory, "OptimizeLine.swift"),
		helpers, filepath.Join(native, "Driver.swift"), "-o", program)
	output := optimizeRun(t, program, "-AppleLanguages", "(en)")
	if output != optimizeExpected {
		t.Fatalf("the store and the line:\n%s\nwant:\n%s", output, optimizeExpected)
	}
}

// Right under the status line and inside its measured height, which sizes the
// canvas: in every state, also with nothing to show, the height is the same.
func TestOptimizeLineKeepsItsPlaceUnderTheStatus(t *testing.T) {
	button := optimizeCode(optimizeRead(t, "app/network/Main/Connect/ConnectButton/ConnectButtonView.swift"))
	optimizeInOrder(t, "ConnectButtonView", button,
		"let status = ConnectStatusIndicator(",
		"VStack(spacing: 0) { status OptimizeLineHost(covered: !status.isProviderStatus) } }",
		".background( GeometryReader",
		"ConnectStatusHeightPreferenceKey")

	view := optimizeCode(optimizeRead(t, optimizeLineDirectory+"/OptimizeLineView.swift"))
	body := optimizeDeclaration(t, optimizeDeclaration(t, view, "struct OptimizeLineView: View {"), "var body: some View {")
	optimizeInOrder(t, "the line's box", body,
		"ZStack { ForEach(OptimizeLine.everyText(), id: \\.self) { words in row(words: words) { Color.clear } } .hidden()",
		"if let line, let words = line.words {",
		".frame(minHeight: Self.height) .animation(")
	optimizeInOrder(t, "the touch target", view,
		"#if os(iOS) static let height: CGFloat = 44 #else static let height: CGFloat = 28 #endif")
}

// A button only while the sdk lets it be tapped, the speed check's ring for
// the progress, and no rule of the app's own.
func TestOptimizeLineOnlyDraws(t *testing.T) {
	view := optimizeCode(optimizeRead(t, optimizeLineDirectory+"/OptimizeLineView.swift"))
	for _, want := range []string{
		"line?.canTap == true",
		".allowsHitTesting(canTap)",
		"guard canTap else { return } tapped = true optimize()",
		"AdvancedSpeedCheckRing(progress: max(0.02, progress))",
		".accessibilityAddTraits(canTap ? .isButton : .updatesFrequently)",
		".accessibilityElement(children: .ignore)",
		".animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: line?.state)",
	} {
		if !strings.Contains(view, want) {
			t.Errorf("OptimizeLineView lost %q", want)
		}
	}
	// one button in every state: a branch over it would make another one when
	// the tap starts the run, and lose the keyboard's focus, the screen
	// reader's place and the pointer
	tooltip := optimizeDeclaration(t, view, "private struct OptimizeTooltip: ViewModifier {")
	if strings.Contains(tooltip, "else {") {
		t.Errorf("the tooltip gives the button two identities:\n%s", tooltip)
	}
	if got := strings.Count(view, "Button(action: tap)"); got != 1 {
		t.Errorf("the line has %d buttons, want one", got)
	}
	ring := optimizeDeclaration(t,
		optimizeCode(optimizeRead(t, "app/network/Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift")),
		"struct AdvancedSpeedCheckRing: View {")
	if !strings.Contains(ring, ".animation(reduceMotion ? nil : .linear(duration: 0.25), value: progress)") {
		t.Error("the ring moves with Reduce Motion")
	}
	for _, name := range []string{optimizeStoreFile, optimizeLineDirectory + "/OptimizeLine.swift", optimizeLineDirectory + "/OptimizeLineView.swift"} {
		code := optimizeCode(optimizeRead(t, name))
		for _, rule := range []string{"Timer", "asyncAfter", "Task.sleep", "removeSlowProviders", "testConnectedProviders", "windowCurrentSize"} {
			if strings.Contains(code, rule) {
				t.Errorf("%s has %q: the sdk decides", name, rule)
			}
		}
	}
}

func TestOptimizeStoreFollowsTheDevice(t *testing.T) {
	app := optimizeCode(optimizeRead(t, "app/network/NetworkApp.swift"))
	for call, want := range map[string]int{
		"optimizeStore.setup(device)": 1, "optimizeStore.suspend()": 1, "optimizeStore.reset()": 1,
		// the iOS and the macOS window
		".environmentObject(optimizeStore)": 2,
	} {
		if got := strings.Count(app, call); got != want {
			t.Errorf("NetworkApp has %q %d times, want %d", call, got, want)
		}
	}
	for head, call := range map[string]string{
		"private func setupDeviceStores(": "optimizeStore.setup(device)",
		"private func resetDeviceStores(": "optimizeStore.suspend()",
	} {
		if !strings.Contains(optimizeDeclaration(t, app, head), call) {
			t.Errorf("%s lost %q", head, call)
		}
	}
}

// The keys are written in localizations and generated into the catalog, which
// has them in the languages of the words that were there before.
func TestOptimizeWordsAreInTheCatalog(t *testing.T) {
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(optimizeRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	var languages []string
	for language := range catalog.Strings["Reconnect"].Localizations {
		languages = append(languages, language)
	}
	if len(languages) < 2 {
		t.Fatal("no languages to compare with")
	}
	slices.Sort(languages)
	code := optimizeRead(t, optimizeLineDirectory+"/OptimizeLine.swift") + optimizeRead(t, optimizeLineDirectory+"/OptimizeLineView.swift")
	for key, literal := range map[string]string{
		"Optimize":                    `"Optimize"`,
		"Optimizing…":                 `"Optimizing…"`,
		"Removed %lld slow providers": `"Removed \(removedCount) slow providers"`,
		"No slow providers to remove": `"No slow providers to remove"`,
		"Couldn't test the providers": `"Couldn't test the providers"`,
		"Tests the connected providers and removes slow ones.": `"Tests the connected providers and removes slow ones."`,
	} {
		if !strings.Contains(code, literal) {
			t.Errorf("the app does not look up %q", key)
		}
		for _, language := range languages {
			if _, ok := catalog.Strings[key].Localizations[language]; !ok {
				t.Errorf("the catalog has no %q in %s", key, language)
				break
			}
		}
	}
}
