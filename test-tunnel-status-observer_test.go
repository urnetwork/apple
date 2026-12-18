package main

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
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
// service and no Xcode run here. Each scenario runs in a process of its own
// and is a test of its own. UR_TUNNEL_STATUS_SOURCE_ROOT runs the same driver
// against another source tree, such as the sources before the fix.
// Run: GOWORK=off go test -count=1 test-tunnel-status-observer_test.go

type tunnelStatusBuild struct {
	t *testing.T
	// this repository, whatever source tree runs
	repository string
	root       string
	fixtures   string
	temporary  string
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
	repository := filepath.Dir(source)
	root := repository
	fixtures := filepath.Join(repository, "tests/native/tunnel-status")
	if alternate := os.Getenv("UR_TUNNEL_STATUS_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return &tunnelStatusBuild{t: t, repository: repository, root: root, fixtures: fixtures, temporary: t.TempDir()}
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

// mustRun in `directory`, with `environment` added.
func (self *tunnelStatusBuild) mustRunIn(directory string, environment []string, name string, args ...string) string {
	self.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.Dir = directory
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	command.Env = append(os.Environ(), environment...)
	output, err := command.CombinedOutput()
	if err != nil {
		self.t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// What `binary` writes for `input`, its errors kept for a failure.
func (self *tunnelStatusBuild) answers(binary string, input string) string {
	self.t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, binary)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	command.Stdin = strings.NewReader(input)
	var output, errors bytes.Buffer
	command.Stdout = &output
	command.Stderr = &errors
	if err := command.Run(); err != nil {
		self.t.Fatalf("%s failed: %v\n%s", binary, err, errors.String())
	}
	return output.String()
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

// The production sources the driver runs, unchanged. The observer and the
// shared profile set are only in trees that have them.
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
		"app/network/Shared/VPNProfileSet.swift",
		// the provider's storage is marked excluded from backup (2026-12-18)
		"app/network/Shared/SdkStorageBackup.swift",
	} {
		source := filepath.Join(self.root, path)
		if _, err := os.Stat(source); err != nil {
			if os.IsNotExist(err) && (strings.HasSuffix(path, "TunnelStatusObserver.swift") || strings.HasSuffix(path, "VPNProfileSet.swift") || strings.HasSuffix(path, "SdkStorageBackup.swift")) {
				continue
			}
			self.t.Fatal(err)
		}
		sources = append(sources, source)
	}
	return sources
}

// The driver, built from the production sources and the fixtures.
func (self *tunnelStatusBuild) driver() string {
	self.t.Helper()
	self.module("NetworkExtension")
	self.module("URnetworkSdk")
	binary := filepath.Join(self.temporary, "tunnel-status")
	args := []string{"-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(self.temporary, "module-cache"),
		"-I", self.temporary}
	args = append(args, self.sources()...)
	args = append(args, filepath.Join(self.fixtures, "Support.swift"), filepath.Join(self.fixtures, "Main.swift"),
		"-L", self.temporary, "-lNetworkExtension", "-lURnetworkSdk",
		"-Xlinker", "-rpath", "-Xlinker", self.temporary, "-o", binary)
	self.mustRun("/usr/bin/swiftc", args...)
	return binary
}

// Runs one scenario of the driver in a process of its own, which must pass
// all of its `checks`.
func runTunnelStatusScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	build := newTunnelStatusBuild(t)
	binary := build.driver()
	// the provider's storage and the defaults land in a home of the test's own
	home := filepath.Join(build.temporary, "home")
	if err := os.MkdirAll(home, 0700); err != nil {
		t.Fatal(err)
	}
	output, err := build.run([]string{"HOME=" + home, "CFFIXED_USER_HOME=" + home}, binary, scenario)
	passed := fmt.Sprintf("tunnel status observers, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("tunnel status checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The macOS provider host loads once at start, follows only its own
// profiles' connections, asks a connected tunnel for its identity once per
// connect, loads one at a time on configuration changes, waits out a failed
// load, and does nothing once closed.
func TestTunnelStatusProviderHostActsOnItsOwnConnectionsOnce(t *testing.T) {
	runTunnelStatusScenario(t, "provider-host", 24)
}

// Through 88 restarts of a tunnel that dies as it starts, each saving the
// profile twice, the store reads the profiles again on each change from the
// process's shared profile objects (VPNProfileSet), and makes no connection
// object after its start: NetworkExtension never lets one go, and the iOS
// app's grew from 429 to 738 in 12 minutes of restarts (TestFlight
// 2026.12.13).
func TestTunnelStatusRestartLoopMakesNoConnectionObjects(t *testing.T) {
	runTunnelStatusScenario(t, "restart-loop", 4)
}

// The provide power store does the same with the power mode, and the
// foreground hands the mode to a running tunnel without a load.
func TestTunnelStatusProvidePowerStoreActsOnItsOwnConnectionsOnce(t *testing.T) {
	runTunnelStatusScenario(t, "provide-power-store", 21)
}

// As the macOS app runs them: one load each at start, one message each, and
// neither one's loads make the other load.
func TestTunnelStatusHostAndStoreLoadOnceEachAtStart(t *testing.T) {
	runTunnelStatusScenario(t, "host-and-store", 2)
}

// The scenarios run the fixture's copy of the sdk's once per connect decision
// (URnetworkSdk.swift's SdkTunnelConnectOnce; this repository does not build
// the sdk), so the copy must answer as the sdk's own (tunnel_connect_once.go).
// Both answer every sequence of four reports over the sdk's statuses, a
// status the sdk does not have, and three connect times (none, a connect, a
// later connect), each sequence to a new decision; every state the decision
// reaches meets every report. The sdk is the one beside this repository, or
// URNETWORK_SDK_SOURCE; skipped without one.
func TestTunnelStatusFixtureConnectOnceAnswersAsTheSdk(t *testing.T) {
	build := newTunnelStatusBuild(t)
	sdk := filepath.Join(filepath.Dir(build.repository), "sdk")
	if dir := os.Getenv("URNETWORK_SDK_SOURCE"); dir != "" {
		sdk = dir
	}
	decisionSource, err := os.ReadFile(filepath.Join(sdk, "tunnel_connect_once.go"))
	if err != nil {
		t.Skipf("no sdk tunnel_connect_once.go beside this repository (set URNETWORK_SDK_SOURCE): %v", err)
	}
	statusSource, err := os.ReadFile(filepath.Join(sdk, "app_provider.go"))
	if err != nil {
		t.Fatal(err)
	}
	module, err := os.ReadFile(filepath.Join(sdk, "go.mod"))
	if err != nil {
		t.Fatal(err)
	}
	goVersion := regexp.MustCompile(`(?m)^go (\S+)$`).FindSubmatch(module)
	if goVersion == nil {
		t.Fatal("the sdk's go.mod has no go line; update this contract")
	}
	statusMatches := regexp.MustCompile(`(?m)^\s*(AppProviderTunnelStatus\w+)\s*=\s*("[^"]*")`).FindAllStringSubmatch(string(statusSource), -1)
	if len(statusMatches) < 3 {
		t.Fatalf("app_provider.go has %d AppProviderTunnelStatus values; update this contract", len(statusMatches))
	}
	statuses := []string{}
	constants := []string{}
	for _, match := range statusMatches {
		constants = append(constants, "\t"+match[1]+" = "+match[2])
		statuses = append(statuses, strings.Trim(match[2], `"`))
	}
	statuses = append(statuses, "not-a-tunnel-status")

	// the sdk's decision, its file as it is, in a program of its own
	program := filepath.Join(build.temporary, "sdk-connect-once")
	if err := os.MkdirAll(program, 0700); err != nil {
		t.Fatal(err)
	}
	packageClause := regexp.MustCompile(`(?m)^package sdk$`)
	if !packageClause.Match(decisionSource) {
		t.Fatal("tunnel_connect_once.go is not in package sdk; update this contract")
	}
	decision := packageClause.ReplaceAllString(string(decisionSource), "package main")
	for name, contents := range map[string]string{
		"go.mod":                 "module sdkconnectonce\n\ngo " + string(goVersion[1]) + "\n",
		"tunnel_connect_once.go": decision,
		"statuses.go":            "package main\n\nconst (\n" + strings.Join(constants, "\n") + "\n)\n",
		"main.go":                tunnelStatusSdkAnswers,
	} {
		if err := os.WriteFile(filepath.Join(program, name), []byte(contents), 0600); err != nil {
			t.Fatal(err)
		}
	}
	goBinary := filepath.Join(build.temporary, "sdk-connect-once-answers")
	build.mustRunIn(program, []string{"GOWORK=off", "GOFLAGS=-mod=mod", "GOPROXY=off", "GOTOOLCHAIN=local"},
		"go", "build", "-o", goBinary, ".")

	// the fixture's copy
	build.module("URnetworkSdk")
	swiftBinary := filepath.Join(build.temporary, "fixture-connect-once-answers")
	build.mustRun("/usr/bin/swiftc", "-swift-version", "5",
		"-module-cache-path", filepath.Join(build.temporary, "module-cache"), "-I", build.temporary,
		filepath.Join(build.fixtures, "ConnectOnceAnswers.swift"),
		"-L", build.temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", build.temporary, "-o", swiftBinary)

	alphabet := []string{}
	for _, status := range statuses {
		for _, connectTimeUnixMilli := range []int64{0, 1_800_000_000_000, 1_800_000_600_000} {
			alphabet = append(alphabet, fmt.Sprintf("%s=%d", status, connectTimeUnixMilli))
		}
	}
	if 26 < len(alphabet) {
		t.Fatalf("%d reports do not fit the letters; update this contract", len(alphabet))
	}
	var input strings.Builder
	input.WriteString(strings.Join(alphabet, " ") + "\n")
	sequences := []string{}
	sequence := make([]byte, 4)
	var spell func(position int)
	spell = func(position int) {
		if position == len(sequence) {
			sequences = append(sequences, string(sequence))
			return
		}
		for letter := range len(alphabet) {
			sequence[position] = byte('a' + letter)
			spell(position + 1)
		}
	}
	spell(0)
	input.WriteString(strings.Join(sequences, "\n") + "\n")

	sdkAnswers := strings.Split(strings.TrimSpace(build.answers(goBinary, input.String())), "\n")
	fixtureAnswers := strings.Split(strings.TrimSpace(build.answers(swiftBinary, input.String())), "\n")
	if len(sdkAnswers) != len(sequences) || len(fixtureAnswers) != len(sequences) {
		t.Fatalf("%d sequences, %d sdk answers, %d fixture answers", len(sequences), len(sdkAnswers), len(fixtureAnswers))
	}
	differences := 0
	for i, sequence := range sequences {
		if sdkAnswers[i] == fixtureAnswers[i] {
			continue
		}
		differences += 1
		if differences <= 10 {
			reports := []string{}
			for _, letter := range sequence {
				reports = append(reports, alphabet[letter-'a'])
			}
			t.Errorf("reports %s: the sdk acts %s, the fixture %s", strings.Join(reports, ", "), sdkAnswers[i], fixtureAnswers[i])
		}
	}
	if differences != 0 {
		t.Fatalf("the fixture's SdkTunnelConnectOnce answers %d of %d sequences unlike the sdk's TunnelConnectOnce", differences, len(sequences))
	}
	t.Logf("the fixture's copy answers all %d sequences of %d reports as the sdk's decision", len(sequences), len(alphabet))
}

// The sdk side of TestTunnelStatusFixtureConnectOnceAnswersAsTheSdk, with the
// input and output of ConnectOnceAnswers.swift.
const tunnelStatusSdkAnswers = `package main

import (
	"bufio"
	"fmt"
	"os"
	"strconv"
	"strings"
)

func main() {
	input := bufio.NewScanner(os.Stdin)
	input.Buffer(make([]byte, 64*1024), 64*1024)
	if !input.Scan() {
		fmt.Fprintln(os.Stderr, "no alphabet")
		os.Exit(2)
	}
	type report struct {
		status               string
		connectTimeUnixMilli int64
	}
	alphabet := []report{}
	for _, pair := range strings.Fields(input.Text()) {
		status, connectTime, ok := strings.Cut(pair, "=")
		connectTimeUnixMilli, err := strconv.ParseInt(connectTime, 10, 64)
		if !ok || err != nil {
			fmt.Fprintln(os.Stderr, "bad alphabet pair", pair)
			os.Exit(2)
		}
		alphabet = append(alphabet, report{status: status, connectTimeUnixMilli: connectTimeUnixMilli})
	}
	output := bufio.NewWriter(os.Stdout)
	defer output.Flush()
	for input.Scan() {
		once := NewTunnelConnectOnce()
		for _, letter := range input.Text() {
			index := int(letter - 'a')
			if index < 0 || len(alphabet) <= index {
				fmt.Fprintln(os.Stderr, "bad letter", string(letter))
				os.Exit(2)
			}
			if once.Report(alphabet[index].status, alphabet[index].connectTimeUnixMilli) {
				output.WriteByte('1')
			} else {
				output.WriteByte('0')
			}
		}
		output.WriteByte('\n')
	}
}
`

// With no synthetic NetworkExtension on the search path, the observer and its
// two owners typecheck against Apple's, at the app's deployment targets: the
// host on macOS, the observer and the store on macOS and iOS.
func TestTunnelStatusObserverNativeSdkTypes(t *testing.T) {
	build := newTunnelStatusBuild(t)
	sources := []string{
		filepath.Join(build.root, "app/network/Shared/TunnelStatusObserver.swift"),
		filepath.Join(build.root, "app/network/Shared/VPNProfileSet.swift"),
		filepath.Join(build.root, "app/network/Shared/TunnelDiagnosticsFlush.swift"),
		filepath.Join(build.root, "app/network/Shared/ViewModels/ProvidePowerStore.swift"),
		filepath.Join(build.root, "app/network/Shared/VPNProfileSystem.swift"),
		filepath.Join(build.root, "app/network/Shared/ProvidePausePolicy.swift"),
		filepath.Join(build.root, "app/network/Shared/ProvideChargingMonitor.swift"),
		filepath.Join(build.root, "app/network/Shared/TunnelProviderIdentity.swift"),
		filepath.Join(build.fixtures, "Support.swift"),
	}
	hostSources := []string{filepath.Join(build.root, "app/network/Shared/AppProvider/AppProviderHost.swift")}
	// the provider's storage is marked excluded from backup (2026-12-18)
	backup := filepath.Join(build.root, "app/network/Shared/SdkStorageBackup.swift")
	if _, err := os.Stat(backup); err == nil {
		hostSources = append(hostSources, backup)
	}
	for _, platform := range []struct {
		sdk     string
		target  string
		sources []string
	}{
		{sdk: "macosx", target: "arm64-apple-macos13.5",
			sources: append(hostSources, sources...)},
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
