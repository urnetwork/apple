package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The location searches find a country by the name the list shows (support
// inbox 10804, 10755). The list names a country in the app's language
// (locationDisplayName), while a search went to the server's English index
// alone: 香港 showed in the list and a search for it found nothing. The sdk
// matches the names when the app tells it its lookup (SdkSetCountryNamer),
// which the app does as it starts, on iOS and macOS, with the lookup the list
// uses.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-location-search-shown-names_test.go

func locationSearchShownNamesRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if code, _, _ := strings.Cut(line, "//"); strings.TrimSpace(code) != "" {
			lines = append(lines, code)
		}
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// Both app delegates, iOS and macOS, tell the sdk the list's lookup as the app
// starts.
func TestLocationSearchMatchesTheNamesTheListShows(t *testing.T) {
	delegate := locationSearchShownNamesRead(t, "AppDelegate.swift")
	inits := regexp.MustCompile(`override init\(\) \{[^}]*\}`).FindAllString(delegate, -1)
	if len(inits) != 2 {
		t.Fatalf("AppDelegate.swift has %d initializers, want the iOS and the macOS one", len(inits))
	}
	for _, init := range inits {
		if !strings.Contains(init, "SdkSetCountryNamer(LocationListCountryNamer())") {
			t.Errorf("an app delegate does not tell the sdk the list's country names, so a search finds a country by its English name only: %s", init)
		}
	}
}

// The namer and the list name a country with one lookup.
func TestLocationSearchNamerIsTheListsLookup(t *testing.T) {
	utilities := locationSearchShownNamesRead(t, filepath.Join("Shared", "Utilities", "ProviderUtils.swift"))
	namer := regexp.MustCompile(`final class LocationListCountryNamer: NSObject, SdkCountryNamerProtocol \{ func countryName\(_ countryCode: String\?\) -> String \{ ([^}]*) \} \}`).FindStringSubmatch(utilities)
	if namer == nil {
		t.Fatal("ProviderUtils.swift has no LocationListCountryNamer for the sdk")
	}
	if strings.TrimSpace(namer[1]) != `shownCountryName(countryCode ?? "")` {
		t.Errorf("the namer names a country with %q, want the list's shownCountryName", namer[1])
	}
	displayName := regexp.MustCompile(`func locationDisplayName\(isCountry: Bool, countryCode: String, serverName: String, locale: Locale = \.current\) -> String \{(.*?)\n?\} func shownCountryName`).FindStringSubmatch(utilities)
	if displayName == nil || !strings.Contains(displayName[1], "shownCountryName(countryCode, locale: locale)") {
		t.Error("locationDisplayName does not name a country with shownCountryName: the sdk's lookup and the list's must be one")
	}
}
