package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The create network form's name check is the sdk's: its
// NetworkNameValidationViewController debounces, checks, times out and re-runs
// a failed check, and decides whether the name allows create (sdk
// network_name_check.go; owner 2026-12-08: "Fix now, through the SDK"). Apple
// ran its own copy (Authenticate/CreateNetwork/NetworkNameCheck.swift), one of
// four that had drifted apart: the debounce, the re-run spacing and the
// timeout differed on every app.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-network-name-check_test.go

func nameCheckRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space.
func nameCheckCode(source string) string {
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

func nameCheckRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(nameCheckRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return nameCheckCode(string(data))
}

const nameCheckViewModel = "app/network/Authenticate/CreateNetwork/CreateNetworkViewModel.swift"

// The form's view model reports each edit to the sdk and draws its snapshot:
// the line, the field's style, and whether the form may be submitted.
func TestNetworkNameCheckViewModelDrawsTheSdks(t *testing.T) {
	model := nameCheckRead(t, nameCheckViewModel)
	for _, want := range []string{
		"networkNameValidationVc?.setNetworkName(networkName)",
		"networkNameValidationVc?.getNetworkNameCheck()",
		"networkNameAllowsCreate = snapshot.allowsCreate",
		".add(NetworkNameCheckChangeListener",
		"formIsValid = networkNameAllowsCreate &&",
		"case SdkNetworkNameCheckStateFailed: setNetworkNameSupportingText(ViewModel.networkNameCheckFailed)",
		`static let networkNameCheckFailed: LocalizedStringKey = "Couldn't check availability. You can still continue."`,
	} {
		if !strings.Contains(model, want) {
			t.Errorf("CreateNetworkViewModel does not draw the sdk's name check: missing %s", want)
		}
	}
	for _, gone := range []string{"scheduleOnMain", "asyncAfter", "debounceDelay", ".networkCheck("} {
		if strings.Contains(model, gone) {
			t.Errorf("CreateNetworkViewModel still runs its own name check: %s", gone)
		}
	}
}

// The app's own state machine, as words: its class and its state enum.
var nameCheckAppCopy = regexp.MustCompile(`\bNetworkNameCheck\b|\bNetworkNameCheckState\b`)

// The app's copy is gone: no Swift file, the app's or its tests', declares or
// uses it.
func TestNetworkNameCheckHasNoAppCopy(t *testing.T) {
	root := nameCheckRoot(t)
	if _, err := os.Stat(filepath.Join(root, "app/network/Authenticate/CreateNetwork/NetworkNameCheck.swift")); err == nil {
		t.Error("NetworkNameCheck.swift, the app's own name check, is back")
	}
	scanned := 0
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if entry.Name() == "build" {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		scanned += 1
		if found := nameCheckAppCopy.FindString(nameCheckCode(string(data))); found != "" {
			rel, _ := filepath.Rel(root, path)
			t.Errorf("%s still uses the app's own name check: %s", filepath.ToSlash(rel), found)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if scanned < 100 {
		t.Fatalf("scanned %d Swift files; the app has hundreds", scanned)
	}
}
