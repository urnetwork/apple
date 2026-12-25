package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The sign-in screens ask the api nothing when they open (owner, 2026-12-07:
// "assume microsoft and x will be there on the next app release. we can't
// ping the api when the app opens"). The login screen and the add sign-in
// method sheet read the single sign-on providers from GET
// /auth/sign-in-methods as they appeared; the stack is now the sdk's default
// list of the providers the build runs (sdk SignInStack(nil, buildMethods)),
// which names Google, Apple, Microsoft and X once the sdk's default changes.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-sign-in-stack-no-api_test.go

func signInStackRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The code of a Swift source with its comments gone, every run of white space
// one space.
func signInStackCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "//") || strings.HasPrefix(trimmed, "*") || strings.HasPrefix(trimmed, "/*") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func signInStackRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(signInStackRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return signInStackCode(string(data))
}

// The app's Swift and its tests, by path from the repo root.
func signInStackSources(t *testing.T) map[string]string {
	t.Helper()
	root := signInStackRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if entry.Name() == "build" {
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		sources[filepath.ToSlash(rel)] = signInStackCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) < 100 {
		t.Fatalf("read %d Swift sources, expected the whole app", len(sources))
	}
	return sources
}

// Nothing in the app or its tests reads the sign-in methods from the api.
func TestNoSignInMethodsRequest(t *testing.T) {
	for rel, code := range signInStackSources(t) {
		for _, request := range []string{"getSignInMethods", "GetSignInMethodsCallback", "sign-in-methods", "refreshSsoProviders", "apiMethods"} {
			if strings.Contains(code, request) {
				t.Errorf("%s still asks the api for the sign-in methods (%s)", rel, request)
			}
		}
	}
}

// The stack is the sdk's default list of the build's providers, whole as the
// screens are made.
func TestSignInStackIsTheSdksWithoutTheApi(t *testing.T) {
	stack := signInStackRead(t, "app/network/Shared/SsoSignInStack.swift")
	if !strings.Contains(stack, "static func providers(buildProviders: [SsoProvider]) -> [SsoProvider] { guard let stack = SdkSignInStack(nil, stringList(buildProviders.map { $0.rawValue })) else {") {
		t.Error("SsoSignInStack.providers is not the sdk's SignInStack with no api list")
	}

	model := signInStackRead(t, "app/network/Authenticate/LoginInitial/LoginInitialViewModel.swift")
	if !strings.Contains(model, "let ssoProviders: [SsoProvider]") || !strings.Contains(model, "self.ssoProviders = SsoSignInStack.providers(buildProviders: buildSsoProviders)") {
		t.Error("the login screen's stack is not fixed when its view model is made")
	}
	sheet := signInStackRead(t, "app/network/Main/Account/Settings/AddAuthSheet.swift")
	if !strings.Contains(sheet, "private let ssoProviders: [SsoProvider] = SsoSignInStack.providers(buildProviders: SsoSignInStack.buildProviders)") {
		t.Error("the add sign-in method sheet's stack is not fixed when it is made")
	}
}

// When the screens open they start nothing: the login screen runs no task or
// appear action, the sheet's appear action only wires its wallet flow, and its
// task only sends the code an added email or phone still waits for.
func TestSignInScreensMakeNoRequestWhenTheyOpen(t *testing.T) {
	login := signInStackRead(t, "app/network/Authenticate/LoginInitial/LoginInitialView.swift")
	for _, start := range []string{".task {", ".task(id:", ".onAppear {", ".onAppear("} {
		if strings.Contains(login, start) {
			t.Errorf("the login screen runs %s when it opens", start)
		}
	}

	sheet := signInStackRead(t, "app/network/Main/Account/Settings/AddAuthSheet.swift")
	// the sheet's one task sends the code of an email or phone added before
	// whose code was never entered, and nothing for a sheet that opens without
	const firstCode = ".task { await verifyModel.sendFirstCode() }"
	if strings.Contains(sheet, ".task(id:") || strings.Count(sheet, ".task {") != 1 || !strings.Contains(sheet, firstCode) {
		t.Errorf("the add sign-in method sheet runs a task when it opens other than %q", firstCode)
	}
	verify := signInStackRead(t, "app/network/Main/Account/Settings/AddedSignInVerifyModel.swift")
	if !strings.Contains(verify, "func sendFirstCode() async { guard awaitingCode, !firstCodeRequested else { return } firstCodeRequested = true await send() }") {
		t.Error("the first code is sent without an email or phone that waits for one, or more than once")
	}
	if n := strings.Count(sheet, ".onAppear {"); n != 1 {
		t.Fatalf("the add sign-in method sheet has %d appear actions, expected its wallet flow's", n)
	}
	appear := sheet[strings.Index(sheet, ".onAppear {"):]
	appear = appear[:strings.Index(appear, "} }")+3]
	if !strings.HasPrefix(appear, ".onAppear { bittensorFlow.onAdded = {") || strings.Contains(appear, "api.") {
		t.Errorf("the add sign-in method sheet's appear action is %q, expected only its wallet flow's wiring", appear)
	}

	// the api service has no such call to make
	for _, rel := range []string{
		"app/network/Shared/Services/UrApiService/UrApiServiceProtocol.swift",
		"app/network/Shared/Services/UrApiService/UrApiService.swift",
		"app/network/Shared/Services/UrApiService/MockUrApiService.swift",
	} {
		if strings.Contains(signInStackRead(t, rel), "SignInMethods") {
			t.Errorf("%s still has a sign-in methods call", rel)
		}
	}
}
