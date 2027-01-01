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

// A stop made outside the app wins (test-system-stop-wins_test.go), also
// right after the app opened. The app marks the stops it makes itself, so the
// packet tunnel extension does not take them for the user's in Settings or
// Control Center. A stop that finds no tunnel running, such as the app's first
// reconcile while disconnected, left its mark pending for 30 s: a user who
// opened the app, connected and then stopped the VPN in Settings within that
// time had their stop taken for the app's. Nothing was recorded, Connect On
// Demand stayed on, and the system started the tunnel again. A start of the
// stopped tunnel ends a pending mark, and so does the end of the app's stop,
// for a tunnel that is then started in Settings itself.
//
// The driver runs the production start (VPNProfileSystem.swift) and store
// (TunnelIntentStore.swift) over the synthetic NetworkExtension of the profile
// boundary tests. The widget extension starts the tunnel in its own process,
// with no gateway; its start is read from the source.
// UR_APP_STOP_MARK_SOURCE_ROOT runs the same checks against another source
// tree (the tree before the fix fails them).
// Run: GOWORK=off go test -count=1 test-app-stop-mark_test.go

func appStopMarkRoots(t *testing.T) (repository string, root string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	repository = filepath.Dir(source)
	root = repository
	if alternate := os.Getenv("UR_APP_STOP_MARK_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return repository, root
}

func TestAppStartEndsAPendingStopMark(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Fatal("the stop mark checks need the Apple toolchain")
	}
	repository, root := appStopMarkRoots(t)
	temporary := t.TempDir()
	run := func(name string, args ...string) (string, error) {
		ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
		defer cancel()
		command := exec.CommandContext(ctx, name, args...)
		command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
		command.WaitDelay = 5 * time.Second
		output, err := command.CombinedOutput()
		return string(output), err
	}
	common := []string{"-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache")}
	if output, err := run("/usr/bin/swiftc", append(append([]string{}, common...),
		"-emit-library", "-emit-module", "-module-name", "NetworkExtension",
		"-emit-module-path", filepath.Join(temporary, "NetworkExtension.swiftmodule"),
		filepath.Join(repository, "tests/native/profile-boundary/NetworkExtension.swift"),
		"-o", filepath.Join(temporary, "libNetworkExtension.dylib"))...); err != nil {
		t.Fatalf("the synthetic NetworkExtension did not build: %v\n%s", err, output)
	}
	binary := filepath.Join(temporary, "app-stop-mark")
	if output, err := run("/usr/bin/swiftc", append(append([]string{}, common...),
		"-I", temporary,
		filepath.Join(root, "app/network/Shared/VPNProfileSystem.swift"),
		filepath.Join(root, "app/network/Shared/Widgets/TunnelIntentStore.swift"),
		filepath.Join(repository, "tests/native/app-stop-mark/Support.swift"),
		filepath.Join(repository, "tests/native/app-stop-mark/main.swift"),
		"-L", temporary, "-lNetworkExtension",
		"-Xlinker", "-rpath", "-Xlinker", temporary, "-o", binary)...); err != nil {
		t.Fatalf("the driver did not build: %v\n%s", err, output)
	}
	output, err := run(binary)
	if err != nil || !strings.Contains(output, "app stop mark: 7 checks passed") {
		t.Fatalf("the stop mark checks failed: %v\n%s", err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The control's and the widget's start ends a pending mark too, and only of a
// tunnel that is stopped: one that is stopping still needs its mark.
func TestWidgetStartEndsAPendingStopMark(t *testing.T) {
	_, root := appStopMarkRoots(t)
	data, err := os.ReadFile(filepath.Join(root, "app/widgets/Control/TunnelControlSupport.swift"))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines = append(lines, line)
		}
	}
	code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	from := 0
	for _, part := range []string{
		"static func setTunnel(",
		"try await manager.loadFromPreferences()",
		"switch manager.connection.status { case .disconnected, .invalid: TunnelIntentStore.endAppInitiatedStop() case",
		"try manager.connection.startVPNTunnel(",
	} {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Fatalf("TunnelControlSupport.setTunnel: missing %q, or out of order", part)
		}
		from += at + len(part)
	}
}

// The app's stop ends its mark once the tunnel reads as stopped, at both of the
// checks a stop can end in, and not for a start: a tunnel started and stopped in
// Settings right after leaves no trace of the app's own stop.
func TestAppStopEndsItsMarkOnceTheTunnelIsStopped(t *testing.T) {
	_, root := appStopMarkRoots(t)
	data, err := os.ReadFile(filepath.Join(root, "app/network/Shared/ViewModels/VPNManager.swift"))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines = append(lines, line)
		}
	}
	code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	for _, function := range []string{"waitForRecoverableTunnelHealth", "waitForTerminalTunnelHealth"} {
		_, body, ok := strings.Cut(code, "private func "+function+"(")
		if !ok {
			t.Fatalf("VPNManager no longer has %s", function)
		}
		body, _, _ = strings.Cut(body, " private func ")
		_, satisfied, ok := strings.Cut(body, "if snapshot.satisfies(expectedStarted: expectedStarted) {")
		if !ok {
			t.Fatalf("%s: no check of the state it waits for", function)
		}
		satisfied, _, _ = strings.Cut(satisfied, " return }")
		if !strings.Contains(satisfied, "if !expectedStarted { TunnelIntentStore.endAppInitiatedStop() }") {
			t.Errorf("%s: a stop that is done leaves its mark pending", function)
		}
	}
}
