package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The join notification's mark on the hotspot proxy devices screen clears by
// the sdk's one rule (owner, 2026-12-08: "Fix now, through the SDK"):
// ProxyViewController keeps the device a link named marked for the showing in
// which the screen showed it, and clears it at the Stop that ends the showing
// (sdk proxy_focus_seen_test.go). This screen cleared it itself 4 s after it
// showed, Android when the screen hid or the device's sheet opened, and
// Windows and Linux at once, keeping their own copy. Swift cannot be built
// here, so this reads the sources with their comments and the contents of
// their strings blanked:
//   - no Swift source clears the focus (setFocusDeviceId) or keeps a clock for
//     it (the view's task, focusSeenSeconds, the store's clearFocus);
//   - the store starts the controller while the app presents the screen and
//     stops it when it does not, and closes it as the screen goes away, which
//     is what ends a showing for the controller.
// Run: GOWORK=off go test -count=1 test-proxy-focus-seen_test.go

func proxyFocusSeenRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func proxyFocusSeenRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(proxyFocusSeenRoot(t), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(proxyFocusSeenCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func proxyFocusSeenCode(source string) string {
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

func TestProxyFocusNoClearOfTheAppsOwn(t *testing.T) {
	root := filepath.Join(proxyFocusSeenRoot(t), "app")
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := proxyFocusSeenCode(string(data))
		rel, _ := filepath.Rel(root, path)
		for _, own := range []string{"setFocusDeviceId(", "focusSeenSeconds", "func clearFocus("} {
			if strings.Contains(code, own) {
				t.Errorf("%s clears the link's mark itself (%s)", rel, own)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	view := proxyFocusSeenRead(t, "Shared/Views/HotspotProxyView.swift")
	// the 4 s clock was a task keyed on the focus and the presentation
	if strings.Contains(view, ".task(id:") || strings.Contains(view, "Task.sleep") {
		t.Error("the screen keeps a task that times the link's mark")
	}
	if !strings.Contains(view, "store.openPendingLink()") {
		t.Error("the screen no longer opens a link that comes while it shows")
	}
}

func TestProxyFocusShowingEndsInTheController(t *testing.T) {
	store := proxyFocusSeenRead(t, "Shared/HotspotProxy/HotspotProxyStore.swift")
	for _, want := range []string{
		"let start = presentationActive",
		"if start { work.start() } else { work.stop() }",
		"closeProxyViewController(controller, device: device, on: deviceWorkQueue)",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store no longer starts, stops or closes the controller with the screen (%s)", want)
		}
	}
	view := proxyFocusSeenRead(t, "Shared/Views/HotspotProxyView.swift")
	for _, want := range []string{
		".onChange(of: presentationActive) { active in store.setPresentationActive(active) }",
		".onDisappear { store.reset() }",
	} {
		if !strings.Contains(view, want) {
			t.Errorf("the screen no longer tells the store when it shows (%s)", want)
		}
	}
}
