package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

// The kill switch lets the excluded apps out (owner 2026-12-21). On macOS the
// excluded apps leave through the split tunnel proxy, which ran only while the
// VPN was wanted connected; with the kill switch on and the VPN disconnected
// the packet tunnel still captures every flow, so the excluded apps fell into
// it and were blocked. The proxy now runs whenever the tunnel captures. This
// compiles the real plan with swiftc and runs it.
// Run: GOWORK=off go test -count=1 test-split-kill-switch_test.go

func splitKillSwitchRoot(t *testing.T) string {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Skip("swiftc needs macOS")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func TestSplitTunnelProxyRunsUnderTheKillSwitch(t *testing.T) {
	root := splitKillSwitchRoot(t)
	temporary := t.TempDir()
	binary := filepath.Join(temporary, "split-kill-switch")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	build := exec.CommandContext(ctx, "/usr/bin/swiftc",
		"-swift-version", "5", "-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelProxyPlan.swift"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelProxyConfiguration.swift"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelFlowDecision.swift"),
		filepath.Join(root, "app/network/Shared/SystemExtension/SystemExtensionActivation.swift"),
		filepath.Join(root, "tests/native/split-kill-switch/main.swift"),
		"-o", binary,
	)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("swiftc: %v\n%s", err, output)
	}
	run := exec.CommandContext(ctx, binary)
	output, err := run.CombinedOutput()
	if err != nil || !strings.Contains(string(output), "PASS split kill switch") {
		t.Fatalf("plan: %v\n%s", err, output)
	}
}

// The controller feeds the plan the kill switch from the app's setting.
func TestSplitTunnelProxyControllerFollowsTheKillSwitch(t *testing.T) {
	root := splitKillSwitchRoot(t)
	data, err := os.ReadFile(filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelProxyController.swift"))
	if err != nil {
		t.Fatal(err)
	}
	source := strings.Join(strings.Fields(string(data)), " ")
	for _, want := range []string{
		"deviceManager.$routeLocal .map { !$0 }",
		"self?.setKillSwitchOn(killSwitchOn)",
		"inputs.killSwitchOn = killSwitchOn reconcile()",
	} {
		if !strings.Contains(source, want) {
			t.Errorf("SplitTunnelProxyController lacks %q", want)
		}
	}
}
