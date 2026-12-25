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

// Bypassed apps use native DNS (owner 2026-12-21). On macOS the system
// resolves an excluded app's connect-by-name through the tunnel's resolver
// before the split tunnel proxy sees the flow, and the relay dialed that
// address, so the excluded app reached the server picked for the exit's
// region. The TCP relay now dials the flow's name on the physical interface,
// falling back to the address only when the native resolver cannot answer.
// This compiles the real decision with swiftc and runs it, and checks the
// relay dials by it.
// Run: GOWORK=off go test -count=1 test-split-native-dns_test.go

func splitNativeDnsRoot(t *testing.T) string {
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

func TestSplitTunnelDialNameIsTheFlowsDnsName(t *testing.T) {
	root := splitNativeDnsRoot(t)
	temporary := t.TempDir()
	binary := filepath.Join(temporary, "split-native-dns")
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	build := exec.CommandContext(ctx, "/usr/bin/swiftc",
		"-swift-version", "5", "-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(root, "app/network/Shared/SplitTunnel/SplitTunnelFlowDecision.swift"),
		filepath.Join(root, "tests/native/split-native-dns/main.swift"),
		"-o", binary,
	)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("swiftc: %v\n%s", err, output)
	}
	output, err := exec.CommandContext(ctx, binary).CombinedOutput()
	if err != nil || !strings.Contains(string(output), "PASS split native dns") {
		t.Fatalf("dial name: %v\n%s", err, output)
	}
}

// The TCP relay dials the flow's name and falls back to the address on a
// resolver failure only.
func TestSplitTunnelTcpRelayDialsTheName(t *testing.T) {
	root := splitNativeDnsRoot(t)
	data, err := os.ReadFile(filepath.Join(root, "app/splittunnel/SplitTunnelRelays.swift"))
	if err != nil {
		t.Fatal(err)
	}
	source := strings.Join(strings.Fields(string(data)), " ")
	for _, want := range []string{
		"if let named = Self.namedEndpoint(remoteEndpoint, remoteHostname: flow.remoteHostname) {",
		"self.connection = NWConnection(to: named, using: SplitTunnelRelayParameters.tcp(interface: interface))",
		"SplitTunnelDialName.name(remoteHostname: remoteHostname)",
		"return .hostPort(host: .name(name, nil), port: port)",
		"if case .dns = error, dialAddressInstead() { return }",
	} {
		if !strings.Contains(source, want) {
			t.Errorf("SplitTunnelRelays.swift lacks %q", want)
		}
	}
}
