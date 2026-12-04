package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The device's bring-up does its local state i/o off the main actor
// (factury crash/ios ROOT-CAUSES I2, the residual): the startup kept the
// running tunnel's instance with a write that syncs to disk, and the publish
// read the stored jwt from the local state's files, both on the main actor,
// which waits on the disk then. The bring-up (DeviceBringUp.run, on the device
// work queue) makes the write, under its retirement fence, and reads the jwt;
// the main actor only applies what it read. Read from the source, since it
// needs the SDK and SwiftUI. No Xcode runs here.
// Run: GOWORK=off go test -count=1 test-main-actor-device-io_test.go

func mainActorIoRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The part of text from `from` up to the first `to` after it; fatal when
// either is missing, so a contract cannot pass on an empty slice.
func mainActorIoBetween(t *testing.T, where, text, from, to string) string {
	t.Helper()
	start := strings.Index(text, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	part := text[start:]
	end := strings.Index(part[len(from):], to)
	if end < 0 {
		t.Fatalf("%s has nothing after %q up to %q", where, from, to)
	}
	return part[:len(from)+end]
}

const mainActorIoDeviceManager = "app/network/Shared/ViewModels/DeviceManager.swift"

// The startup restores the running tunnel's instance in the bring-up, not on
// the main actor where it parses it.
func TestStartupKeepsTheTunnelInstanceOffTheMainActor(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	// the main actor's part of the startup, up to the tests' own seam
	startup := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"let finishInitialization = {", "guard let initializeDevice else {")
	if strings.Contains(startup, "setInstanceId(") {
		t.Fatal("the startup writes the tunnel's instance on the main actor: the write syncs to disk")
	}
	bringUpCall := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"guard let initializeDevice else {", "admitted:")
	if !strings.Contains(bringUpCall, "activeTunnelInstanceId: activeTunnelInstanceId") {
		t.Fatal("the startup does not hand the tunnel's instance to the bring-up")
	}

	run := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"func run() -> DeviceBringUpOutcome {", "let newDevice = SdkNewDeviceRemoteWithDefaults(")
	restore := strings.Index(run, "restoreActiveTunnelInstanceId(")
	snapshot := strings.Index(run, "getAuthStateSnapshot()")
	if restore < 0 || snapshot < 0 || snapshot < restore {
		t.Fatal("the bring-up does not keep the tunnel's instance before it reads the instance it builds the device for")
	}
	if !strings.Contains(run[restore:], "retirement: retirement") {
		t.Fatal("the bring-up keeps the tunnel's instance outside its retirement fence: a retired one would write after a sign-out")
	}
	restoreFunc := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"static func restoreActiveTunnelInstanceId(", "\n    }\n")
	if !strings.Contains(restoreFunc, "retirement.unlessRetired({ try localState.setInstanceId(instanceId) })") {
		t.Fatal("the restore does not write under the retirement fence")
	}
}

// The publish applies the jwt the bring-up read, and reads no local state
// file itself.
func TestDevicePublishReadsNoJwtFileOnTheMainActor(t *testing.T) {
	source := mainActorIoRead(t, mainActorIoDeviceManager)

	publish := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"private func publishDevice(_ built: DeviceBringUpResult", "\n    }\n")
	for _, read := range []string{"updateParsedJwt()", "parseByJwt(", "getByJwt()", "getLocalState()"} {
		if strings.Contains(publish, read) {
			t.Fatalf("the publish on the main actor reads the local state (%s)", read)
		}
	}
	if !strings.Contains(publish, "applyParsedJwt(built.parsedJwt, storedByJwt: built.storedByJwt)") {
		t.Fatal("the publish does not apply the jwt the bring-up read")
	}

	run := mainActorIoBetween(t, mainActorIoDeviceManager, source,
		"func run() -> DeviceBringUpOutcome {", "return .built(DeviceBringUpResult(")
	if !strings.Contains(run, "localState.parseByJwt()") || !strings.Contains(run, "localState.getByJwt()") {
		t.Fatal("the bring-up does not read the stored jwt")
	}
}
