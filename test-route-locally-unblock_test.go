package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// "Route locally" with the kill switch on makes the sdk's rule (owner,
// 2026-12-08: "User's choice wins"): the offer's editor creates the rule with
// SdkNewRouteLocallyOverride, the hosts routed locally AND allowed, so a
// safety drop the kill switch blocked leaves from this device's address, and a
// later mode change goes through SdkBlockActionOverrideWithRoute, which drops
// that allow when the rule stops routing locally. The offer made a plain local
// rule, a route override alone, which connect keeps blocked under the kill
// switch. A row tap still makes a plain rule. Swift cannot be built here, so
// this reads the sources with their comments and string contents blanked.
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

func TestRouteLocallyOfferOpensTheEditorAsTheOffer(t *testing.T) {
	view := routeLocallyUnblockRead(t, "Shared/Views/Stats/SplitRulesView.swift")
	target := routeLocallyUnblockSection(t, "SplitRulesView", view, "private struct EditorTarget: Identifiable {", "}")
	if !strings.Contains(target, "var routeLocally: Bool = false") {
		t.Error("EditorTarget does not say whether the offer opened the editor (routeLocally)")
	}
	offer := routeLocallyUnblockSection(t, "SplitRulesView", view, "private func openRouteLocalEditor(", "}")
	if !strings.Contains(offer, "routeLocally: true") {
		t.Error("the Route locally offer does not open the editor as the offer")
	}
	if !strings.Contains(view, "routeLocally: target.routeLocally") {
		t.Error("the sheet does not hand the offer to the editor")
	}
	if !strings.Contains(view, "blockActionsStore.createRule(hosts: hosts, mode: mode, routeLocally: routeLocally)") {
		t.Error("Create does not pass the offer on to the store")
	}
}

func TestRouteLocallyRuleIsTheSdksRule(t *testing.T) {
	store := routeLocallyUnblockRead(t, "Shared/ViewModels/BlockActionsStore.swift")
	create := routeLocallyUnblockSection(t, "BlockActionsStore", store,
		"func createRule(hosts: [String], mode: SplitRuleMode, routeLocally: Bool = false) {", "edit(sdkOverrides + [override]")
	offer := routeLocallyUnblockSection(t, "createRule", create, "if routeLocally && mode == .excluded {", "} else {")
	if !strings.Contains(offer, "SdkNewRouteLocallyOverride(SdkNewId(), arrayToStringList(hosts))") {
		t.Error("the offer's rule does not come from the sdk (SdkNewRouteLocallyOverride)")
	}
	if strings.Contains(offer, "blockOverride") || strings.Contains(offer, "routeOverride") {
		t.Error("the offer's rule is shaped by the app")
	}

	update := routeLocallyUnblockSection(t, "BlockActionsStore", store, "func updateRule(id: String, hosts: [String], mode: SplitRuleMode) {", "edit(overrides,")
	if !strings.Contains(update, "SdkBlockActionOverrideWithRoute(override, mode.toSdkRouteOverride())") {
		t.Error("a mode change does not take the rule from the sdk (SdkBlockActionOverrideWithRoute)")
	}
	if strings.Contains(update, "edited.blockOverride = override.blockOverride") {
		t.Error("a mode change keeps the allow itself, whatever the new route")
	}
}
