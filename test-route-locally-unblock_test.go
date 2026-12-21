package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// "Route locally" with the kill switch on makes the sdk's rule (owner,
// 2026-12-08: "User's choice wins"; 2026-12-21: bypassed hosts leave with the
// kill switch on): the offer opens the editor in bypass, and the rule comes
// from the sdk's SplitRulesViewController, whose bypass routes the hosts
// locally AND allows them (sdk newSplitHostRule), so a safety drop the kill
// switch blocked leaves from this device's address. A mode change goes
// through the controller too, which rebuilds the rule from its mode. The app
// shapes no rule: no BlockActionOverride, RouteOverride or BlockOverride is
// built in Swift. Swift cannot be built here, so this reads the sources with
// their comments and string contents blanked.
// Run: GOWORK=off go test -count=1 test-route-locally-unblock_test.go

func routeLocallyUnblockRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(routeLocallyUnblockCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func routeLocallyUnblockCode(source string) string {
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

// The code from `from` to the first `to` after it.
func routeLocallyUnblockSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q; update this test", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end+len(to)]
}

func TestRouteLocallyOfferOpensTheEditorInBypass(t *testing.T) {
	view := routeLocallyUnblockRead(t, "Shared/Views/Stats/SplitRulesView.swift")
	offer := routeLocallyUnblockSection(t, "SplitRulesView", view, "private func openRouteLocalEditor(", "}")
	if !strings.Contains(offer, "mode: SdkSplitModeBypass") {
		t.Error("the Route locally offer does not open the editor in the sdk's bypass mode")
	}
	if !strings.Contains(offer, "selected: Set(action.hostValues)") {
		t.Error("the Route locally offer does not preselect the row's values")
	}
}

func TestRouteLocallyRuleIsTheSdksRule(t *testing.T) {
	view := routeLocallyUnblockRead(t, "Shared/Views/Stats/SplitRulesView.swift")
	save := routeLocallyUnblockSection(t, "SplitRuleEditorView", view, "private func save() {", "body: some View")
	for _, want := range []string{
		"splitRulesStore.updateHostRule(id: ruleId, hosts: hosts, mode: mode)",
		"splitRulesStore.createHostRule(hosts: hosts, mode: mode)",
	} {
		if !strings.Contains(save, want) {
			t.Errorf("the editor does not hand the rule to the sdk (%s)", want)
		}
	}
	store := routeLocallyUnblockRead(t, "Shared/ViewModels/SplitRulesStore.swift")
	for _, want := range []string{
		"viewController.createHostRule(Self.list(hosts), mode: mode)",
		"viewController.updateHostRule(ruleId, hosts: Self.list(hosts), mode: mode)",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store does not make the rule through the sdk's controller (%s)", want)
		}
	}
	for _, rel := range []string{
		"Shared/ViewModels/SplitRulesStore.swift",
		"Shared/ViewModels/BlockActionsStore.swift",
		"Shared/Views/Stats/SplitRulesView.swift",
	} {
		code := routeLocallyUnblockRead(t, rel)
		for _, shaped := range []string{"SdkBlockActionOverride()", "SdkRouteOverride()", "SdkBlockOverride()", "SdkNewRouteLocallyOverride(", "SdkBlockActionOverrideWithRoute("} {
			if strings.Contains(code, shaped) {
				t.Errorf("%s shapes a rule itself (%s)", rel, shaped)
			}
		}
	}
}
