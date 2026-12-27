package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A device is brought up off the main actor (DeviceBringUp.run), and a change
// of the connect options or of the advanced provider settings can be saved
// meanwhile. The device takes the saved performance profile as it is when it
// takes it, and the publish applies one saved later still, so the device never
// runs with an older profile than the saved one, and the options never show it.
//
// DeviceManager needs the SDK and the rest of the app, so this reads the
// source.
// Run: GOWORK=off go test -count=1 test-performance-profile-bring-up_test.go

const bringUpProfileDeviceManager = "app/network/Shared/ViewModels/DeviceManager.swift"

// The code of the device manager between two of its lines, with its comments
// gone and every run of white space one space.
func bringUpProfileSection(t *testing.T, from, to string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), bringUpProfileDeviceManager))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines = append(lines, line)
		}
	}
	code := strings.Join(lines, "\n")
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", bringUpProfileDeviceManager, from)
	}
	length := strings.Index(code[start+len(from):], to)
	if length < 0 {
		t.Fatalf("%s: no %q after %q", bringUpProfileDeviceManager, to, from)
	}
	return strings.Join(strings.Fields(code[start:start+len(from)+length+len(to)]), " ")
}

func TestTheDeviceTakesTheSavedProfileAsItIsThen(t *testing.T) {
	run := bringUpProfileSection(t, "func run() -> DeviceBringUpOutcome {", "return .built(DeviceBringUpResult(")

	taken := "if let performanceProfile = localState.getPerformanceProfile() { device.setPerformanceProfile(performanceProfile) }"
	construction := strings.Index(run, "SdkNewDeviceRemoteWithDefaults(")
	at := strings.Index(run, taken)
	if construction < 0 || at < construction {
		t.Fatalf("the built device does not take the profile saved at that moment (%q)", taken)
	}
	if reads := strings.Count(run, "localState.getPerformanceProfile()"); reads != 1 {
		t.Fatalf("the bring-up reads the saved profile %d times, not once", reads)
	}
	if shown := strings.Index(run, "device.getPerformanceProfile()"); shown < at {
		t.Fatal("the profile to show is read before the device takes the saved one")
	}
}

func TestAProfileSavedWhileADeviceIsBroughtUpIsApplied(t *testing.T) {
	const newer = "isPerformanceProfileNewerThanBringUp"

	// each profile the app saves is noted, with a device or without one
	propagate := bringUpProfileSection(t, "private func propagatePerformanceProfileToDevice() {", "\n    }\n")
	noted := strings.Index(propagate, newer+" = true")
	if noted < 0 || strings.Index(propagate, "PerformanceProfilePropagationPlan(") < noted {
		t.Fatal("a saved profile is not noted for the device being brought up")
	}

	// from before the bring-up can read the saved one
	prepare := bringUpProfileSection(t, "private func prepareBringUp(", "return (bringUp, follow)")
	cleared := strings.Index(prepare, newer+" = false")
	if cleared < 0 || strings.Index(prepare, "DeviceBringUp(") < cleared {
		t.Fatal("a new bring-up does not start with no newer profile")
	}

	// and the published device takes it, instead of the options going back
	publish := bringUpProfileSection(t, "private func publishDevice(_ built: DeviceBringUpResult", "\n    }\n")
	applied := strings.Index(publish,
		"if "+newer+" { propagatePerformanceProfileToDevice() } else { applyPerformanceProfile(built.performanceProfile) }")
	device := strings.Index(publish, "self.device = device")
	if device < 0 || applied < device {
		t.Fatal("the published device does not take a profile saved while it was brought up")
	}
	if strings.Count(publish, "applyPerformanceProfile(") != 1 {
		t.Fatal("the publish shows the bring-up's profile over a newer one")
	}
}
