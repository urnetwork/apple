package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// "Stay on this exit" pins the row's extender (connect EXTENDER.md K10, the
// user's decision of 2026-10-22). This app did it since 50d2a8c8 with its own
// copy of the decision, which the other apps never had. The decision is the
// sdk's now (ProviderLocationsViewController's GetStayOnExit,
// GetStayOnExitLocation and GetStayingExtenderIp; sdk
// provider_locations_stay_test.go; owner 2026-12-08: "Fix now, through the
// SDK"), and the view only draws it. Swift that cannot be compiled here, so
// this reads the sources.
// Run: GOWORK=off go test -count=1 test-stay-on-exit_test.go

func stayRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func stayRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(stayRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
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

func TestStayOnExitIsTheSdks(t *testing.T) {
	store := stayRead(t, "app/network/Shared/ViewModels/ProviderLocationsStore.swift")
	for _, part := range []string{
		"func stayOnExit(_ clientId: String) -> SdkStayOnExit? { viewController?.getStayOnExit(clientId) }",
		"func stayOnExitLocation(_ clientId: String) -> SdkConnectLocation? { viewController?.getStayOnExitLocation(clientId) }",
		"var stayingExtenderIp: String { viewController?.getStayingExtenderIp() ?? \"\" }",
	} {
		if !strings.Contains(store, part) {
			t.Errorf("ProviderLocationsStore.swift no longer has %q", part)
		}
	}
	view := stayRead(t, "app/network/Shared/Views/Connect/ProviderLocationsView.swift")
	for _, part := range []string{
		"stayState: stayOnExitState(store.stayOnExit(row.id))",
		"guard let location = store.stayOnExitLocation(row.id) else {",
		"let extenderIp = store.stayingExtenderIp",
		"case SdkStayOnExitOffer:",
		"case SdkStayOnExitStaying:",
	} {
		if !strings.Contains(view, part) {
			t.Errorf("ProviderLocationsView.swift no longer has %q", part)
		}
	}
	// the app's own copy of the decision and of the location is gone
	for _, copy := range []string{
		"func stayOnExitLocation(", "func stayOnExitName(", "func shortClientId(",
		"func stayOnExitPinnedExtenderIp(", "pinsExtender:", "SdkConnectLocation()",
	} {
		if strings.Contains(view, copy) {
			t.Errorf("ProviderLocationsView.swift still has %q: the stay is the sdk's", copy)
		}
	}
}
