package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The VPN status the provider host (macOS) and the provide power store (iOS
// and macOS) act on comes from their own profiles' connections only, with a
// load at start and per configuration change, one at a time, and one action
// per connect (TunnelStatusObserver; sdk TunnelConnectOnce). Before, both
// observed every connection object in the process: the host loaded every
// profile and messaged a connected tunnel on every notification, and each
// load's new connection objects posted the next notification, until the app
// ran out of mach ports (the 2026.12.3 crashes). The store messaged the
// tunnel on every connected notification.
//
// The real sources run against a synthetic NetworkExtension
// (tests/native/tunnel-status) whose loads are held until the driver
// completes them, so loads in flight and messages are counted; no Apple VPN
// service and no Xcode run here. UR_TUNNEL_STATUS_SOURCE_ROOT runs the same
// driver against another source tree, such as the sources before the fix.
// Run: GOWORK=off go test -count=1 test-tunnel-status-observer_test.go

type tunnelStatusBuild struct {
	t         *testing.T
	root      string
	fixtures  string
	temporary string
}

func newTunnelStatusBuild(t *testing.T) *tunnelStatusBuild {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel status checks need the Apple SDK")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	root := filepath.Dir(source)
	fixtures := filepath.Join(root, "tests/native/tunnel-status")
	if alternate := os.Getenv("UR_TUNNEL_STATUS_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return &tunnelStatusBuild{t: t, root: root, fixtures: fixtures, temporary: t.TempDir()}
}

// One bounded process group, its output kept for a failure.
func (self *tunnelStatusBuild) run(environment []string, name string, args ...string) (string, error) {
	self.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	if environment != nil {
		command.Env = append(os.Environ(), environment...)
	}
	output, err := command.CombinedOutput()
	return string(output), err
}

func (self *tunnelStatusBuild) mustRun(name string, args ...string) string {
	self.t.Helper()
	output, err := self.run(nil, name, args...)
	if err != nil {
		self.t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return output
}

// The synthetic framework, as a module of the name the sources import.
func (self *tunnelStatusBuild) module(name string) {
	self.t.Helper()
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(self.temporary, "module-cache"),
		"-emit-library", "-emit-module", "-module-name", name,
		"-emit-module-path", filepath.Join(self.temporary, name+".swiftmodule"),
		filepath.Join(self.fixtures, name+".swift"), "-o", filepath.Join(self.temporary, "lib"+name+".dylib"))
}

// The production sources the driver runs, unchanged. The observer is only in
// trees that have it.
func (self *tunnelStatusBuild) sources() []string {
	self.t.Helper()
	sources := []string{}
	for _, path := range []string{
		"app/network/Shared/AppProvider/AppProviderHost.swift",
		"app/network/Shared/ViewModels/ProvidePowerStore.swift",
		"app/network/Shared/VPNProfileSystem.swift",
		"app/network/Shared/ProvidePausePolicy.swift",
		"app/network/Shared/ProvideChargingMonitor.swift",
		"app/network/Shared/TunnelProviderIdentity.swift",
		"app/network/Shared/TunnelStatusObserver.swift",
	} {
		source := filepath.Join(self.root, path)
		if _, err := os.Stat(source); err != nil {
			if os.IsNotExist(err) && strings.HasSuffix(path, "TunnelStatusObserver.swift") {
				continue
			}
			self.t.Fatal(err)
		}
		sources = append(sources, source)
	}
	return sources
}

func TestTunnelStatusObserversActOnTheirOwnConnectionsOnce(t *testing.T) {
	build := newTunnelStatusBuild(t)
	build.module("NetworkExtension")
	build.module("URnetworkSdk")
	binary := filepath.Join(build.temporary, "tunnel-status")
	args := []string{"-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(build.temporary, "module-cache"),
		"-I", build.temporary}
	args = append(args, build.sources()...)
	args = append(args, filepath.Join(build.fixtures, "Support.swift"), filepath.Join(build.fixtures, "Main.swift"),
		"-L", build.temporary, "-lNetworkExtension", "-lURnetworkSdk",
		"-Xlinker", "-rpath", "-Xlinker", build.temporary, "-o", binary)
	build.mustRun("/usr/bin/swiftc", args...)
	// the provider's storage and the defaults land in a home of the test's own
	home := filepath.Join(build.temporary, "home")
	if err := os.MkdirAll(home, 0700); err != nil {
		t.Fatal(err)
	}
	output, err := build.run([]string{"HOME=" + home, "CFFIXED_USER_HOME=" + home}, binary)
	if err != nil || !strings.Contains(output, "tunnel status observers: 47 checks passed") {
		t.Fatalf("tunnel status checks failed: %v\n%s", err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// With no synthetic NetworkExtension on the search path, the observer and its
// two owners typecheck against Apple's, at the app's deployment targets: the
// host on macOS, the observer and the store on macOS and iOS.
func TestTunnelStatusObserverNativeSdkTypes(t *testing.T) {
	build := newTunnelStatusBuild(t)
	sources := []string{
		filepath.Join(build.root, "app/network/Shared/TunnelStatusObserver.swift"),
		filepath.Join(build.root, "app/network/Shared/ViewModels/ProvidePowerStore.swift"),
		filepath.Join(build.root, "app/network/Shared/VPNProfileSystem.swift"),
		filepath.Join(build.root, "app/network/Shared/ProvidePausePolicy.swift"),
		filepath.Join(build.root, "app/network/Shared/ProvideChargingMonitor.swift"),
		filepath.Join(build.root, "app/network/Shared/TunnelProviderIdentity.swift"),
		filepath.Join(build.fixtures, "Support.swift"),
	}
	for _, platform := range []struct {
		sdk     string
		target  string
		sources []string
	}{
		{sdk: "macosx", target: "arm64-apple-macos13.5",
			sources: append([]string{filepath.Join(build.root, "app/network/Shared/AppProvider/AppProviderHost.swift")}, sources...)},
		{sdk: "iphoneos", target: "arm64-apple-ios16.0", sources: sources},
	} {
		sdkPath := strings.TrimSpace(build.mustRun("/usr/bin/xcrun", "--sdk", platform.sdk, "--show-sdk-path"))
		modules := filepath.Join(build.temporary, platform.sdk)
		if err := os.MkdirAll(modules, 0700); err != nil {
			t.Fatal(err)
		}
		moduleCache := filepath.Join(build.temporary, platform.sdk+"-module-cache")
		// the synthetic sdk, built for the same platform and target
		build.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-target", platform.target, "-sdk", sdkPath,
			"-module-cache-path", moduleCache, "-emit-module", "-module-name", "URnetworkSdk",
			"-emit-module-path", filepath.Join(modules, "URnetworkSdk.swiftmodule"),
			filepath.Join(build.fixtures, "URnetworkSdk.swift"))
		build.mustRun("/usr/bin/swiftc", append([]string{"-typecheck", "-swift-version", "5",
			"-target", platform.target, "-sdk", sdkPath, "-module-cache-path", moduleCache,
			"-I", modules}, platform.sources...)...)
		t.Logf("%s typechecks against the native NetworkExtension", platform.target)
	}
}
