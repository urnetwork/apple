package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The leaderboard draws the sdk's controllers (owner, 2026-12-08: "Fix now,
// through the SDK"):
//   - "Show my network name" and the emoji tag change through the points
//     controller (setPublic, setEmojiTag), which holds the changed value in its
//     `me` until a page asked after the change lands and reads the rows again
//     itself. The store called the api itself, refreshed, and kept its own edit
//     clocks (ownFlagsEditedAt, ownFlagsAppliedAt) against the old `me` that
//     the refresh's first event still carried. The switch and the tag, and
//     their busy states, are the controller's on every tab, the Protocol
//     card's included.
//   - The Data tab's list is the sdk's DataLeaderboardViewController. The app
//     read it itself and drew a failed read as an empty list; it draws the
//     controller's load state, the failure with Try again among them.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-leaderboard-sdk-flags_test.go

func leaderboardFlagsRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked (string literals kept), every run of
// white space one space.
func leaderboardFlagsCode(source string) string {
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
			if c == '*' && i+1 < len(source) && source[i+1] == '/' {
				blockDepth--
				i++
			} else if c == '/' && i+1 < len(source) && source[i+1] == '*' {
				blockDepth++
				i++
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				i++
				code.WriteByte(source[i])
			} else if c == '"' || c == '\n' {
				inString = false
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
	return strings.Join(strings.Fields(code.String()), " ")
}

func leaderboardFlagsRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(leaderboardFlagsRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return leaderboardFlagsCode(string(data))
}

// The code from `from` through the next `to`, or the test fails.
func leaderboardFlagsBetween(t *testing.T, code, from, to, what string) string {
	t.Helper()
	at := strings.Index(code, from)
	if at < 0 {
		t.Fatalf("%s has no %q; update this test", what, from)
	}
	rest := code[at:]
	end := strings.Index(rest[len(from):], to)
	if end < 0 {
		t.Fatalf("cannot find the end of %q in %s", from, what)
	}
	return rest[:len(from)+end]
}

func leaderboardFlagsRequire(t *testing.T, code, what string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", what, want)
		}
	}
}

const leaderboardFlagsStore = "app/network/Main/Leaderboard/PointsLeaderboardStore.swift"

// The opt-in and the tag change through the controller; the store keeps no
// edit clock and calls neither the api nor Refresh after a change.
func TestPointsFlagsGoThroughTheController(t *testing.T) {
	code := leaderboardFlagsRead(t, leaderboardFlagsStore)
	toggle := leaderboardFlagsBetween(t, code, "func togglePointsPublic(", "func saveEmojiTag(", leaderboardFlagsStore)
	leaderboardFlagsRequire(t, toggle, leaderboardFlagsStore+" togglePointsPublic",
		"viewController.setPublic(!isPointsPublic, callback: SetPointsPublicCallback { [weak self] error in",
		"if let error { self?.actionError = error } else { onChanged?() }",
	)
	// the store's last method: through the end of the file
	at := strings.Index(code, "func saveEmojiTag(")
	if at < 0 {
		t.Fatalf("%s has no saveEmojiTag; update this test", leaderboardFlagsStore)
	}
	save := code[at:]
	leaderboardFlagsRequire(t, save, leaderboardFlagsStore+" saveEmojiTag",
		"viewController.setEmojiTag(tag, callback: SetEmojiTagCallback { result in",
		"case .success: onDone(nil) case .failure(let error): onDone(error.text)",
	)
	// the root cause: a change through the api, a Refresh, and a local value
	// held against the refresh's first, older `me`
	for _, own := range []string{
		"ownFlagsEditedAt",
		"ownFlagsAppliedAt",
		"setPointsLeaderboardPublic(",
		"SdkSetPointsLeaderboardPublicArgs",
		"SdkSetEmojiTagArgs",
		"api.setEmojiTag(",
		"self.isPointsPublic = target",
		"self.emojiTag = stored",
	} {
		if strings.Contains(code, own) {
			t.Errorf("%s keeps its own path for the network's flags (%s)", leaderboardFlagsStore, own)
		}
	}
	if strings.Contains(toggle, "refresh()") || strings.Contains(save, "refresh()") {
		t.Errorf("%s refreshes after a change itself; the controller does", leaderboardFlagsStore)
	}
	state := leaderboardFlagsBetween(t, code, "private func readState() {", "func selectSort(", leaderboardFlagsStore)
	leaderboardFlagsRequire(t, state, leaderboardFlagsStore+" readState",
		"if let meItem { if meItem.isPublic != isPointsPublic { isPointsPublic = meItem.isPublic }",
		"let settingPublic = vc.isSettingPublic()",
		"let savingEmojiTag = vc.isSavingEmojiTag()",
	)
}

// The Protocol card's switch is the points controller's opt-in, with the
// controller open while the card shows; nothing else on the leaderboard sets
// the opt-in or the tag.
func TestProtocolCardSwitchIsThePointsOptIn(t *testing.T) {
	const column = "app/network/Main/Leaderboard/Protocol/ProtocolStatusColumn.swift"
	leaderboardFlagsRequire(t, leaderboardFlagsRead(t, column), column,
		"get: { pointsStore.isPointsPublic }",
		"set: { _ in pointsStore.togglePointsPublic(onChanged: nameChanged) }",
		"isEnabled: pointsStore.me != nil, isBusy: pointsStore.isSettingPublic",
	)
	const tab = "app/network/Main/Leaderboard/Protocol/ProtocolLeaderboardTab.swift"
	leaderboardFlagsRequire(t, leaderboardFlagsRead(t, tab), tab,
		"pointsStore.open(.protocolCard, device: deviceManager.device)",
		"pointsStore.close(.protocolCard)",
	)
	root := filepath.Join(leaderboardFlagsRoot(t), "app/network")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := leaderboardFlagsCode(string(data))
		for _, own := range []string{"setPointsLeaderboardPublic(", "SdkSetEmojiTagArgs"} {
			if strings.Contains(code, own) {
				rel, _ := filepath.Rel(leaderboardFlagsRoot(t), path)
				t.Errorf("%s sets the network's flags through the api (%s)", rel, own)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// The Data tab's list is the sdk controller's, opened and closed on the
// device, read again after the visibility switch, and drawn by its load
// state: a failed read is the failure with Try again, not an empty list.
func TestDataTabIsTheSdkController(t *testing.T) {
	const model = "app/network/Main/Leaderboard/LeaderboardViewModel.swift"
	code := leaderboardFlagsRead(t, model)
	leaderboardFlagsRequire(t, code, model,
		"let dataViewController = device.openDataLeaderboardViewController()",
		"device.close(dataViewController)",
		"dataSub = dataViewController?.add(DataLeaderboardChangeListener {",
		"dataViewController?.start()",
		"case SdkDataLeaderboardLoadLoaded: load = .loaded case SdkDataLeaderboardLoadFailed: load = .failed default: load = .loading",
		"if let list = vc.getEarners() {",
		"func retryLeaderboard() { dataViewController?.refresh() }",
		"lastSavedNetworkRankingPublic = isPublic dataViewController?.refresh()",
	)
	const view = "app/network/Main/Leaderboard/LeaderboardView.swift"
	leaderboardFlagsRequire(t, leaderboardFlagsRead(t, view), view,
		"_viewModel = .init(wrappedValue: .init(apiService: api, device: device))",
		"leaderboardLoad: viewModel.leaderboardLoad, retryLeaderboard: { viewModel.retryLeaderboard() },",
		"switch leaderboardLoad { case .loaded: ForEach(",
		"case .failed: SectionLoadFailedView(retry: retryLeaderboard)",
	)
	// the root cause: the app's own read, whose failure left the list empty
	root := filepath.Join(leaderboardFlagsRoot(t), "app/network")
	checked := 0
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		checked += 1
		code := leaderboardFlagsCode(string(data))
		for _, own := range []string{"getLeaderboard()", "SdkGetLeaderboardArgs", "GetLeaderboardCallback"} {
			if strings.Contains(code, own) {
				rel, _ := filepath.Rel(leaderboardFlagsRoot(t), path)
				t.Errorf("%s reads the Data leaderboard itself (%s)", rel, own)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if checked < 100 {
		t.Fatalf("read only %d Swift files under app/network", checked)
	}
}
