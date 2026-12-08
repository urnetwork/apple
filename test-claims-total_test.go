package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The v1 claims total on Apple (owner, 2026-12-08, through the coordinator: a
// total never read shows "-" on every app): the sdk's SnClaimsTotal is
// unknown until a claims read answers, and a failed read keeps the last
// answer's (SdkSnClaimsTotalAfterRead, with its tests in the sdk). Apple
// started the total at 0 and showed 0 until a read answered, where Windows and
// Linux showed "-".
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-claims-total_test.go

func claimsTotalRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Account/Earnings", rel))
	if err != nil {
		t.Fatal(err)
	}
	return claimsTotalCode(string(data))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func claimsTotalCode(source string) string {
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
func claimsTotalSection(t *testing.T, where, code, from, to string) string {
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

func TestClaimsTotalIsTheSdks(t *testing.T) {
	models := claimsTotalRead(t, "EarningsModels.swift")
	after := claimsTotalSection(t, "EarningsModels.swift", models, "func afterRead(answered: Bool, claimableRao: Int64) -> SnClaimsTotalInfo {", "} }")
	if !strings.Contains(after, "SdkSnClaimsTotalAfterRead(prior, answered, claimableRao)") {
		t.Error("the total after a read is not the sdk's")
	}
	model := claimsTotalRead(t, "EarningsViewModel.swift")
	for _, want := range []string{
		"@Published private(set) var claimsTotal = SnClaimsTotalInfo()",
		"claimsTotal = claimsTotal.afterRead(answered: true, claimableRao: answer.totalClaimableRao)",
		"claimsTotal = claimsTotal.afterRead(answered: false, claimableRao: 0)",
	} {
		if !strings.Contains(model, want) {
			t.Errorf("the claims read does not take the sdk's total: %s", want)
		}
	}
	if strings.Contains(model, "@Published private(set) var totalClaimableRao: Int64 = 0") {
		t.Error("the view model keeps a bare total, 0 before any read")
	}
}

func TestClaimsTotalNeverReadIsADash(t *testing.T) {
	tiles := claimsTotalRead(t, "EarningsTiles.swift")
	tile := claimsTotalSection(t, "EarningsTiles.swift", tiles, "struct UnclaimedAlphaTile: View {", "extension SnClaimsReadFailure {")
	if !strings.Contains(tile, `Text(verbatim: total.known ? SnAlpha.formatAmount(rao: total.claimableRao) : "-")`) {
		t.Error("the unclaimed tile does not draw an unknown total as -")
	}
	if strings.Contains(tile, "SnAlpha.formatAmount(rao: totalClaimableRao)") {
		t.Error("the unclaimed tile draws a total never read as 0")
	}
	view := claimsTotalRead(t, "EarningsView.swift")
	if !strings.Contains(view, "total: viewModel.claimsTotal,") {
		t.Error("Earnings does not give the tile the sdk's total")
	}
}
