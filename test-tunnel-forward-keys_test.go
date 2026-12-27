package main

import (
	"context"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

// The tunnel's store of its forwarding keys (app/extension/TunnelForwardKeyStore.swift), compiled against a synthetic
// URnetworkExtensionSdk and run over a keychain in memory: a keychain that is locked or fails is never read as one without
// the item, on which the sdk would make new keys, and the store writes nowhere but in the extension's own group. Nothing
// reaches securityd or a real keychain.
// Run: GOWORK=off go test -count=1 test-tunnel-forward-keys_test.go
func TestTunnelForwardKeys(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel's forwarding keys need the Apple toolchain")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	root := filepath.Dir(source)
	fixtures := filepath.Join(root, "tests/native/tunnel-forward-keys")
	temporary := t.TempDir()
	run := func(name string, args ...string) string {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
		defer cancel()
		output, err := exec.CommandContext(ctx, name, args...).CombinedOutput()
		if err != nil {
			t.Fatalf("%s failed: %v\n%s", name, err, output)
		}
		return string(output)
	}
	moduleCache := filepath.Join(temporary, "module-cache")
	run("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2", "-module-cache-path", moduleCache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkExtensionSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkExtensionSdk.swiftmodule"),
		filepath.Join(fixtures, "URnetworkExtensionSdk.swift"), "-o", filepath.Join(temporary, "libURnetworkExtensionSdk.dylib"))
	binary := filepath.Join(temporary, "tunnel-forward-keys")
	run("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2", "-module-cache-path", moduleCache,
		"-I", temporary, filepath.Join(root, "app/extension/TunnelForwardKeyStore.swift"), filepath.Join(fixtures, "main.swift"),
		"-L", temporary, "-lURnetworkExtensionSdk", "-Xlinker", "-rpath", "-Xlinker", temporary, "-o", binary)
	if output := run(binary); !strings.Contains(output, "tunnel forward keys: 21 checks passed") {
		t.Fatalf("the tunnel's forwarding keys: %s", output)
	}
}
