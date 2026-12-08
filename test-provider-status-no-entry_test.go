package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The demand area under the provider plots draws the sdk's view (owner,
// 2026-12-08: "Fix now, through the SDK"): ProviderStatusViewController's
// GetDemandView decides the area (loading, unavailable, empty, bars) and
// whether "Why?" follows it, one rule for every app (sdk
// provider_demand_view_test.go). With a poll that had no status for this
// device this app hid the chart, Windows hid the row, and Android and Linux
// said "Provider status isn't available right now"; the sdk says unavailable.
// Swift cannot be built here, so this reads the sources with their comments
// and the contents of their strings blanked:
//   - the store's snapshot takes the area and "Why?" from the sdk's view, and
//     no longer reads isLoaded, the fetch error or whether there is a status
//     to decide them;
//   - the presentation maps the sdk's area and has no hidden state;
//   - the provider statistics always show the area under their gate.
// Run: GOWORK=off go test -count=1 test-provider-status-no-entry_test.go

func providerDemandAreaRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(providerDemandAreaCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func providerDemandAreaCode(source string) string {
	var code strings.Builder
	inLineComment := false
	blockDepth := 0
	inString := false
	for i := 0; i < len(source); i++ {
		c := source[i]
		switch {
		case inLineComment:
			if c == '\n' {
				inLineComment = false
				code.WriteByte(c)
			}
		case 0 < blockDepth:
			if strings.HasPrefix(source[i:], "/*") {
				blockDepth++
				i++
			} else if strings.HasPrefix(source[i:], "*/") {
				blockDepth--
				i++
			} else if c == '\n' {
				code.WriteByte(c)
			}
		case inString:
			if c == '\\' && i+1 < len(source) {
				code.WriteString("  ")
				i++
			} else if c == '"' || c == '\n' {
				inString = false
				code.WriteByte(c)
			} else {
				code.WriteByte(' ')
			}
		default:
			if strings.HasPrefix(source[i:], "//") {
				inLineComment = true
				i++
			} else if strings.HasPrefix(source[i:], "/*") {
				blockDepth = 1
				i++
			} else {
				if c == '"' {
					inString = true
				}
				code.WriteByte(c)
			}
		}
	}
	return code.String()
}

func TestProviderDemandAreaIsTheSdksView(t *testing.T) {
	store := providerDemandAreaRead(t, "Shared/ViewModels/ProviderStatusStore.swift")
	for _, want := range []string{
		"let demandView = getDemandView()",
		"demandArea: demandView?.area ?? SdkProviderDemandAreaLoading,",
		"showsWhy: demandView?.showsWhy ?? false,",
		"providerStatusPresentation( demandArea: demandArea, showsWhy: showsWhy,",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store does not take the sdk's demand view (%s)", want)
		}
	}
	// the inputs of the rule it kept
	for _, own := range []string{"getIsLoaded()", "getLastFetchError()", "hasStatus"} {
		if strings.Contains(store, own) {
			t.Errorf("the store reads what decides the area itself (%s)", own)
		}
	}
}

func TestProviderDemandAreaHasNoHiddenState(t *testing.T) {
	presentation := providerDemandAreaRead(t, "Shared/ViewModels/ProviderStatusPresentation.swift")
	if strings.Contains(presentation, "case hidden") {
		t.Error("the presentation keeps a hidden area for a device with no status")
	}
	for _, own := range []string{"guard isLoaded", "guard hasStatus", "lastFetchError.isEmpty"} {
		if strings.Contains(presentation, own) {
			t.Errorf("the presentation decides the area itself (%s)", own)
		}
	}
	for _, want := range []string{"case SdkProviderDemandAreaLoading:", "case SdkProviderDemandAreaEmpty, SdkProviderDemandAreaBars:"} {
		if !strings.Contains(presentation, want) {
			t.Errorf("the presentation does not map the sdk's area (%s)", want)
		}
	}
	section := providerDemandAreaRead(t, "Main/Account/Earnings/ProviderStatsSection.swift")
	if strings.Contains(section, ".hidden") {
		t.Error("the provider statistics leave the demand area out")
	}
	if !strings.Contains(section, "ProviderDemandSection(snapshot: providerStatusStore.snapshot)") {
		t.Error("the provider statistics no longer show the demand area")
	}
	demand := providerDemandAreaRead(t, "Main/Account/Earnings/ProviderDemandSection.swift")
	if strings.Contains(demand, "case .hidden") {
		t.Error("the demand section keeps a hidden case")
	}
}
