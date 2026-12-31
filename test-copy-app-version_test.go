package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The version in Settings can be copied, on iPhone and on the Mac: a report of
// a problem has to name it, and the row's own press opens the release notes.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-copy-app-version_test.go

func copyVersionRead(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Account/Settings", name))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func copyVersionInOrder(t *testing.T, where string, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Fatalf("%s: missing %q, or out of order", where, part)
		}
		from += at + len(part)
	}
}

// Both rows show one version and hand the same one to Copy, which stands beside
// the button that opens the release notes and not inside it.
func TestTheVersionShownIsTheVersionCopied(t *testing.T) {
	for _, name := range []string{"SettingsForm-iOS.swift", "SettingsForm-macOS.swift"} {
		code := copyVersionRead(t, name)
		copyVersionInOrder(t, name, code,
			"if let presentReleaseNotes { Button(action: presentReleaseNotes) { versionRow",
			"} else { versionRow }",
			"CopyVersionButton( version: shownVersion, copyToPasteboard: copyToPasteboard )",
			`private var shownVersion: String { version.isEmpty ? "0.0.0" : version }`,
			"private var versionRow: some View {",
			"Text(shownVersion)")
	}
}

func TestCopyVersionCopiesAndSaysSo(t *testing.T) {
	copyVersionInOrder(t, "CopyVersionButton.swift", copyVersionRead(t, "CopyVersionButton.swift"),
		"Button(action: { copyToPasteboard(version)",
		`snackbarManager.showSnackbar(message: String(localized: "Copied!"))`,
		`.accessibilityLabel(Text("Copy"))`)
}
