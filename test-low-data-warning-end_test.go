package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The "running low on data" warning goes as soon as new data arrives (owner,
// 2026-12-04). Swift that cannot be compiled here, so this reads its sources:
// the app asks the sdk's one rule (LowDataWarningEndedForBalance) with each
// balance, after the warning, and then takes the alert and the notification
// away. Before, both stayed until the user closed them.

func lowDataEndRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return lowDataEndCode(string(data))
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func lowDataEndCode(source string) string {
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
func lowDataEndSection(t *testing.T, where, code, from, to string) string {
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

// Each part occurs after the one before it.
func lowDataEndInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Errorf("%s: missing %q, or out of order", where, part)
			return
		}
		from += at + len(part)
	}
}

func TestLowDataWarningGoesWhenNewDataArrives(t *testing.T) {
	main := lowDataEndRead(t, "app/network/Main/MainView.swift")
	lowDataEndInOrder(t, "MainView", main,
		"lowDataWarning: { result in",
		"let localState = device.getNetworkSpace()?.getAsyncLocalState()?.getLocalState()",
		"let warning = SdkLowDataWarningForBalance(localState, result)",
		"return LowDataWarningReading(",
		"warning: warning,",
		"ended: SdkLowDataWarningEndedForBalance(localState, result)")

	model := lowDataEndRead(t, "app/network/Shared/ViewModels/SubscriptionBalanceViewModel.swift")
	lowDataEndInOrder(t, "SubscriptionBalanceViewModel", model,
		"let lowData = lowDataWarning(result)",
		"if let warning = lowData.warning {",
		"LowDataWarningNotice.post(body: body)",
		"} else if lowData.ended {",
		"dismissLowDataWarning()",
		"LowDataWarningNotice.withdraw()")

	notice := lowDataEndRead(t, "app/network/Shared/ViewModels/LowDataWarningNotice.swift")
	withdraw := lowDataEndSection(t, "LowDataWarningNotice", notice, "static func withdraw() {", "}")
	lowDataEndInOrder(t, "LowDataWarningNotice.withdraw", withdraw,
		"center.removeDeliveredNotifications(withIdentifiers: [identifier])",
		"center.removePendingNotificationRequests(withIdentifiers: [identifier])")
}
