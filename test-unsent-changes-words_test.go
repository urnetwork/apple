package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Why a choice about a change that isn't in the storage did nothing (DESIGN-UI ST20): the sdk names the reason, and one
// that the app doesn't know is told as "That didn't work", which the person can only try again. A device that has no room
// for more changes that wait was told so. These hold the words, which can't run here, to every name in the sdk's source.
// Run: GOWORK=off go test -count=1 test-unsent-changes-words_test.go
//
// URNETWORK_SDK_SOURCE names the sdk directory when it is not beside this repository; without one it is skipped.
func TestUnsentChangesHaveEachErrorOfTheSdk(t *testing.T) {
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	root := filepath.Dir(source)
	data, err := os.ReadFile(filepath.Join(root, "app/network/Main/Sidecar/Storage/UnsentChangesWords.swift"))
	if err != nil {
		t.Fatal(err)
	}
	_, after, _ := strings.Cut(string(data), "private static let errorWordsIds = [")
	words, _, found := strings.Cut(after, "\n    ]")
	if !found {
		t.Fatal("UnsentChangesWords.swift no longer has its errorWordsIds; update this test")
	}
	if !strings.Contains(words, `SdkSidecarStorageConflictErrorNoRoom: "unsaved_queue_full"`) {
		t.Error("a device with no room for more changes doesn't say so")
	}
	sdk := os.Getenv("URNETWORK_SDK_SOURCE")
	if sdk == "" {
		sdk = filepath.Join(root, "..", "sdk")
	}
	conflicts, err := os.ReadFile(filepath.Join(sdk, "sidecar_storage_conflicts.go"))
	if err != nil {
		t.Skipf("NOT TESTED: no sdk beside this repository (set URNETWORK_SDK_SOURCE): %v", err)
	}
	names := regexp.MustCompile(`(?m)^\s*(SidecarStorageConflictError\w+)\s*=\s*"\w+"`).FindAllSubmatch(conflicts, -1)
	if len(names) == 0 {
		t.Fatal("the sdk's source has no such errors; update this test")
	}
	for _, match := range names {
		if name := string(match[1]); name != "SidecarStorageConflictErrorFailed" && !strings.Contains(words, "Sdk"+name+": ") {
			t.Errorf("the sdk can say %s, which the page tells as a failure", name)
		}
	}
}
