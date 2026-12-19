package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Adding a wallet sign-in asks for an add challenge: the sdk's add purpose,
// sent on the signed-in api, whose credential names the network the challenge
// is issued to. AddAuth takes no other challenge. The add sheet's Solana
// wallet asked for a sign-in challenge (no purpose), which the server no
// longer takes for adding a sign-in method. Sign-in and network create keep
// the sign-in challenge. The app's Swift cannot be compiled here, so these
// tests read its sources (the networkTests target has the same check on the
// helper: AddAuthParityTests).

// A source, by its path from the repository root.
func addAuthChallengeRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The body of the declaration that opens with `head`, to the first line that
// closes at `closing` (the declaration's own indent).
func addAuthChallengeBody(t *testing.T, source string, head string, closing string) string {
	t.Helper()
	start := strings.Index(source, head)
	if start < 0 {
		t.Fatalf("no %q", head)
	}
	body := source[start:]
	end := strings.Index(body, closing)
	if end < 0 {
		t.Fatalf("%q does not end", head)
	}
	return body[:end]
}

const (
	addAuthChallengeSheetPath   = "app/network/Main/Account/Settings/AddAuthSheet.swift"
	addAuthChallengeMethodsPath = "app/network/Main/Account/Settings/AddAuthSheetMethods.swift"
)

// The add sheet's Solana wallet asks with the helper's request, and builds no
// challenge request of its own.
func TestAddAuthSolanaWalletAsksForTheAddChallenge(t *testing.T) {
	sheet := addAuthChallengeRead(t, addAuthChallengeSheetPath)
	connect := addAuthChallengeBody(t, sheet, "private func connectWallet(", "\n    }\n")
	if !strings.Contains(connect, "try await api.authWalletChallenge(addAuthSolanaChallengeArgs())") {
		t.Error("the Solana wallet does not ask with addAuthSolanaChallengeArgs()")
	}
	if strings.Contains(sheet, "SdkAuthWalletChallengeArgs()") {
		t.Error("the add sheet builds a challenge request of its own")
	}
}

// The helper's request: Solana, with the sdk's add purpose.
func TestAddAuthSolanaChallengeArgsHaveTheAddPurpose(t *testing.T) {
	methods := addAuthChallengeRead(t, addAuthChallengeMethodsPath)
	body := addAuthChallengeBody(t, methods, "func addAuthSolanaChallengeArgs() -> SdkAuthWalletChallengeArgs {", "\n}\n")
	for _, line := range []string{
		"let args = SdkAuthWalletChallengeArgs()",
		"args.blockchain = \"solana\"",
		"args.purpose = SdkBittensorWalletPurposeAdd",
		"return args",
	} {
		if !strings.Contains(body, line) {
			t.Errorf("addAuthSolanaChallengeArgs lacks %q", line)
		}
	}
}

// The add sheet's Bittensor wallet runs the shared session under the add
// purpose, and its challenge goes through the sheet's (signed-in) api.
func TestAddAuthBittensorWalletAsksForTheAddChallenge(t *testing.T) {
	flow := addAuthChallengeRead(t, "app/network/Main/Account/Settings/AddAuthBittensorFlow.swift")
	for _, line := range []string{
		"await connector.choose(walletId: walletId, purpose: SdkBittensorWalletPurposeAdd)",
		"try await api.authWalletChallenge(args)",
	} {
		if !strings.Contains(flow, line) {
			t.Errorf("the Bittensor add flow lacks %q", line)
		}
	}
	sheet := addAuthChallengeRead(t, addAuthChallengeSheetPath)
	if !strings.Contains(sheet, "AddAuthBittensorFlow(api: api)") {
		t.Error("the Bittensor add flow does not use the sheet's api")
	}
}

// Signing in with a Solana wallet keeps the sign-in challenge: no purpose.
func TestSolanaSignInKeepsTheSignInChallenge(t *testing.T) {
	login := addAuthChallengeRead(t, "app/network/Authenticate/LoginInitial/LoginInitialViewModel.swift")
	prepare := addAuthChallengeBody(t, login, "func prepareSolanaChallenge(", "\n        }\n")
	if !strings.Contains(prepare, "let args = SdkAuthWalletChallengeArgs()") {
		t.Fatal("no sign-in challenge request")
	}
	if strings.Contains(prepare, ".purpose") {
		t.Error("the sign-in challenge request names a purpose")
	}
}
