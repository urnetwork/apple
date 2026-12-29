package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The Top 200 line on Apple (owner, 2026-12-08: "Fix now, through the SDK"):
// one close-to-line rule (sdk SnTopCloseToLine: the borderline label, or an
// estimate within 20% of the line either way) and one Earnings tile (sdk
// SnTopTile: kind, action, close to the line), both decided in the sdk as it
// decodes GET /sn/top and /sn/top/me, with their tests in the sdk. Apple kept
// the margin rule itself (ProtocolClaimPrompt.closeMargin) and decided the
// tile from the row, and its tile said nothing of the line: the claim flow had
// no "close to the line" line, and a claimed fleet near the line no warning. A
// claimed tile's warning that its spot is at risk is the sdk's too
// (SnTopTile.DemotionWarning: close to the line, or 20% or more below it;
// owner, 2026-12-08: "Show the warning"), where Apple warned only close to the
// line.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-top200-close-to-line_test.go

func top200Read(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main", rel))
	if err != nil {
		t.Fatal(err)
	}
	return top200Code(string(data))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func top200Code(source string) string {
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

// The text from `from` to the first `to` after it.
func top200Section(t *testing.T, where, code, from, to string) string {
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

func TestTop200CloseToLineIsTheSdks(t *testing.T) {
	client := top200Read(t, "Leaderboard/Protocol/SnTopSdkClient.swift")
	for _, want := range []string{
		"closeToLine: row.closeToLine,",
		"tile: Self.tile(result.tile)",
		"case SdkSnTopTileKindClaim: kind = .claim",
		"case SdkSnTopTileKindClaimed: kind = .claimed",
		"case SdkSnTopTileActionClaim: action = .claim",
		"case SdkSnTopTileActionClaimingSoon: action = .claimingSoon",
		"case SdkSnTopTileActionSign: action = .sign",
		"return SnTopTileInfo(kind: kind, action: action, closeToLine: tile.closeToLine, demotionWarning: tile.demotionWarning)",
	} {
		if !strings.Contains(client, want) {
			t.Errorf("SnTopSdkClient.swift does not carry the sdk's answer: %s", want)
		}
	}
	prompt := top200Read(t, "Leaderboard/Protocol/ProtocolTopPresentation.swift")
	if !strings.Contains(prompt, "let close = row.closeToLine") {
		t.Error("the claim prompt's close-to-the-line warning is not the sdk's")
	}
	for _, gone := range []string{"closeMargin", "abs(row.margin)"} {
		if strings.Contains(prompt, gone) {
			t.Errorf("the app keeps its own close-to-the-line rule: %s", gone)
		}
	}
}

func TestTop200TileIsTheSdks(t *testing.T) {
	presentation := top200Read(t, "Account/Earnings/Top200TilePresentation.swift")
	of := top200Section(t, "Top200TilePresentation.swift", presentation, "static func of(_ top: SnTopMeResultInfo?) -> Top200TilePresentation? {", "case .none: return nil }")
	for _, want := range []string{
		"let tile = top.tile switch tile.kind {",
		"action: tile.action == .claim ? .claim : .claimingSoon, closeToLine: tile.closeToLine,",
		"action: .claimed(signs: tile.action == .sign), closeToLine: tile.closeToLine,",
	} {
		if !strings.Contains(of, want) {
			t.Errorf("the tile does not draw the sdk's: %s", want)
		}
	}
	for _, gone := range []string{"row.claimPrompt", "bindingOpen"} {
		if strings.Contains(of, gone) {
			t.Errorf("the tile decides for itself: %s", gone)
		}
	}
	tiles := top200Read(t, "Account/Earnings/EarningsTiles.swift")
	for _, want := range []string{
		"if tile.closeToLine { Text(verbatim: ProtocolText.claimBorderline)",
	} {
		if !strings.Contains(tiles, want) {
			t.Errorf("the tile does not say the network is close to the line: %s", want)
		}
	}
}

// A claimed tile warns that its spot is at risk when the sdk says so
// (SnTopTile.DemotionWarning), never on closeness alone: far below the line it
// warns too.
func TestTop200ClaimedWarningIsTheSdks(t *testing.T) {
	presentation := top200Read(t, "Account/Earnings/Top200TilePresentation.swift")
	of := top200Section(t, "Top200TilePresentation.swift", presentation, "static func of(_ top: SnTopMeResultInfo?) -> Top200TilePresentation? {", "case .none: return nil }")
	if !strings.Contains(of, "action: .claimed(signs: tile.action == .sign), closeToLine: tile.closeToLine, demotionWarning: tile.demotionWarning") {
		t.Error("the claimed tile's warning is not the sdk's demotion warning")
	}
	tiles := top200Read(t, "Account/Earnings/EarningsTiles.swift")
	if !strings.Contains(tiles, `if tile.demotionWarning { Text("Your score is close to the eviction floor. Add routable IPs to keep the spot.")`) {
		t.Error("the claimed tile does not draw the sdk's demotion warning")
	}
	if strings.Contains(tiles, `if tile.closeToLine { Text("Your score is close to the eviction floor.`) {
		t.Error("the claimed tile warns on closeness alone")
	}
	client := top200Read(t, "Leaderboard/Protocol/SnTopSdkClient.swift")
	if !strings.Contains(client, "demotionWarning: tile.demotionWarning)") {
		t.Error("SnTopSdkClient.swift does not carry the sdk's demotion warning")
	}
}

// A claimed spot that hasn't started (SnTopTileKindStarts) has its tile on the
// Earnings page and its line on the Protocol tab's own card, ranked or not. The
// server ends the claim prompt once a binding is on record, so without them the
// app showed nothing of the spot until its first epoch.
func TestTop200SpotStartIsShown(t *testing.T) {
	for _, c := range []struct {
		file string
		want []string
	}{
		{"Leaderboard/Protocol/SnTopSdkClient.swift", []string{
			"case SdkSnTopTileKindStarts: kind = .starts",
			"start: Self.start(row)",
			"case SdkSnTopStartsTextDated: return SnTopSpotStartInfo(epoch: row.boundFromEpoch, date: date(row.boundFromTime))",
		}},
		{"Account/Earnings/Top200TilePresentation.swift", []string{
			"case .starts: guard let row = top.me.row, let start = row.start else {",
			"action: .starts(start, signs: tile.action == .sign),",
		}},
		{"Account/Earnings/EarningsTiles.swift", []string{
			"if case .starts(let start, _) = tile.action { ProtocolSpotStartLine(start: start)",
			"case .starts(_, let signs), .claimed(let signs):",
		}},
		{"Leaderboard/Protocol/ProtocolStatusColumn.swift", []string{
			"if let start = me.row?.start { ProtocolSpotStartLine(start: start) }",
		}},
	} {
		code := top200Read(t, c.file)
		for _, want := range c.want {
			if !strings.Contains(code, want) {
				t.Errorf("%s does not show the start of a claimed spot: %s", c.file, want)
			}
		}
	}
}
