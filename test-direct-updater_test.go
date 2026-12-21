package main

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
	"time"
)

// This checkout's apple directory.
func directUpdaterRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the direct updater test source")
	}
	return filepath.Dir(source)
}

// Any plist (entitlements included), parsed with the system plutil.
func directUpdaterPlist(t *testing.T, path string) map[string]any {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "/usr/bin/plutil", "-convert", "json", "-o", "-", path).CombinedOutput()
	if err != nil {
		t.Fatalf("%s is not a well-formed plist: %v\n%s", path, err, out)
	}
	object := map[string]any{}
	if err := json.Unmarshal(out, &object); err != nil {
		t.Fatalf("%s did not convert to a JSON object: %v\n%s", path, err, out)
	}
	return object
}

// The build settings of one XCBuildConfiguration block of project.pbxproj,
// found by the block's comment ("/* Debug */" after the id) inside the
// configuration list of the named target.
func directUpdaterBuildSettings(t *testing.T, target, configuration string) map[string]string {
	t.Helper()
	pbx, err := os.ReadFile(filepath.Join(directUpdaterRoot(t), "app", "app.xcodeproj", "project.pbxproj"))
	if err != nil {
		t.Fatal(err)
	}
	text := string(pbx)
	listRe := regexp.MustCompile(`(?s)/\* Build configuration list for PBXNativeTarget "` + regexp.QuoteMeta(target) + `" \*/ = \{.*?buildConfigurations = \((.*?)\);`)
	list := listRe.FindStringSubmatch(text)
	if list == nil {
		t.Fatalf("target %s has no configuration list", target)
	}
	idRe := regexp.MustCompile(`([0-9A-F]{24}) /\* ` + regexp.QuoteMeta(configuration) + ` \*/`)
	id := idRe.FindStringSubmatch(list[1])
	if id == nil {
		t.Fatalf("target %s has no %s configuration", target, configuration)
	}
	blockRe := regexp.MustCompile(`(?s)\t\t` + id[1] + ` /\* ` + regexp.QuoteMeta(configuration) + ` \*/ = \{.*?buildSettings = \{\n(.*?)\n\t\t\t\};`)
	block := blockRe.FindStringSubmatch(text)
	if block == nil {
		t.Fatalf("configuration %s of %s has no buildSettings", id[1], target)
	}
	settings := map[string]string{}
	for _, line := range strings.Split(block[1], "\n") {
		key, value, ok := strings.Cut(strings.TrimSpace(line), " = ")
		if !ok {
			continue
		}
		settings[strings.Trim(key, `"`)] = strings.Trim(strings.TrimSuffix(value, ";"), `"`)
	}
	return settings
}

// The direct-download build's in-app updater (app/network/Shared/Updater)
// replaces the running bundle under /Applications through a folder the user
// picks once in an open panel. In the sandbox that needs user-selected files
// READ-WRITE (the project setting that becomes
// com.apple.security.files.user-selected.read-write) and an app-scoped
// bookmark entitlement so the choice persists; both are sandbox entitlements,
// not profile-granted ones, so the Developer ID profile is unaffected. The
// App Store target keeps read-only: it updates through the store and does
// not compile the updater.
func TestDirectTargetCanReplaceItselfUnderApplications(t *testing.T) {
	for _, configuration := range []string{"Debug", "Release"} {
		direct := directUpdaterBuildSettings(t, "URnetworkDirect", configuration)
		if direct["ENABLE_APP_SANDBOX"] != "YES" {
			t.Fatalf("URnetworkDirect %s is not sandboxed: ENABLE_APP_SANDBOX = %q", configuration, direct["ENABLE_APP_SANDBOX"])
		}
		if direct["ENABLE_USER_SELECTED_FILES"] != "readwrite" {
			t.Fatalf("URnetworkDirect %s ENABLE_USER_SELECTED_FILES = %q, want readwrite (the updater replaces the bundle in the user-granted Applications folder)", configuration, direct["ENABLE_USER_SELECTED_FILES"])
		}
		store := directUpdaterBuildSettings(t, "URnetwork", configuration)
		if store["ENABLE_USER_SELECTED_FILES"] != "readonly" {
			t.Fatalf("URnetwork %s ENABLE_USER_SELECTED_FILES = %q, want readonly (the App Store build does not self-update)", configuration, store["ENABLE_USER_SELECTED_FILES"])
		}
	}

	direct := directUpdaterPlist(t, filepath.Join(directUpdaterRoot(t), "app", "network", "network-macOS-direct.entitlements"))
	if direct["com.apple.security.files.bookmarks.app-scope"] != true {
		t.Fatalf("network-macOS-direct.entitlements lacks com.apple.security.files.bookmarks.app-scope = true: %v", direct)
	}
	store := directUpdaterPlist(t, filepath.Join(directUpdaterRoot(t), "app", "network", "network-macOS.entitlements"))
	if _, present := store["com.apple.security.files.bookmarks.app-scope"]; present {
		t.Fatal("network-macOS.entitlements gained the updater's bookmark entitlement")
	}
}

// The updater code paths exist only in the direct-download build: the
// framework-facing DirectUpdater compiles under DIRECT_DOWNLOAD on macOS, and
// nothing outside that flag refers to it. The pure decisions
// (ReleaseSelection, UpdateInstallPlan) compile everywhere so the unit tests
// run them on the iOS simulator.
func TestUpdaterIsDirectDownloadOnly(t *testing.T) {
	root := filepath.Join(directUpdaterRoot(t), "app", "network")
	updater, err := os.ReadFile(filepath.Join(root, "Shared", "Updater", "DirectUpdater.swift"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(updater), "#if os(macOS) && DIRECT_DOWNLOAD\n") {
		t.Fatal("DirectUpdater.swift is not gated on os(macOS) && DIRECT_DOWNLOAD")
	}
	for _, name := range []string{"ReleaseSelection.swift", "UpdateInstallPlan.swift"} {
		pure, err := os.ReadFile(filepath.Join(root, "Shared", "Updater", name))
		if err != nil {
			t.Fatal(err)
		}
		for _, forbidden := range []string{"import AppKit", "import Security", "URLSession", "Process(", "FileManager"} {
			if strings.Contains(string(pure), forbidden) {
				t.Fatalf("%s is no longer pure: it mentions %s", name, forbidden)
			}
		}
	}
	// every reference outside the updater directory sits inside a
	// DIRECT_DOWNLOAD block
	err = filepath.Walk(root, func(path string, info os.FileInfo, err error) error {
		if err != nil || info.IsDir() || !strings.HasSuffix(path, ".swift") || strings.Contains(path, "/Shared/Updater/") {
			return err
		}
		source, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if !strings.Contains(string(source), "DirectUpdater") {
			return nil
		}
		depth := 0
		for number, line := range strings.Split(string(source), "\n") {
			trimmed := strings.TrimSpace(line)
			switch {
			case strings.HasPrefix(trimmed, "#if ") && strings.Contains(trimmed, "DIRECT_DOWNLOAD") && !strings.Contains(trimmed, "!DIRECT_DOWNLOAD"):
				depth++
			case strings.HasPrefix(trimmed, "#if "):
				// an unrelated block nested inside counts as inside
				if depth > 0 {
					depth++
				}
			case strings.HasPrefix(trimmed, "#endif"):
				if depth > 0 {
					depth--
				}
			}
			if strings.Contains(line, "DirectUpdater") && depth == 0 && !strings.HasPrefix(trimmed, "//") {
				t.Fatalf("%s:%d refers to DirectUpdater outside a DIRECT_DOWNLOAD block", path, number+1)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}
