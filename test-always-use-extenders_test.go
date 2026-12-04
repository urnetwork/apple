package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The connect drawer's always use extenders switch (sdk EXTENDER-ALWAYS.md,
// owner 2026-12-04), shared by iOS and macOS: its rules compiled on their own
// with swiftc, and the store and the panel read from their sources, since they
// need the SDK and SwiftUI. It is always available: with no device it reads
// and writes the account's saved setting (LocalState), which the next remote
// queues for its device. No Xcode runs here.
// Run: GOWORK=off go test -count=1 test-always-use-extenders_test.go

func alwaysUseExtendersRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

func alwaysUseExtendersRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(alwaysUseExtendersRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The part of text from `from` up to the first `to` after it; fatal when
// either is missing, so a contract cannot pass on an empty slice.
func alwaysUseExtendersBetween(t *testing.T, where, text, from, to string) string {
	t.Helper()
	start := strings.Index(text, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	part := text[start:]
	end := strings.Index(part, to)
	if end < 0 {
		t.Fatalf("%s has nothing after %q up to %q", where, from, to)
	}
	return part[:end]
}

func TestAlwaysUseExtendersToggle(t *testing.T) {
	root := alwaysUseExtendersRoot(t)
	tmp := t.TempDir()
	fixture := filepath.Join(tmp, "main.swift")
	if err := os.WriteFile(fixture, []byte(alwaysUseExtendersFixture), 0600); err != nil {
		t.Fatal(err)
	}
	run := func(name string, args ...string) []byte {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, name, args...)
		cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGTERM) }
		cmd.WaitDelay = 5 * time.Second
		out, err := cmd.CombinedOutput()
		if err != nil {
			t.Fatalf("always use extenders fixture failed: %v\n%s", err, out)
		}
		return out
	}
	binary := filepath.Join(tmp, "always-use-extenders-test")
	run("/usr/bin/xcrun", "swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(tmp, "module-cache"),
		filepath.Join(root, "app/network/Shared/ViewModels/AlwaysUseExtendersToggle.swift"), fixture,
		"-o", binary)
	if out := run(binary); string(out) != "always use extenders: 14 checks passed\n" {
		t.Fatalf("unexpected fixture result: %q", out)
	}
}

const alwaysUseExtendersFixture = `var checks = 0
func check(_ condition: Bool, _ what: String) {
    precondition(condition, what)
    checks += 1
}

let off = AlwaysUseExtendersToggle()
check(!off.on, "off until the device answers")
check(off.withStatus(true).on, "with nothing held each status is shown")
check(!off.withStatus(true).withStatus(false).on, "and the next one too")

// the device's answer holds a queued write over the last known status
let seeded = off.seeded(true)
check(seeded.on, "the device's answer is shown")
check(seeded.withStatus(false).on, "an older status does not turn it off")
check(seeded.withStatus(false).withStatus(true).held == nil, "an agreeing status releases it")
check(!seeded.withStatus(true).withStatus(false).on, "and statuses are followed again")

// a status computed before a tap does not turn the switch back
let tapped = off.withStatus(false).tapped(true)
check(tapped.withStatus(false).on, "the tap holds")
check(tapped.withStatus(true).held == nil, "until the device's status agrees")
check(!tapped.tapped(false).withStatus(true).on, "the latest tap wins")

// the line shows only with the switch on
check(seeded.noExtenderReachableShown(true), "the line shows with the switch on")
check(!seeded.noExtenderReachableShown(false), "not while extenders answer")
check(!seeded.tapped(false).noExtenderReachableShown(true), "turned off, the line goes at once")
check(!off.noExtenderReachableShown(true), "never with the switch off")

print("always use extenders: \(checks) checks passed")
`

// The store seeds the switch from the device, follows every status before
// it drops an unchanged one, and tells the device a tap; with no device it
// seeds and writes the account's saved setting; the model reads both status
// fields; the panel shows the three strings by their catalog keys and never
// disables the switch while signed in.
func TestAlwaysUseExtendersWiring(t *testing.T) {
	store := alwaysUseExtendersRead(t, "app/network/Shared/ViewModels/ExtenderStatusStore.swift")
	setup := alwaysUseExtendersBetween(t, "ExtenderStatusStore.setup", store,
		"func setup(_ device: SdkDeviceRemote)", "\n    }\n")
	seed := strings.Index(setup, "alwaysUseExtenders.seeded(device.getAlwaysUseExtenders())")
	listen := strings.Index(setup, "self.statusSub = device.add(")
	if seed < 0 || listen < 0 || listen < seed {
		t.Fatalf("setup must seed the switch from the device before it listens:\n%s", setup)
	}
	apply := alwaysUseExtendersBetween(t, "ExtenderStatusStore.apply", store,
		"private func apply(_ model: ExtenderStatusModel)", "\n    }\n")
	follow := strings.Index(apply, "alwaysUseExtenders.withStatus(model.alwaysUseExtenders)")
	guardSame := strings.Index(apply, "guard model != status")
	if follow < 0 || guardSame < 0 || guardSame < follow {
		t.Fatalf("apply must follow every status before it drops an unchanged one:\n%s", apply)
	}
	write := alwaysUseExtendersBetween(t, "ExtenderStatusStore.setAlwaysUseExtenders", store,
		"func setAlwaysUseExtenders(_ on: Bool)", "\n    }\n")
	// shown at once, and written off the main actor in tap order: to the
	// device, else to the account's saved setting
	withDevice := alwaysUseExtendersBetween(t, "the device's write", write, "if let device {", "} else if let localState {")
	tap := strings.Index(withDevice, "alwaysUseExtenders.tapped(on)")
	queued := strings.Index(withDevice, "writes.async {")
	told := strings.Index(withDevice, "device.setAlwaysUseExtenders(on)")
	if tap < 0 || queued < 0 || told < 0 || !(tap < queued && queued < told) {
		t.Fatalf("setAlwaysUseExtenders must show the tap, then write it to the device on the serial queue:\n%s", write)
	}
	elseIf := strings.Index(write, "} else if let localState {")
	if elseIf < 0 {
		t.Fatalf("setAlwaysUseExtenders no longer writes the saved setting with no device:\n%s", write)
	}
	withoutDevice := write[elseIf:]
	tap = strings.Index(withoutDevice, "alwaysUseExtenders.tapped(on)")
	queued = strings.Index(withoutDevice, "writes.async {")
	told = strings.Index(withoutDevice, "try localState.setAlwaysUseExtenders(on)")
	if tap < 0 || queued < 0 || told < 0 || !(tap < queued && queued < told) {
		t.Fatalf("with no device setAlwaysUseExtenders must save it with the account on the serial queue:\n%s", write)
	}
	noDevice := alwaysUseExtendersBetween(t, "ExtenderStatusStore.setupWithoutDevice", store,
		"func setupWithoutDevice(_ localState: SdkLocalState?)", "\n    }\n")
	for _, want := range []string{
		"self.localState = localState",
		"alwaysUseExtenders.seeded(localState?.getAlwaysUseExtenders() ?? false)",
	} {
		if !strings.Contains(noDevice, want) {
			t.Fatalf("setupWithoutDevice no longer has %q:\n%s", want, noDevice)
		}
	}
	reset := alwaysUseExtendersBetween(t, "ExtenderStatusStore.reset", store, "func reset()", "\n    }\n")
	if !strings.Contains(reset, "alwaysUseExtenders = AlwaysUseExtendersToggle()") {
		t.Fatalf("reset must clear the switch:\n%s", reset)
	}
	for _, want := range []string{
		"alwaysUseExtenders: status.alwaysUseExtenders",
		"noExtenderReachable: status.noExtenderReachable",
	} {
		if !strings.Contains(store, want) {
			t.Fatalf("ExtenderStatusModel no longer maps %q", want)
		}
	}

	panel := alwaysUseExtendersRead(t, "app/network/Shared/Views/Stats/ExtenderPanel.swift")
	for _, want := range []string{
		`Text("Always use extenders")`,
		`Text("Connect only through extenders, never directly.")`,
		`Text("No extender reachable")`,
		"set: { store.setAlwaysUseExtenders($0) }",
		"store.alwaysUseExtenders.noExtenderReachableShown(status.noExtenderReachable)",
		".disabled(!store.canSetAlwaysUseExtenders)",
	} {
		if !strings.Contains(panel, want) {
			t.Fatalf("ExtenderPanel.swift no longer has %q", want)
		}
	}
	// with no device the panel hands the store the account's local state,
	// the one the next remote reads its saved settings from: the device
	// manager's network space builds that remote
	attach := alwaysUseExtendersBetween(t, "ExtenderPanel.attach", panel, "private func attach()", "\n    }\n")
	if !strings.Contains(attach, "store.setupWithoutDevice(deviceManager.asyncLocalState?.getLocalState())") {
		t.Fatalf("attach must set the store up without a device from the account's local state:\n%s", attach)
	}
	manager := alwaysUseExtendersRead(t, "app/network/Shared/ViewModels/DeviceManager.swift")
	for _, want := range []string{
		"return networkSpace?.getAsyncLocalState()",
		"let newDevice = SdkNewDeviceRemoteWithDefaults(\n            networkSpace,",
	} {
		if !strings.Contains(manager, want) {
			t.Fatalf("DeviceManager.swift no longer has %q", want)
		}
	}

	// apple keys a string by its source: the panel's literals are the
	// catalog's keys
	catalog := alwaysUseExtendersRead(t, "app/network/Shared/Resources/Localizable.xcstrings")
	for _, key := range []string{
		`"Always use extenders" : {`,
		`"Connect only through extenders, never directly." : {`,
		`"No extender reachable" : {`,
	} {
		if !strings.Contains(catalog, key) {
			t.Fatalf("Localizable.xcstrings has no %s", key)
		}
	}
}
