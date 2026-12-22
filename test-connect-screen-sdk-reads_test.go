package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// What the connect screen shows of the sdk's values is read once when they
// change, not each time it draws (factury crash/android A12, the Apple side).
// Every value of the sdk's is a gomobile object, and each of its fields and
// list items is a call into Go on the main thread. The connect screen worked
// out the selected location's provider count from every fetched location at
// each redraw, and it redraws at every change of the connection; its grid read
// every provider's point twice for each change.
//
// Read from the source, since the screens and the stores need the SDK and
// SwiftUI: no root test can run them, and no Xcode runs here.
// Run: GOWORK=off go test -count=1 test-connect-screen-sdk-reads_test.go

func connectSdkReadsDir(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Join(filepath.Dir(source), "app", "network")
}

// Swift source without its comments, every run of white space one space.
func connectSdkReadsSwift(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	source := regexp.MustCompile(`(?s)/\*.*?\*/`).ReplaceAllString(string(data), " ")
	source = regexp.MustCompile(`(?m)//.*$`).ReplaceAllString(source, "")
	return strings.Join(strings.Fields(source), " ")
}

// No screen walks the fetched locations as it draws. The store does, once a
// fetch (ProviderListStore.providerCounts).
func TestNoScreenWalksTheFetchedLocations(t *testing.T) {
	// the two searches of a place to exclude or to back up walk what the search
	// found, only while a query shows
	allowed := map[string]bool{
		"Main/Account/ExcludedExitLocations/ExcludedExitLocationsView.swift": true,
		"Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift":         true,
	}
	const lists = `provider(Countries|Regions|Cities|Devices|BestSearchMatches)`
	const walks = `(joined|map|compactMap|flatMap|filter|first|reduce|contains|sorted|forEach|lazy)\b`
	walk := regexp.MustCompile(`\[( ?\w+\.` + lists + `,?)+ ?\] ?\.` + walks + `|\b` + lists + ` ?\. ?` + walks + `|for \w+ in [\w.]*` + lists + `\b`)

	dir := connectSdkReadsDir(t)
	allowedWalks := 0
	err := filepath.WalkDir(dir, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, err := filepath.Rel(dir, path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)
		found := walk.FindString(connectSdkReadsSwift(t, path))
		switch {
		case found == "":
		case allowed[rel]:
			allowedWalks += 1
		default:
			t.Errorf("%s walks the fetched locations, a call into the sdk for each: %s", rel, found)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	// the pattern still finds one where there is one
	if allowedWalks != len(allowed) {
		t.Errorf("%d of the %d allowed walks were found", allowedWalks, len(allowed))
	}
	for _, view := range []string{"ConnectView-iOS.swift", "ConnectView-macOS.swift"} {
		if code := connectSdkReadsSwift(t, filepath.Join(dir, "Main", "Connect", view)); !strings.Contains(code, "fetched: providerListStore.providerCounts") {
			t.Errorf("%s no longer takes the selected location's count from the store's", view)
		}
	}
}

// One change of the grid is one read of it, for the signature that says whether
// it changed and for the points it publishes.
func TestConnectGridIsReadOnceForAChange(t *testing.T) {
	code := connectSdkReadsSwift(t, filepath.Join(connectSdkReadsDir(t), "Shared", "ViewModels", "ConnectViewModel.swift"))
	for _, read := range []string{".getGrid()", ".getProviderGridPointList()"} {
		if n := strings.Count(code, read); n != 1 {
			t.Errorf("the connect view model has %d reads by %s, want the one in updateGrid", n, read)
		}
	}
}
