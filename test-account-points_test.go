package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The account points on Apple (owner, 2026-12-08, through the coordinator:
// account points join the earnings work in the sdk): the sums by event, the
// net and a payment's points are the sdk's (SdkAccountPointsSumsOf,
// SdkAccountPointsPaymentSumsOf), and so is the load rule, in which a failed
// reload keeps the points shown (SdkAccountPointsLoadAfterRead), with their
// tests in the sdk. Apple bucketed the events itself, summed a payment's
// points itself, and kept its own load rule.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-account-points_test.go

func accountPointsRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return accountPointsCode(string(data))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func accountPointsCode(source string) string {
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
func accountPointsSection(t *testing.T, where, code, from, to string) string {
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

func TestAccountPointsAreTheSdks(t *testing.T) {
	store := accountPointsRead(t, "Shared/ViewModels/AccountPointsStore.swift")
	for _, want := range []string{
		"let sums = SdkAccountPointsSumsOf(result.accountPoints)",
		"self.netPoints = sums?.net ?? 0",
		"self.referralPoints = sums?.linkedAccount ?? 0",
		"self.loadState = SdkAccountPointsLoadAfterRead(loadState, true)",
		"self.loadState = SdkAccountPointsLoadAfterRead(loadState, false)",
		"SdkAccountPointsPaymentSumsOf(points, paymentId)",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the points are not the sdk's: %s", want)
		}
	}
	for _, gone := range []string{"+= pointValue", "SdkNanoPointsToPoints(", "AccountPointEvent(rawValue:", "SectionLoad.of(hasData: hasLoaded"} {
		if strings.Contains(store, gone) {
			t.Errorf("the store keeps its own bucketing or load rule: %s", gone)
		}
	}
}
