package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
	"time"
)

// The tunnel's storage of its keys, its sign-in and its destination, over the real sdk: tests/native/TunnelNative*Tests.swift
// with the whole production files that they name, in a test bundle of their own that no app hosts. The production files are a
// module URnetwork, as the tests import it. All of it is linked into the one bundle, so there is one Go runtime in the process.
// State is temporary, the sdk's endpoints are loopback, and no VPN profile, provider or keychain is touched.
//
// It needs a Mac and the sdk's frameworks: `make init build_apple` in sdk/build, beside this repository.
// Run: GOWORK=off go test -count=1 test-tunnel-native_test.go

var tunnelNativeTests = []string{
	"TunnelNativeAuthRecoveryTests.swift",
	"TunnelNativeKeyPersistenceTests.swift",
	"TunnelNativeOptionalStorageTests.swift",
}

// of app/extension: what those tests call, whole and unchanged
var tunnelNativeProduction = []string{
	"TunnelAuthRecoveryContinuation.swift",
	"TunnelDeviceAuthSettlementObserver.swift",
	"TunnelDeviceKeyPersistence.swift",
	"TunnelLocalStateIdentity.swift",
}

const tunnelNativeInfo = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TunnelNative</string>
<key>CFBundleIdentifier</key><string>network.ur.tests.tunnel-native</string>
<key>CFBundleName</key><string>TunnelNative</string>
<key>CFBundlePackageType</key><string>BNDL</string>
</dict></plist>
`

func tunnelNativeRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	return filepath.Dir(source)
}

// Every file of tests/native that is an XCTest runs here: a new one is in no target of the project, and nothing else would.
func TestEveryNativeXCTestIsRun(t *testing.T) {
	paths, err := filepath.Glob(filepath.Join(tunnelNativeRoot(t), "tests/native/*Tests.swift"))
	if err != nil {
		t.Fatal(err)
	}
	found := []string{}
	for _, path := range paths {
		found = append(found, filepath.Base(path))
	}
	if strings.Join(found, " ") != strings.Join(tunnelNativeTests, " ") {
		t.Fatalf("tests/native has %v, and test-tunnel-native_test.go runs %v", found, tunnelNativeTests)
	}
}

func TestTunnelNative(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel's native tests need the Apple toolchain")
	}
	root := tunnelNativeRoot(t)
	slices, err := filepath.Glob(filepath.Join(root, "../sdk/build/apple/URnetworkExtensionSdk.xcframework/macos-*"))
	if err != nil {
		t.Fatal(err)
	}
	if len(slices) != 1 {
		t.Fatalf("the tunnel's native tests need the sdk's own framework for macOS, and sdk/build/apple/URnetworkExtensionSdk.xcframework "+
			"beside this repository has %d of them: first run `make init build_apple` in sdk/build", len(slices))
	}
	temporary := t.TempDir()
	run := func(limit time.Duration, name string, args ...string) string {
		t.Helper()
		ctx, cancel := context.WithTimeout(context.Background(), limit)
		defer cancel()
		command := exec.CommandContext(ctx, name, args...)
		command.Env = append(os.Environ(), "TMPDIR="+temporary)
		output, err := command.CombinedOutput()
		if err != nil {
			t.Fatalf("%s %s failed: %v\n%s", name, args[0], err, output)
		}
		return string(output)
	}

	developer := filepath.Join(strings.TrimSpace(
		run(time.Minute, "/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-platform-path")), "Developer")
	architecture := map[string]string{"arm64": "arm64", "amd64": "x86_64"}[runtime.GOARCH]
	swiftc := func(args ...string) {
		t.Helper()
		run(10*time.Minute, "/usr/bin/xcrun", append([]string{"--sdk", "macosx", "swiftc", "-swift-version", "5", "-j", "2",
			"-num-threads", "2", "-Onone", "-parse-as-library", "-target", architecture + "-apple-macosx13.5",
			"-module-cache-path", filepath.Join(temporary, "module-cache"), "-F", slices[0]}, args...)...)
	}
	in := func(folder string, names []string) []string {
		paths := []string{}
		for _, name := range names {
			paths = append(paths, filepath.Join(root, folder, name))
		}
		return paths
	}

	library := filepath.Join(temporary, "libURnetwork.a")
	swiftc(append([]string{"-module-name", "URnetwork", "-enable-testing", "-static", "-emit-library", "-emit-module",
		"-emit-module-path", filepath.Join(temporary, "URnetwork.swiftmodule"), "-o", library},
		in("app/extension", tunnelNativeProduction)...)...)

	bundle := filepath.Join(temporary, "TunnelNative.xctest")
	contents := filepath.Join(bundle, "Contents")
	if err := os.MkdirAll(filepath.Join(contents, "MacOS"), 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(contents, "Info.plist"), []byte(tunnelNativeInfo), 0600); err != nil {
		t.Fatal(err)
	}
	frameworks, libraries := filepath.Join(developer, "Library/Frameworks"), filepath.Join(developer, "usr/lib")
	args := append([]string{"-module-name", "TunnelNative", "-I", temporary, "-I", libraries, "-F", frameworks}, in("tests/native", tunnelNativeTests)...)
	args = append(args, library, "-L", libraries, "-framework", "URnetworkExtensionSdk", "-framework", "XCTest",
		// what the Go archive takes from the system: names, certificates
		"-framework", "CoreFoundation", "-framework", "Security", "-lresolv",
		"-Xlinker", "-rpath", "-Xlinker", frameworks, "-Xlinker", "-rpath", "-Xlinker", libraries,
		"-Xlinker", "-bundle", "-o", filepath.Join(contents, "MacOS/TunnelNative"))
	swiftc(args...)

	want := 0
	for _, path := range in("tests/native", tunnelNativeTests) {
		source, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		want += len(regexp.MustCompile(`(?m)^    func test\w*\(\)`).FindAll(source, -1))
	}
	output := run(10*time.Minute, "/usr/bin/xcrun", "xctest", bundle)
	// a skipped test has other words here, so it isn't taken for one that ran
	if want == 0 || !strings.Contains(output, fmt.Sprintf("Executed %d tests, with 0 failures", want)) {
		t.Fatalf("the tunnel's native tests: %d were to run and pass:\n%s", want, output)
	}
	t.Logf("%d tests ran", want)
}
