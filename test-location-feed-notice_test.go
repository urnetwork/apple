package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// What the location list says when it is loading, failed or found nothing is
// the sdk's (LocationsViewController.GetSnapshot: LocationsSnapshot's
// FeedNotice and the rows that show; sdk locations_feed_notice_test.go). This
// app had no error state and no "no results" state: a failed load or an empty
// answer left the list showing only its pinned rows (owner 2026-12-08: "Fix
// now, through the SDK"). Swift that cannot be compiled here, so this reads
// the sources:
//   - the store publishes the snapshot's rows and notice, and keeps no rule of
//     its own for which rows show (it cleared them on every new query);
//   - the iOS sheet and the macOS table draw the notice, with Retry on a
//     failure, from strings in the catalog.
// Run: GOWORK=off go test -count=1 test-location-feed-notice_test.go

func locationFeedRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func locationFeedRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(locationFeedRoot(t), rel))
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

// The text from `from` to the first `to` after it.
func locationFeedSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start:], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+end+len(to)]
}

// Each part occurs after the one before it.
func locationFeedInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	at := 0
	for _, part := range parts {
		i := strings.Index(code[at:], part)
		if i < 0 {
			t.Fatalf("%s: %q is missing, or not after the parts before it %q", where, part, parts)
		}
		at += i + len(part)
	}
}

const locationFeedStore = "app/network/Shared/ViewModels/ProviderListStore.swift"

func TestLocationListStorePublishesTheSdkSnapshot(t *testing.T) {
	store := locationFeedRead(t, locationFeedStore)
	changed := locationFeedSection(t, locationFeedStore, store,
		"private func locationsChanged() {", "private func finishRequest(")
	locationFeedInOrder(t, "locationsChanged", changed,
		"let snapshot = viewController.getSnapshot()",
		"if snapshot.showLocations, let locations = snapshot.locations { handleLocations(locations) } else { clearLocations() }",
		"feedNotice = snapshot.feedNotice",
	)
	placeholder := locationFeedSection(t, locationFeedStore, store, "var showLoadingPlaceholder: Bool {", "}")
	if !strings.Contains(placeholder, "feedNotice == SdkLocationsFeedNoticeLoading") {
		t.Fatal("the loading placeholder no longer follows the sdk's notice")
	}
	filter := locationFeedSection(t, locationFeedStore, store,
		"func filterLocations(_ query: String) async -> Result<Void, Error> {", "waiters.append(continuation)")
	if strings.Contains(filter, "providerCountries = []") || strings.Contains(filter, "clearLocations()") {
		t.Fatal("a new query still clears the rows itself: which rows show is the sdk's")
	}
}

func TestLocationListViewsDrawTheSdkNotice(t *testing.T) {
	notice := locationFeedRead(t, "app/network/Main/Connect/ProviderListSheet/LocationsFeedNoticeView.swift")
	locationFeedInOrder(t, "LocationsFeedNoticeView", notice,
		"if feedNotice == SdkLocationsFeedNoticeLoading {",
		"ProgressView()",
		"} else if feedNotice == SdkLocationsFeedNoticeFailed {",
		"SectionLoadFailedView(retry: retry)",
		"} else if feedNotice == SdkLocationsFeedNoticeNoResults {",
		`Text("No providers")`,
	)
	sheet := locationFeedRead(t, "app/network/Main/Connect/ProviderListSheet/ProviderListSheetView.swift")
	if !strings.Contains(sheet, "LocationsFeedNoticeView(feedNotice: feedNotice, retry: retry)") {
		t.Fatal("the iOS sheet no longer draws the sdk's notice")
	}
	ios := locationFeedRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")
	if !strings.Contains(ios, "feedNotice: providerListStore.feedNotice, retry: {") {
		t.Fatal("the iOS connect screen no longer passes the store's notice and Retry")
	}
	mac := locationFeedRead(t, "app/network/Main/Connect/ConnectView-macOS.swift")
	if !strings.Contains(mac, "LocationsFeedNoticeView(feedNotice: feedNotice, retry: refresh)") ||
		!strings.Contains(mac, "feedNotice: providerListStore.feedNotice )") {
		t.Fatal("the macOS table no longer draws the store's notice")
	}
	// the words are the catalog's
	catalog, err := os.ReadFile(filepath.Join(locationFeedRoot(t), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{`"No providers"`, `"Couldn't load. Check your connection and try again."`, `"Retry"`} {
		if !strings.Contains(string(catalog), key+" : {") {
			t.Errorf("the string catalog has no %s", key)
		}
	}
}
