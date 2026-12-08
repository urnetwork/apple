package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The split rules activity row draws the sdk's reading of the action (owner,
// 2026-12-08: "Fix now, through the SDK"): BlockActionViewController's rows
// carry safetyRule and offersRouteLocal, one rule for every app (sdk
// block_action_row_test.go). This app computed "Route locally" itself from
// isSecurity, routeLocalOverridable and the row's fields, and Android and
// Windows, with their own copies, offered it for traffic the kill switch
// already routed locally. Swift cannot be built here, so this reads the
// sources with their comments and the contents of their strings blanked:
//   - the store takes both from the sdk row;
//   - BlockActionItem stores the offer it was handed and has no rule of its
//     own, and no routeLocalOverridable;
//   - the split rules view offers "Route locally" from the row's offer.
// Run: GOWORK=off go test -count=1 test-route-local-offer_test.go

func routeLocalOfferRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(routeLocalOfferCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func routeLocalOfferCode(source string) string {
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
func routeLocalOfferSection(t *testing.T, where, code, from, to string) string {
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

func TestRouteLocalOfferIsTheSdkRows(t *testing.T) {
	store := routeLocalOfferRead(t, "Shared/ViewModels/BlockActionsStore.swift")
	row := routeLocalOfferSection(t, "BlockActionsStore.swift", store, "BlockActionItem(", "reason: action.reason,")
	for _, want := range []string{"safetyRule: action.safetyRule,", "offersRouteLocal: action.offersRouteLocal )"} {
		if !strings.Contains(store[strings.Index(store, row):], want) {
			t.Errorf("the store does not take the row's reading from the sdk row (%s)", want)
		}
	}
	for _, own := range []string{"isSecurity()", "routeLocalOverridable"} {
		if strings.Contains(store, own) {
			t.Errorf("the store derives the row's reading itself (%s)", own)
		}
	}
}

func TestBlockActionItemHasNoRouteLocalRule(t *testing.T) {
	projection := routeLocalOfferRead(t, "Shared/ViewModels/BlockActionsProjection.swift")
	item := routeLocalOfferSection(t, "BlockActionsProjection.swift", projection, "struct BlockActionItem", "struct BlockActionsProjection")
	if !strings.Contains(item, "var offersRouteLocal: Bool = false") {
		t.Error("BlockActionItem does not store the sdk row's offer (var offersRouteLocal: Bool = false)")
	}
	// the rule it kept: a computed offer from the reason, block, local and
	// the overrides
	if strings.Contains(item, "var offersRouteLocal: Bool {") {
		t.Error("BlockActionItem computes the offer itself")
	}
	if strings.Contains(item, "routeLocalOverridable") {
		t.Error("BlockActionItem keeps routeLocalOverridable")
	}
}

func TestSplitRulesViewOffersTheRowsOffer(t *testing.T) {
	view := routeLocalOfferRead(t, "Shared/Views/Stats/SplitRulesView.swift")
	if !strings.Contains(view, "if action.offersRouteLocal, let routeLocal, blockActionsStore.canCreateRule {") {
		t.Error("the split rules view no longer offers Route locally from the row's offer")
	}
	if strings.Contains(view, "routeLocalOverridable") || strings.Contains(view, "isSecurity()") {
		t.Error("the split rules view derives the offer itself")
	}
}
