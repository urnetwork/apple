package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The blocked locations sheet's country search drew an empty list when no
// country matched, where the other apps say "No locations found" (the store's
// no_locations_found; owner 2026-12-08: "Fix now, through the SDK"). The sdk
// says so (BlockedLocationsSnapshot.CandidatesNotice is
// LocationsFeedNoticeNoResults); the sheet draws the line, localized from the
// string catalog. Swift that cannot be compiled here, so this reads the source.
// Run: GOWORK=off go test -count=1 test-blocked-no-results_test.go

func blockedNoResultsRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func TestBlockedLocationSearchSaysNoLocationsFound(t *testing.T) {
	var lines []string
	for _, line := range strings.Split(blockedNoResultsRead(t, "app/network/Main/Account/BlockedLocations/AddBlockedLocationSheet.swift"), "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		lines = append(lines, line)
	}
	sheet := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	at := strings.Index(sheet, "candidatesNotice == SdkLocationsFeedNoticeNoResults {")
	if at < 0 {
		t.Fatal("AddBlockedLocationSheet.swift draws nothing for the sdk's no results: an empty list")
	}
	end := strings.Index(sheet[at:], "} else {")
	if end < 0 || !strings.Contains(sheet[at:at+end], `Text("No locations found")`) {
		t.Error(`the no results branch does not draw Text("No locations found")`)
	}

	catalog := blockedNoResultsRead(t, "app/network/Shared/Resources/Localizable.xcstrings")
	entry := strings.Index(catalog, `"No locations found" : {`)
	if entry < 0 {
		t.Fatal(`Localizable.xcstrings has no "No locations found": the line would read in English only`)
	}
	// the next entry of the catalog's strings, four spaces in
	next := strings.Index(catalog[entry+1:], "\n    \"")
	body := catalog[entry:]
	if next >= 0 {
		body = catalog[entry : entry+1+next]
	}
	for _, language := range []string{`"de" :`, `"ja" :`, `"ar" :`} {
		if !strings.Contains(body, language) {
			t.Errorf(`"No locations found" has no %s translation`, language)
		}
	}
}
