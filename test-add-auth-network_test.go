package main

import (
	"context"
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

// The added sign-in goes to the network that asked for it. An attempt
// remembers its network as it starts, its request goes out for that network
// (AddAuthRequest.swift), and the provider's page closes with the sheet or the
// sign-out.
//
// The guarded AddAuth and the credential's reader run here as they are,
// against a synthetic URnetworkSdk (tests/native/add-auth-network). The sheet
// and the authentication session need the sdk and a window, so those tests
// read their sources. No Xcode runs here. UR_ADD_AUTH_NETWORK_SOURCE_ROOT
// runs the same checks against another source tree.
// Run: GOWORK=off go test -count=1 test-add-auth-network_test.go

const (
	addAuthNetworkRequestPath = "app/network/Main/Account/Settings/AddAuthRequest.swift"
	addAuthNetworkSheetPath   = "app/network/Main/Account/Settings/AddAuthSheet.swift"
)

// This repository, and the source tree under test.
func addAuthNetworkRoots(t *testing.T) (repository string, root string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository = filepath.Dir(source)
	root = repository
	if alternate := os.Getenv("UR_ADD_AUTH_NETWORK_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return repository, root
}

// A source under test without its line comments, each run of white space one
// space: a comment is no proof, and a line break no difference.
func addAuthNetworkCode(t *testing.T, rel string) string {
	t.Helper()
	_, root := addAuthNetworkRoots(t)
	data, err := os.ReadFile(filepath.Join(root, rel))
	if err != nil {
		t.Fatal(err)
	}
	code := regexp.MustCompile(`(?m)^\s*//.*$`).ReplaceAllString(string(data), "")
	return strings.Join(strings.Fields(code), " ")
}

// The braced body after `head`.
func addAuthNetworkBody(t *testing.T, code string, head string) string {
	t.Helper()
	_, rest, ok := strings.Cut(code, head)
	if !ok {
		t.Fatalf("no %q", head)
	}
	depth := 0
	for i, r := range rest {
		switch r {
		case '{':
			depth += 1
		case '}':
			depth -= 1
			if depth == 0 {
				return rest[:i+1]
			}
		}
	}
	t.Fatalf("%q does not end", head)
	return ""
}

// Runs `name` in its own bounded process group.
func addAuthNetworkRun(t *testing.T, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// The guarded AddAuth, with the network that asked signed in and without it.
func TestAddAuthIsSentOnlyForTheNetworkThatAsked(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Fatal("the add sign-in checks need the Apple toolchain")
	}
	repository, root := addAuthNetworkRoots(t)
	request := filepath.Join(root, addAuthNetworkRequestPath)
	if _, err := os.Stat(request); err != nil {
		t.Fatalf("no request for the network that asked (%v)", err)
	}
	fixtures := filepath.Join(repository, "tests/native/add-auth-network")
	temporary := t.TempDir()
	moduleCache := filepath.Join(temporary, "module-cache")
	addAuthNetworkRun(t, "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache,
		"-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(temporary, "add-auth-network")
	addAuthNetworkRun(t, "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", moduleCache, "-I", temporary,
		request, filepath.Join(root, "app/network/Shared/BrowserSso.swift"), filepath.Join(fixtures, "main.swift"),
		"-L", temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", temporary,
		"-o", binary)
	lines := strings.Split(strings.TrimSpace(addAuthNetworkRun(t, binary)), "\n")
	if answer := lines[len(lines)-1]; answer != "ok" {
		t.Error(answer)
	}
}

// The network compared is that of the credential the api sends.
func TestAddAuthComparesTheApisOwnCredential(t *testing.T) {
	service := addAuthNetworkCode(t, "app/network/Shared/Services/UrApiService/UrApiService.swift")
	if !strings.Contains(service, `var signedInNetworkId: String? { networkIdOfByJwt(api?.getByJwt() ?? "") }`) {
		t.Error("the signed-in network is not read from the api's own credential")
	}
}

// Every request of the sheet names the network its attempt started under, and
// every attempt remembers it as it starts, before its page opens.
func TestEveryAddSheetAttemptRemembersItsNetwork(t *testing.T) {
	sheet := addAuthNetworkCode(t, addAuthNetworkSheetPath)
	if strings.Contains(sheet, "api.addAuth(args)") {
		t.Error("the add sheet sends a request without the network that asked")
	}
	for _, finish := range []string{
		"private func completeApiBrowserSignIn(",
		"private func completeBrowserSignIn(",
		"private func completeWalletAuth(",
		"private func handleAppleResult(",
		"private func handleGoogleSignIn(",
		"private func addAuth()",
	} {
		if !strings.Contains(addAuthNetworkBody(t, sheet, finish), "guard try await api.addAuth(args, askedBy: askedByNetworkId) else {") {
			t.Errorf("%q does not add for the network that asked", finish)
		}
	}

	const remembers = "askedByNetworkId = api.signedInNetworkId"
	if !strings.Contains(addAuthNetworkBody(t, sheet, "private func beginAttempt()"), remembers) {
		t.Error("a starting attempt does not remember its network")
	}
	for _, start := range []string{
		"private func startApiBrowserSignIn(",
		"private func startBrowserSignIn(",
		"private func connectWallet(",
		"private func handleGoogleSignIn(",
		"private func addAuth()",
	} {
		body := addAuthNetworkBody(t, sheet, start)
		begin := strings.Index(body, "beginAttempt()")
		if begin < 0 {
			t.Errorf("%q does not begin an attempt", start)
			continue
		}
		if wait := strings.Index(body, "await "); 0 <= wait && wait < begin {
			t.Errorf("%q waits before it remembers its network", start)
		}
	}
	// Apple's attempt starts with its request
	if !strings.Contains(sheet, "request: { request in "+remembers) {
		t.Error("the Apple attempt does not remember its network")
	}
}

// Closing the sheet, or the sign-out that takes it away, ends the provider's
// sign-in: the task is cancelled, and a cancelled task closes the page.
func TestTheProvidersPageClosesWithTheAddSheet(t *testing.T) {
	sheet := addAuthNetworkCode(t, addAuthNetworkSheetPath)
	if !strings.Contains(addAuthNetworkBody(t, sheet, ".onDisappear"), "endProviderSignIn()") {
		t.Error("the closed sheet leaves the provider's sign-in waiting")
	}
	end := addAuthNetworkBody(t, sheet, "private func endProviderSignIn()")
	for _, line := range []string{"providerSignInTask?.cancel()", "AppleIdAuthorization.cancel()"} {
		if !strings.Contains(end, line) {
			t.Errorf("ending the provider's sign-in lacks %q", line)
		}
	}
	// on iOS the page itself can take the sheet off the screen, so there only a
	// sign-out ends it
	if !strings.Contains(end, "#if os(iOS) guard askedByNetworkId != api.signedInNetworkId else { return } #endif") {
		t.Error("on iOS the page that covers the sheet ends its own sign-in")
	}
	for _, start := range []string{
		"providerSignInTask = Task { await handleGoogleSignIn() }",
		"providerSignInTask = Task { let outcome = await ApiBrowserSignIn.signInInSession(",
	} {
		if !strings.Contains(sheet, start) {
			t.Errorf("the sheet does not keep %q", start)
		}
	}

	session := addAuthNetworkCode(t, "app/network/Shared/ApiBrowserSignIn.swift")
	_, session, ok := strings.Cut(session, "private final class ApiBrowserSignInSession")
	if !ok {
		t.Fatal("no authentication session")
	}
	run := addAuthNetworkBody(t, session, "func run(_ url: URL, callbackScheme: String) async -> End")
	for _, line := range []string{
		"await withTaskCancellationHandler {",
		"guard !Task.isCancelled else { continuation.resume(returning: .cancelled) return }",
		"onCancel: { Task { @MainActor in self.cancel() } }",
	} {
		if !strings.Contains(run, line) {
			t.Errorf("the authentication session lacks %q", line)
		}
	}
	cancel := addAuthNetworkBody(t, session, "private func cancel()")
	if !strings.Contains(cancel, "session?.cancel() finish(.cancelled)") {
		t.Error("a cancelled authentication session keeps its page or its caller waiting")
	}
}
