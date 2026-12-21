package main

import (
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// This checkout's apple directory.
func releaseSignatureRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the release signature test source")
	}
	return filepath.Dir(source)
}

// The direct updater's release-signature decision runs on the sdk's check
// (connect/releasesig, through SdkCheckReleaseSignatures in DirectUpdater).
// ReleaseSignature and ReleaseSelection are pure, so they compile here with
// tests/native/release-signature/main.swift, which stands in for the sdk.
func TestReleaseSignatureUsesTheSdkCheck(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("swiftc runs on macOS")
	}
	root := releaseSignatureRoot(t)
	updater := filepath.Join(root, "app", "network", "Shared", "Updater")
	program := filepath.Join(t.TempDir(), "release-signature")
	build := exec.Command("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(t.TempDir(), "module-cache"),
		filepath.Join(updater, "ReleaseSignature.swift"), filepath.Join(updater, "ReleaseSelection.swift"),
		filepath.Join(root, "tests", "native", "release-signature", "main.swift"), "-o", program)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("build: %v\n%s", err, output)
	}
	output, err := exec.Command(program).CombinedOutput()
	if err != nil || !strings.Contains(string(output), "PASS release-signature") {
		t.Fatalf("%v\n%s", err, output)
	}
}

// DirectUpdater fetches all three files and hands them to the sdk; it keeps
// no Ed25519 check of its own.
func TestDirectUpdaterAsksTheSdk(t *testing.T) {
	source, err := os.ReadFile(filepath.Join(releaseSignatureRoot(t), "app", "network", "Shared", "Updater", "DirectUpdater.swift"))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"import URnetworkSdk", "SdkCheckReleaseSignatures(", "fetchSmallAsset(offer.signaturesURL)", "check: Self.sdkReleaseSignatureCheck"} {
		if !strings.Contains(string(source), want) {
			t.Fatalf("DirectUpdater.swift lacks %q", want)
		}
	}
	signature, err := os.ReadFile(filepath.Join(releaseSignatureRoot(t), "app", "network", "Shared", "Updater", "ReleaseSignature.swift"))
	if err != nil {
		t.Fatal(err)
	}
	for _, gone := range []string{"Curve25519", "publicKeyBase64", "requireUpdateSignature"} {
		if strings.Contains(string(signature), gone) {
			t.Fatalf("ReleaseSignature.swift still has its own check (%s): the sdk's policy decides", gone)
		}
	}
}
