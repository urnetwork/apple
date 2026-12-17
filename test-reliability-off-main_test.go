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

// The network reliability window is read off the main actor, and the screens
// draw a plain reading of it (factury crash/android A23, the Apple side). The
// window is a gomobile object and each of its values is a call into the sdk.
// The store published the window itself, and NetworkReliabilityView's init
// read its lists one item at a time, its chart runs and its countries on the
// main actor, at each poll and at every rebuild of the screens that hold it;
// the Android app had the main thread inside the same read when the system
// declared it not responding.
//
// Read from the source, since the store and the view need the SDK and SwiftUI:
// no root test can run them, and no Xcode runs here. The scan covers every
// app source, so a new read of the window on the main actor anywhere fails it.
// Run: GOWORK=off go test -count=1 test-reliability-off-main_test.go

const reliabilityOffMainStore = "app/network/Shared/ViewModels/NetworkReliabilityStore.swift"

func reliabilityOffMainDir(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

// Swift source without its comments, every run of white space one space.
func reliabilityOffMainSwift(source string) string {
	source = regexp.MustCompile(`(?s)/\*.*?\*/`).ReplaceAllString(source, " ")
	lines := strings.Split(source, "\n")
	for i, line := range lines {
		if at := strings.Index(line, "//"); 0 <= at {
			lines[i] = line[:at]
		}
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func TestNetworkReliabilityStoreReadsTheWindowOffTheMainActor(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(reliabilityOffMainDir(t), reliabilityOffMainStore))
	if err != nil {
		t.Fatal(err)
	}
	code := reliabilityOffMainSwift(string(data))

	// the window is taken from the result once, and read only in a detached
	// task, through NetworkReliabilityReading
	if n := strings.Count(code, "result.reliabilityWindow"); n != 1 {
		t.Fatalf("%s reads the result's window %d times, expected once", reliabilityOffMainStore, n)
	}
	if !strings.Contains(code, "let window = result.reliabilityWindow reliabilityWindow = await Task.detached(priority: .userInitiated) { () -> NetworkReliabilityReading? in window.map { NetworkReliabilityReading(window: $0) } }.value") {
		t.Errorf("%s no longer reads the window in a detached task and publishes the reading", reliabilityOffMainStore)
	}
	// what the screens observe is the plain reading, never the gomobile window
	if !strings.Contains(code, "@Published private(set) var reliabilityWindow: NetworkReliabilityReading?") {
		t.Errorf("%s no longer publishes a NetworkReliabilityReading", reliabilityOffMainStore)
	}
}

func TestNoScreenReadsTheReliabilityWindow(t *testing.T) {
	// the window's sdk types and the sdk's chart read
	sdkReads := regexp.MustCompile(`\b(SdkReliabilityWindow|SdkReliabilityChartRunList|SdkCountryMultiplier|SdkReliabilityChartOf)\b`)
	root := filepath.Join(reliabilityOffMainDir(t), "app")
	storeFound := false
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, err := filepath.Rel(reliabilityOffMainDir(t), path)
		if err != nil {
			return err
		}
		rel = filepath.ToSlash(rel)
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := reliabilityOffMainSwift(string(data))
		if rel == reliabilityOffMainStore {
			storeFound = true
			if !strings.Contains(code, "init(window: SdkReliabilityWindow) {") {
				t.Errorf("%s no longer reads the window into a NetworkReliabilityReading", rel)
			}
			return nil
		}
		for _, match := range sdkReads.FindAllString(code, -1) {
			t.Errorf("%s names %s: only %s reads the reliability window, off the main actor", rel, match, reliabilityOffMainStore)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if !storeFound {
		t.Fatalf("%s not found", reliabilityOffMainStore)
	}
}
