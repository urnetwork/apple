package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The tunnel's credentials in the keychain (the rpc session and the shared
// restart credential) are read and written on one serial keychain queue
// (TunnelKeychain.swift), not on the main actor, where a keychain call waited
// on securityd and froze the app (factury crash/ios ROOT-CAUSES I2;
// test-main-actor-keychain_test.go holds every app source to it). What the
// stores keep must not change with where they run: fresh rpc material is
// saved pending and confirmed on connection, only a pending session is given
// up, a saved one is reused, a sign-out's clears come before the next
// sign-in's reads, and nothing on its way from the keychain replaces what the
// main actor holds now.
//
// The production queue, stores and rpc session keeper run against a synthetic
// URnetworkSdk (tests/native/tunnel-keychain) and an in-memory keychain whose
// four calls stand in for the Security framework's: nothing reaches securityd
// or the user's keychain, and the driver stops before any write if the stand
// in is not the one called. A busy securityd is a gate the keychain holds a
// call at until a later turn of the main queue opens it, so a call made on the
// main thread holds that turn back and is caught, with no sleep. No Xcode runs
// here. Each scenario runs in a process of its own and is a test of its own.
// UR_TUNNEL_KEYCHAIN_SOURCE_ROOT runs the same driver against another source
// tree.
// Run: GOWORK=off go test -count=1 test-tunnel-keychain_test.go

type tunnelKeychainBuild struct {
	t         *testing.T
	root      string
	fixtures  string
	temporary string
}

func newTunnelKeychainBuild(t *testing.T) *tunnelKeychainBuild {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel keychain checks need the Apple toolchain")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	root := repository
	if alternate := os.Getenv("UR_TUNNEL_KEYCHAIN_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return &tunnelKeychainBuild{
		t:         t,
		root:      root,
		fixtures:  filepath.Join(repository, "tests/native/tunnel-keychain"),
		temporary: t.TempDir(),
	}
}

// Runs `name` in its own bounded process group, with a home of its own so
// the stores' preferences stay in the test's directory; its output is kept
// for a failure.
func (self *tunnelKeychainBuild) run(name string, args ...string) (string, error) {
	self.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	home := filepath.Join(self.temporary, "home")
	if err := os.MkdirAll(home, 0o700); err != nil {
		return "", err
	}
	command := exec.CommandContext(ctx, name, args...)
	command.Env = append(os.Environ(), "HOME="+home, "CFFIXED_USER_HOME="+home)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	return string(output), err
}

func (self *tunnelKeychainBuild) mustRun(name string, args ...string) {
	self.t.Helper()
	if output, err := self.run(name, args...); err != nil {
		self.t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
}

// The driver: the production queue, stores and keeper, the in-memory
// keychain in their module, the synthetic sdk as the module they import, and
// the scenarios.
func (self *tunnelKeychainBuild) driver() string {
	self.t.Helper()
	production := filepath.Join(self.root, "app/network/Shared/ViewModels/TunnelKeychain.swift")
	if _, err := os.Stat(production); err != nil {
		self.t.Fatalf("no keychain queue in %s: the tunnel's keychain calls run wherever they are made, the main actor among them (%v)", self.root, err)
	}
	moduleCache := filepath.Join(self.temporary, "module-cache")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(self.temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(self.fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(self.temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(self.temporary, "tunnel-keychain")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache, "-I", self.temporary,
		production, filepath.Join(self.fixtures, "Keychain.swift"), filepath.Join(self.fixtures, "main.swift"),
		"-L", self.temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", self.temporary,
		// the shared store's access group, from the bundle's info as in the app
		"-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
		"-Xlinker", filepath.Join(self.fixtures, "Info.plist"),
		"-o", binary)
	return binary
}

// Runs one scenario of the driver, which must pass all of its `checks`.
func runTunnelKeychainScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	build := newTunnelKeychainBuild(t)
	binary := build.driver()
	output, err := build.run(binary, scenario)
	passed := fmt.Sprintf("tunnel keychain, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("tunnel keychain checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// Every keychain call the main actor hands over runs off the main thread,
// the main actor goes on while securityd holds the calls, and their answers
// land on the main actor: a start's rpc session read and made, a jwt
// refresh's write and the profile refresh's read, a sign-out's clear, the
// connection's confirmed write and a pending session given up.
func TestKeychainCallsLeaveTheMainActorFree(t *testing.T) {
	runTunnelKeychainScenario(t, "main-actor", 10)
}

// The rpc session keeps its results: fresh material saved pending and made
// once, a current session answered with no keychain call, confirmed once its
// write lands and not written again, only a pending session given up, a
// superseded start's session neither landing nor lost, a confirmation for a
// session given up changing nothing, a failed confirmed write leaving it
// pending, a corrupt session replaced, and unreadable storage making none.
func TestRpcSessionKeepsItsResultsOffTheMainActor(t *testing.T) {
	runTunnelKeychainScenario(t, "rpc-session", 19)
}

// One queue keeps the calls in the order they were made: a sign-out's clears
// before the next bring-up's reads off the main actor, a seed after a clear
// staying, the freshest credential kept over an older write, and answers
// landing in order.
func TestKeychainCallsRunInTheOrderMade(t *testing.T) {
	runTunnelKeychainScenario(t, "order", 5)
}
