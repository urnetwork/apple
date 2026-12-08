package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A failed v1 claims read on Apple (owner, 2026-12-08: "Fix now, through the
// SDK"; the coordinator chose Android's behaviour for every app): the read
// keeps the claims last read and the Unclaimed tile and the claim sheet say
// why, in a line chosen by the sdk's kind of its error
// (SdkSnClaimsReadErrorKind: unreachable, connect_wallet or other, with its
// tests in the sdk). Apple kept the claims and said nothing: `try?` dropped
// the error. The app keeps only its strings.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-claims-read-failure_test.go

func claimsReadFailureRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Account/Earnings", rel))
	if err != nil {
		t.Fatal(err)
	}
	return claimsReadFailureCode(string(data))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func claimsReadFailureCode(source string) string {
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
func claimsReadFailureSection(t *testing.T, where, code, from, to string) string {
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

func TestClaimsReadFailureKindIsTheSdks(t *testing.T) {
	models := claimsReadFailureRead(t, "EarningsModels.swift")
	if !strings.Contains(models, "return SnClaimsReadFailure(kind: SdkSnClaimsReadErrorKind(code, detail), detail: detail)") {
		t.Error("the failure's kind is not the sdk's")
	}
	tiles := claimsReadFailureRead(t, "EarningsTiles.swift")
	text := claimsReadFailureSection(t, "EarningsTiles.swift", tiles, "extension SnClaimsReadFailure {", "default: return Text(verbatim: detail)")
	for _, want := range []string{
		`case SdkSnClaimsReadErrorKindUnreachable: return Text("The chain RPC is unreachable. Try again.")`,
		`case SdkSnClaimsReadErrorKindConnectWallet: return Text("Connect a Bittensor wallet first.")`,
	} {
		if !strings.Contains(text, want) {
			t.Errorf("the line is not the kind's: %s", want)
		}
	}
}

func TestClaimsReadFailureKeepsTheClaimsAndSaysWhy(t *testing.T) {
	model := claimsReadFailureRead(t, "EarningsViewModel.swift")
	if strings.Contains(model, "try? client.claims()") {
		t.Error("the claims read still drops its error")
	}
	if !strings.Contains(model, "async let claimsTask = earningsResult { try await claimsClient.claims() }") {
		t.Error("the claims read does not keep its error")
	}
	failure := claimsReadFailureSection(t, "EarningsViewModel.swift", model, "case .failure(let error):", "} }")
	if !strings.Contains(failure, "if claimsShown.wouldShow(read) { claimsReadFailure = SnClaimsReadFailure.of(error)") {
		t.Error("a failed read does not say why while it is the newest word")
	}
	// the total it keeps is the sdk's (test-claims-total_test.go)
	for _, kept := range []string{"claims =", "afterRead(answered: true", "schedule =", "claimsShown.shows("} {
		if strings.Contains(failure, kept) {
			t.Errorf("a failed read changes what the last read listed, or takes its place: %s", kept)
		}
	}
	success := claimsReadFailureSection(t, "EarningsViewModel.swift", model, "case .success(let answer):", "case .failure(let error):")
	if !strings.Contains(success, "claimsReadFailure = nil") {
		t.Error("a read that answers does not clear the failure")
	}
	view := claimsReadFailureRead(t, "EarningsView.swift")
	if !strings.Contains(view, "readFailure: viewModel.claimsReadFailure") {
		t.Error("the Unclaimed tile is not given the failure")
	}
	tiles := claimsReadFailureRead(t, "EarningsTiles.swift")
	if !strings.Contains(tiles, "if let readFailure { readFailure.text") {
		t.Error("the Unclaimed tile does not say why")
	}
	sheet := claimsReadFailureRead(t, "ClaimAlphaSheet.swift")
	if !strings.Contains(sheet, "if let readFailure = viewModel.claimsReadFailure { readFailure.text") {
		t.Error("the claim sheet does not say why")
	}
}
