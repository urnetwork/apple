package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"testing"
)

// The app reads its packet tunnel profiles whole only through the process's
// one set of profile objects (VPNProfileSet), which refreshes them in place
// after its first read. Each whole read makes a new manager and connection
// object per profile, and NetworkExtension never lets a connection object go:
// each logs "Last disconnect error changed" on every status change. The app
// read the profiles whole on each tunnel start and stop, each JWT refresh,
// each sign-out, the launch bootstrap, each diagnostics flush, and in every
// status observer and the widget previews on each configuration change. With
// an iOS extension that died at every startup, the restarts grew the app's
// live connection objects from 429 to 738 in 12 minutes (TestFlight
// 2026.12.13).
//
// Read from the source, since VPNManager needs the SDK, NetworkExtension and
// SwiftUI: no root test can run it, and no Xcode runs here. The scan covers
// every source of the app targets (app/network), not a list of call sites,
// so a new whole read anywhere in the app fails it. The widgets and the
// extensions run in their own short-lived processes and are not scanned.
// test-tunnel-status-observer_test.go runs the set under the status
// observers against a synthetic NetworkExtension.
// Run: GOWORK=off go test -count=1 test-vpn-profile-set_test.go

// Where the app may read the profiles whole: the set, and the gateway it
// calls (VPNProfileSystem), which only forwards.
var vpnProfileSetWholeReaders = map[string]bool{
	"app/network/Shared/VPNProfileSet.swift":    true,
	"app/network/Shared/VPNProfileSystem.swift": true,
}

// A whole read of the packet tunnel profiles: the system's, or the gateway's.
var vpnProfileSetWholeRead = regexp.MustCompile(`\b(NETunnelProviderManager|VPNProfileSystem)\s*\.\s*loadAllFromPreferences\b`)

func TestVpnProfileSetIsTheOnlyWholeReaderInTheApp(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	scanned := 0
	readers := []string{}
	err := filepath.WalkDir(filepath.Join(repository, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, err := filepath.Rel(repository, path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		scanned += 1
		for i, line := range strings.Split(string(data), "\n") {
			code, _, _ := strings.Cut(line, "//")
			if vpnProfileSetWholeRead.MatchString(code) && !vpnProfileSetWholeReaders[rel] {
				readers = append(readers, rel+":"+strconv.Itoa(i+1)+": "+strings.TrimSpace(line))
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if scanned < 100 {
		t.Fatalf("scanned %d app sources, want the whole app; update this test", scanned)
	}
	if len(readers) != 0 {
		t.Fatalf("%d whole reads of the VPN profiles outside VPNProfileSet, each making connection objects that are never let go:\n%s",
			len(readers), strings.Join(readers, "\n"))
	}
}

// The set is used where the app read whole before: VPNManager's starts,
// stops, bootstrap, JWT refresh, sign-out notice and removal, the status
// observers, the widget previews and the diagnostics flush.
func TestVpnProfileSetServesEveryProfileReader(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	for rel, minimum := range map[string]int{
		"app/network/Shared/ViewModels/VPNManager.swift":            5,
		"app/network/Shared/TunnelStatusObserver.swift":             1,
		"app/network/Main/Account/Widgets/WidgetPreviewModel.swift": 1,
		"app/network/Shared/TunnelDiagnosticsFlush.swift":           1,
	} {
		data, err := os.ReadFile(filepath.Join(repository, rel))
		if err != nil {
			t.Fatal(err)
		}
		if count := strings.Count(string(data), "VPNProfileSet.shared.load"); count < minimum {
			t.Errorf("%s reads the profiles through VPNProfileSet %d times, want at least %d", rel, count, minimum)
		}
	}
	// a profile removed leaves the set, and one saved first is read in
	data, err := os.ReadFile(filepath.Join(repository, "app/network/Shared/ViewModels/VPNManager.swift"))
	if err != nil {
		t.Fatal(err)
	}
	for _, call := range []string{"VPNProfileSet.shared.forget(", "VPNProfileSet.shared.invalidate()"} {
		if !strings.Contains(string(data), call) {
			t.Errorf("VPNManager does not call %s", call)
		}
	}
}
