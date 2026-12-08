package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The private extender saves through the sdk (owner, 2026-12-08: "Fix now,
// through the SDK"): ExtenderViewController's GetPrivateExtender and
// SetPrivateExtender, one save for every app, which trims the fields, clears
// the value for a blank address and writes nothing when it is unchanged, in
// place (sdk extender_private_ui_test.go). This store compared first and then
// handed the space manager an update callback, which makes a new space
// generation for any value set, and adopted what came back as the active
// space; Android and Windows did not even compare, so an unchanged Save
// rebuilt the space. Swift cannot be built here, so this reads the sources
// with their comments and the contents of their strings blanked:
//   - the store's controller protocol has both calls, which the sdk
//     controller answers;
//   - Save saves through the controller and the form reads back through it;
//   - nothing in the store writes the space's values, compares them first or
//     sets the active space.
// Run: GOWORK=off go test -count=1 test-private-extender-save_test.go

func privateExtenderSaveRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(privateExtenderSaveCode(string(data))), " ")
}

// Swift with its comments blanked, line and (nested) block, and the contents
// of its string literals blanked, the quotes kept.
func privateExtenderSaveCode(source string) string {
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

func TestPrivateExtenderSavesThroughTheController(t *testing.T) {
	store := privateExtenderSaveRead(t, "Shared/ViewModels/ExtenderSettingsStore.swift")
	for _, want := range []string{
		"func getPrivateExtender() -> SdkNetExtender?",
		"func setPrivateExtender(_ ip: String?, secret: String?) -> Bool",
		"extension SdkExtenderViewController: ExtenderSettingsController {}",
		"viewController.setPrivateExtender(privateExtender.ip, secret: privateExtender.secret)",
		"viewController?.getPrivateExtender()",
	} {
		if !strings.Contains(store, want) {
			t.Errorf("the store does not go through the controller (%s)", want)
		}
	}
}

func TestPrivateExtenderNoOwnWrite(t *testing.T) {
	store := privateExtenderSaveRead(t, "Shared/ViewModels/ExtenderSettingsStore.swift")
	for _, own := range []string{
		// the write: an update callback through the space manager, which
		// makes a new space generation for any value set
		"updateNetworkSpace(",
		"ExtenderNetworkSpaceUpdateCallback",
		"values.netExtender",
		"setActiveNetworkSpace(",
		// the compare first, and the read of the space beside the controller
		"stored?.ip",
		"getNetExtender()",
	} {
		if strings.Contains(store, own) {
			t.Errorf("the store keeps its own private extender write (%s)", own)
		}
	}
}
