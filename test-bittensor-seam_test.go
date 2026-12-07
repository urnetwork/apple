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

// The payout key's flow (sdk BittensorLocalKeyFlow) reads its store, the
// Keychain, on its caller's thread as it is made and for a reload, the Key
// screen's opening, a reveal and a confirmation's start, and the app made
// those calls on the main actor, where each read waited on securityd (factury
// crash/ios ROOT-CAUSES I2, the payout key's part). The seam
// (SdkBittensorKeyFlow) now makes the flow and every call that changes it on
// the store's queue, in the order the app makes them, and answers its reads
// from the flow's state at once (test-main-actor-keychain_test.go holds the
// app's calls to the queue).
//
// The production seam and store run against a synthetic URnetworkSdk whose
// flow reads the store where the sdk's does (tests/native/bittensor-seam),
// with an in-memory keychain behind the store's own seam (BittensorKeychain):
// nothing reaches securityd or the user's keychain. A busy securityd is a gate
// the keychain holds a call at until a later turn of the main queue opens it,
// so a call made on the main thread holds that turn back and is caught, with
// no sleep. No Xcode runs here. Each scenario runs in a process of its own and
// is a test of its own. UR_BITTENSOR_SEAM_SOURCE_ROOT runs the same driver
// against another source tree.
// Run: GOWORK=off go test -count=1 test-bittensor-seam_test.go

type bittensorSeamBuild struct {
	t         *testing.T
	root      string
	fixtures  string
	temporary string
}

func newBittensorSeamBuild(t *testing.T) *bittensorSeamBuild {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the payout key seam checks need the Apple toolchain")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	root := repository
	if alternate := os.Getenv("UR_BITTENSOR_SEAM_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return &bittensorSeamBuild{
		t:         t,
		root:      root,
		fixtures:  filepath.Join(repository, "tests/native/bittensor-seam"),
		temporary: t.TempDir(),
	}
}

// Runs `name` in its own bounded process group, with a home of its own so
// the store's notes stay in the test's directory; its output is kept for a
// failure.
func (self *bittensorSeamBuild) run(name string, args ...string) (string, error) {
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

func (self *bittensorSeamBuild) mustRun(name string, args ...string) {
	self.t.Helper()
	if output, err := self.run(name, args...); err != nil {
		self.t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
}

// The driver: the production store and seam, the synthetic sdk as the module
// they import, and the scenarios.
func (self *bittensorSeamBuild) driver() string {
	self.t.Helper()
	directory := filepath.Join(self.root, "app/network/Main/Account/Earnings/BittensorKey")
	store := filepath.Join(directory, "BittensorLocalKeyStore.swift")
	data, err := os.ReadFile(store)
	if err != nil {
		self.t.Fatal(err)
	}
	if !strings.Contains(string(data), "static let queue = DispatchQueue(") {
		self.t.Fatalf("the payout key's store in %s has no queue: the app calls it, and the flow that reads it, where it is, the main actor among them", self.root)
	}
	moduleCache := filepath.Join(self.temporary, "module-cache")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(self.temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(self.fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(self.temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(self.temporary, "bittensor-seam")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache, "-I", self.temporary,
		store, filepath.Join(directory, "BittensorKeyFlowSeam.swift"), filepath.Join(self.fixtures, "main.swift"),
		"-L", self.temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", self.temporary,
		"-o", binary)
	return binary
}

// Runs one scenario of the driver, which must pass all of its `checks`.
func runBittensorSeamScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	build := newBittensorSeamBuild(t)
	binary := build.driver()
	output, err := build.run(binary, scenario)
	passed := fmt.Sprintf("bittensor seam, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("payout key seam checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The flow is made and changed off the main thread while securityd holds the
// keychain: the main actor goes on with the card loading, and the made flow
// and each call land and are heard.
func TestPayoutKeyFlowLeavesTheMainActorFree(t *testing.T) {
	runBittensorSeamScenario(t, "main-actor", 8)
}

// The seam's calls run in the order the app made them: a hide made after a
// reveal hides the words, the reads answer at once with no keychain call, and
// the close comes last.
func TestPayoutKeyFlowCallsRunInTheOrderMade(t *testing.T) {
	runBittensorSeamScenario(t, "order", 6)
}
