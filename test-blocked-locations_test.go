package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The blocked locations screen is the sdk's BlockedLocationsViewController
// (sdk blocked_locations_view_controller_test.go): the blocked list, the
// countries a block can add (every provider country not blocked yet, matched
// by the sheet's search, whatever the location list's search or post-quantum
// filter), and the blocks and unblocks with their errors. This app took the
// location list's countries once, searched and post-quantum filtered, and its
// add sheet spun for good when there were none (owner 2026-12-08: "Fix now,
// through the SDK"). Swift that cannot be compiled here, so this reads the
// sources.
// Run: GOWORK=off go test -count=1 test-blocked-locations_test.go

func blockedRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func blockedSwiftCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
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

func blockedRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(blockedRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return blockedSwiftCode(string(data))
}

// Each part occurs after the one before it.
func blockedInOrder(t *testing.T, where, code string, parts ...string) {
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

const blockedDir = "app/network/Main/Account/BlockedLocations/"

func TestBlockedLocationsScreenDrawsTheSdkController(t *testing.T) {
	model := blockedRead(t, blockedDir+"BlockedLocationsViewModel.swift")
	blockedInOrder(t, "BlockedLocationsViewModel.swift", model,
		"guard let controller = api.openBlockedLocationsViewController() else {",
		"controller.add(BlockedLocationsChangeListener {",
		"controller.start()",
		"guard let snapshot = controller?.getSnapshot() else {",
		"availableCountries = Self.flatten(snapshot.candidates)",
		"candidatesNotice = snapshot.candidatesNotice",
		"case SdkBlockedLocationsErrorBlockFailed:",
		"case SdkBlockedLocationsErrorUnblockFailed:",
	)
	for _, part := range []string{
		"controller?.setCandidateQuery(searchCountry)", "controller?.block(location)",
		"controller?.unblock(location)", "controller?.refresh()",
	} {
		if !strings.Contains(model, part) {
			t.Errorf("BlockedLocationsViewModel.swift no longer has %q", part)
		}
	}
	sheet := blockedRead(t, blockedDir+"AddBlockedLocationSheet.swift")
	blockedInOrder(t, "AddBlockedLocationSheet.swift", sheet,
		"if candidatesNotice == SdkLocationsFeedNoticeLoading {",
		"ProgressView()",
		"} else if candidatesNotice == SdkLocationsFeedNoticeFailed {",
		"SectionLoadFailedView(retry: retry)",
	)
	if strings.Contains(sheet, "providerCountries.isEmpty") {
		t.Error("the add sheet still spins while it has no countries: an empty offer is an empty list")
	}
	account := blockedRead(t, "app/network/Main/Account/AccountNavStackView.swift")
	if !strings.Contains(account, "BlockedLocationsView( api: urApiService )") {
		t.Error("the blocked locations screen still takes countries of the app's")
	}
	for _, navigation := range []string{
		"app/network/iOS/Navigation/MainTabView.swift",
		"app/network/mac0S/Navigation/MainNavigationSplitView.swift",
	} {
		if strings.Contains(blockedRead(t, navigation), "providerCountries: providerListStore.providerCountries") {
			t.Errorf("%s still hands the location list's countries to the Account screens", navigation)
		}
	}
}

// No Swift source asks the Api for the screen itself.
func TestBlockedLocationsNoAppCopy(t *testing.T) {
	err := filepath.WalkDir(filepath.Join(blockedRoot(t), "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := blockedSwiftCode(string(data))
		for _, call := range []string{"getNetworkBlockedLocations(", "networkBlockLocation(", "networkUnblockLocation(", "func getBlockedLocations("} {
			if strings.Contains(code, call) {
				rel, _ := filepath.Rel(blockedRoot(t), path)
				t.Errorf("%s still has %s", rel, call)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
