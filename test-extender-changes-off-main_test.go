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

// The changes of the space's extenders run off the main actor. The sdk's
// setSettings, setPrivateExtender, importShare and resetExtenders each stop
// the space's extender network and wait for all of it to end, so on the main
// actor one of them stops the app from answering. The store makes the calls,
// each inside ExtenderChanges.run, which runs its work in a detached task.
// ExtenderChangesOffMainTests holds the calls and has the main actor go on.
//
// These read the Swift, which can't run here, without its comments.
//
// Run: GOWORK=off go test -count=1 test-extender-changes-off-main_test.go

const (
	extenderChangesRunner = "app/network/Shared/ViewModels/ExtenderChanges.swift"
	extenderChangesStore  = "app/network/Shared/ViewModels/ExtenderSettingsStore.swift"
)

var (
	extenderChangesComments = regexp.MustCompile(`(?s)/\*.*?\*/|(?m)^\s*//[^\n]*$`)
	// a call on a controller; the store's own functions of these names are
	// called on the store
	extenderChangesCall = regexp.MustCompile(`\b\w*[cC]ontroller\??\.(setSettings|setPrivateExtender|importShare|resetExtenders)\(`)
)

func extenderChangesRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

// The code of one source file, empty when there is none.
func extenderChangesSwift(path string) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return extenderChangesComments.ReplaceAllString(string(data), "")
}

// The code of each `changes.run(` block, and the code without them.
func extenderChangesBlocks(code string) (blocks string, rest string) {
	for {
		at := strings.Index(code, "changes.run(")
		if at < 0 {
			return blocks, rest + code
		}
		rest += code[:at]
		end := len(code)
		depth := 0
	scan:
		for i := at; i < len(code); i++ {
			switch code[i] {
			case '{':
				depth++
			case '}':
				depth--
				if depth == 0 {
					end = i + 1
					break scan
				}
			}
		}
		blocks += code[at:end] + "\n"
		code = code[end:]
	}
}

func TestExtenderChangesRunOffTheMainActor(t *testing.T) {
	root := extenderChangesRoot(t)
	runner := strings.Join(strings.Fields(extenderChangesSwift(filepath.Join(root, extenderChangesRunner))), " ")
	if !strings.Contains(runner, "return await Task.detached(priority: .userInitiated) { work() }.value") {
		t.Errorf("%s does not run its work in a detached task", extenderChangesRunner)
	}
	blocks, _ := extenderChangesBlocks(extenderChangesSwift(filepath.Join(root, extenderChangesStore)))
	made := map[string]bool{}
	for _, match := range extenderChangesCall.FindAllStringSubmatch(blocks, -1) {
		made[match[1]] = true
	}
	for _, name := range []string{"setSettings", "setPrivateExtender", "importShare", "resetExtenders"} {
		if !made[name] {
			t.Errorf("%s does not make the sdk's %s inside ExtenderChanges.run", extenderChangesStore, name)
		}
	}
}

func TestNoExtenderChangeIsMadeOutsideExtenderChanges(t *testing.T) {
	root := extenderChangesRoot(t)
	scanned := 0
	err := filepath.WalkDir(filepath.Join(root, "app", "network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		scanned++
		_, rest := extenderChangesBlocks(extenderChangesSwift(path))
		for _, call := range extenderChangesCall.FindAllString(rest, -1) {
			rel, _ := filepath.Rel(root, path)
			t.Errorf("%s makes %s...) outside ExtenderChanges.run, on the main actor", rel, call)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if scanned == 0 {
		t.Fatal("no Swift source was read")
	}
}
