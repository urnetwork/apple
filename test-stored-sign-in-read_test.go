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

// The startup's read of the stored authentication and the manager's read of
// the stored jwt run on the device work queue (StoredSignInRead.swift), not
// on the main actor, where each waited on the local state's auth lock through
// a write's sync to disk (test-main-actor-device-io_test.go). A saved session
// brings its device up with its client credential, a store without one shows
// the sign-in screen, and a store that cannot be read keeps the session and
// can be retried.
//
// The production readers run against a synthetic URnetworkSdk
// (tests/native/stored-sign-in) with the sdk's stored sign-in in memory; no
// Xcode runs here. Each scenario runs in a process of its own and is a test of
// its own. UR_STORED_SIGN_IN_SOURCE_ROOT runs the same driver against another
// source tree.
// Run: GOWORK=off go test -count=1 test-stored-sign-in-read_test.go

type storedSignInBuild struct {
	t         *testing.T
	root      string
	fixtures  string
	temporary string
}

func newStoredSignInBuild(t *testing.T) *storedSignInBuild {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the stored sign-in checks need the Apple toolchain")
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository := filepath.Dir(source)
	root := repository
	if alternate := os.Getenv("UR_STORED_SIGN_IN_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return &storedSignInBuild{
		t:         t,
		root:      root,
		fixtures:  filepath.Join(repository, "tests/native/stored-sign-in"),
		temporary: t.TempDir(),
	}
}

// Runs `name` in its own bounded process group; its output is kept for a
// failure.
func (self *storedSignInBuild) run(name string, args ...string) (string, error) {
	self.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	return string(output), err
}

func (self *storedSignInBuild) mustRun(name string, args ...string) {
	self.t.Helper()
	if output, err := self.run(name, args...); err != nil {
		self.t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
}

// The driver: the production readers, the synthetic sdk as the module they
// import, and the scenarios.
func (self *storedSignInBuild) driver() string {
	self.t.Helper()
	readers := filepath.Join(self.root, "app/network/Shared/ViewModels/StoredSignInRead.swift")
	if _, err := os.Stat(readers); err != nil {
		self.t.Fatalf("no stored sign-in readers in %s: the startup reads the stored authentication on the main actor (%v)", self.root, err)
	}
	moduleCache := filepath.Join(self.temporary, "module-cache")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(self.temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(self.fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(self.temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(self.temporary, "stored-sign-in")
	self.mustRun("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache, "-I", self.temporary,
		readers, filepath.Join(self.fixtures, "Main.swift"),
		"-L", self.temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", self.temporary,
		"-o", binary)
	return binary
}

// Runs one scenario of the driver, which must pass all of its `checks`.
func runStoredSignInScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	build := newStoredSignInBuild(t)
	binary := build.driver()
	output, err := build.run(binary, scenario)
	passed := fmt.Sprintf("stored sign-in reads, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("stored sign-in checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The startup decides from its read: the device's client credential from a
// saved session, a kept, retryable session on an unreadable store, and sign in
// on a store without a client credential. A sign-in that ended before its
// client was stored, as when the app was closed meanwhile, left such a store.
// The startup offered only a retry for it, which read the same store again, so
// the app could not be used until it was installed again.
func TestStoredAuthenticationReadDecidesTheStartup(t *testing.T) {
	runStoredSignInScenario(t, "startup", 8)
}

// The manager shows the stored jwt's claims when it parses, and none when it
// does not, when none is stored or when the store cannot be read.
func TestStoredJwtReadShowsTheStoredJwt(t *testing.T) {
	runStoredSignInScenario(t, "jwt", 6)
}
