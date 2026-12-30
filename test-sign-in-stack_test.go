package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The single sign-on buttons follow the server (owner, 2026-12-25: "Yes, all
// apps follow the server"), through one sdk view controller
// (SignInMethodsViewController), which has every rule and its tests. The apps
// only draw it: the buttons are there at once, none moves while the screen
// shows, and one that is switched off is greyed where it stands and says what
// to do. Only the login screen opens the controller, so an app that is signed
// in asks the api nothing for it (owner, 2026-12-07: "we can't ping the api
// when the app opens"). The add sign-in method sheet offers every service the
// build runs, and the server refuses one that is off with words the sheet
// shows.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-sign-in-stack_test.go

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

const signInStackModel = "app/network/Shared/ViewModels/SsoSignInMethodsModel.swift"

// Opening the controller, by Swift's name for the call or by the binding's. A
// team's openSign, which asks for a signature, is another call.
var signInStackOpen = regexp.MustCompile(`openSign(\(\s*inMethodsViewController:|InMethodsViewController\()`)

// The controller is the only way to the server's list, one file opens it, and
// only the login screen shows that model.
func TestOnlyTheLoginScreenAsksForTheMethods(t *testing.T) {
	const loginScreen = "app/network/Authenticate/LoginInitial/LoginInitialView.swift"
	for code, want := range map[string]bool{
		"space?.openSign(inMethodsViewController: list)": true, "space?.openSignInMethodsViewController(list)": true,
		"rules.openSign(change.id)": false,
	} {
		if signInStackOpen.MatchString(code) != want {
			t.Fatalf("%q opens the controller: want %t", code, want)
		}
	}
	if !signInStackOpen.MatchString(signInStackRead(t, signInStackModel)) {
		t.Errorf("%s no longer opens the controller by a name this looks for", signInStackModel)
	}
	for rel, code := range signInStackSources(t) {
		for _, request := range []string{"getSignInMethods", "GetSignInMethodsCallback", "sign-in-methods"} {
			if strings.Contains(code, request) {
				t.Errorf("%s asks the api for the sign-in methods itself (%s)", rel, request)
			}
		}
		if rel != signInStackModel && signInStackOpen.MatchString(code) {
			t.Errorf("%s opens the sdk's sign-in methods controller itself", rel)
		}
		if strings.HasPrefix(rel, "app/networkTests/") || rel == signInStackModel {
			continue
		}
		if want := rel == loginScreen; strings.Contains(code, "SsoSignInMethodsModel()") != want {
			t.Errorf("%s: the model that asks is made there: %t, want %t", rel, !want, want)
		}
	}
}

// The model draws the snapshot before it asks, and keeps no rule: a row is the
// sdk's, and without a network space the buttons are the build's.
func TestSignInMethodsModelDrawsTheSdksRows(t *testing.T) {
	model := signInStackRead(t, signInStackModel)
	for _, want := range []string{
		"self.rows = SsoSignInStack.providers(buildProviders: buildProviders).map { SsoSignInRow(provider: $0, off: false) }",
		"update(generation: generation) controller.start() }",
		"guard generation == self.generation, let list = controller?.getSnapshot()?.rows else {",
		"rows.append(SsoSignInRow(provider: provider, off: row.off))",
	} {
		if !strings.Contains(model, want) {
			t.Errorf("SsoSignInMethodsModel is not %s", want)
		}
	}
	stack := signInStackRead(t, "app/network/Shared/SsoSignInStack.swift")
	if !strings.Contains(stack, "static func providers(buildProviders: [SsoProvider]) -> [SsoProvider] { guard let stack = SdkSignInStack(nil, stringList(buildProviders.map { $0.rawValue })) else {") {
		t.Error("SsoSignInStack.providers is not the sdk's SignInStack with no api list")
	}
}

// The login screen asks when it shows and lets go when it is gone. A service
// that is off keeps its place, starts no sign-in, and says what to do.
func TestLoginScreenDrawsAServiceThatIsOff(t *testing.T) {
	login := signInStackRead(t, "app/network/Authenticate/LoginInitial/LoginInitialView.swift")
	for _, want := range []string{
		".onAppear { ssoMethods.show(networkSpace: deviceManager.networkSpace) }",
		".onReceive(deviceManager.$networkSpace) { networkSpace in ssoMethods.show(networkSpace: networkSpace) }",
		".onDisappear { ssoMethods.close() }",
		"ssoRows: ssoMethods.rows, explainSsoOff: { provider in viewModel.setLoginErrorMessage(provider.signInOffText) },",
		"ForEach(ssoRows) { row in if row.off { SsoSignInButton(provider: row.provider, enabled: !isLoginActionInFlight, isOff: true) { explainSsoOff(row.provider) } } else { ssoButton(row.provider) } }",
	} {
		if !strings.Contains(login, want) {
			t.Errorf("the login screen is not %s", want)
		}
	}
	// nothing else runs as the page opens
	if strings.Contains(login, ".task {") || strings.Contains(login, ".task(id:") || strings.Count(login, ".onAppear") != 1 {
		t.Error("the login screen runs something else when it opens")
	}

	button := signInStackRead(t, "app/network/Authenticate/SsoSignInButton.swift")
	if !strings.Contains(button, ".opacity((enabled && !isOff) || isProcessing ? 1 : KitColor.disabledOpacity) .disabled(!enabled || isProcessing)") {
		t.Error("a button that is off is not greyed, or takes no tap")
	}
}

// The add sheet's stack is fixed when it is made, and the sheet asks the api
// nothing as it opens: its appear action only wires its wallet flow.
func TestAddSheetMakesNoRequestWhenItOpens(t *testing.T) {
	sheet := signInStackRead(t, "app/network/Main/Account/Settings/AddAuthSheet.swift")
	if !strings.Contains(sheet, "private let ssoProviders: [SsoProvider] = SsoSignInStack.providers(buildProviders: SsoSignInStack.buildProviders)") {
		t.Error("the add sign-in method sheet's stack is not fixed when it is made")
	}
	if n := strings.Count(sheet, ".onAppear {"); n != 1 {
		t.Fatalf("the add sign-in method sheet has %d appear actions, expected its wallet flow's", n)
	}
	appear := sheet[strings.Index(sheet, ".onAppear {"):]
	appear = appear[:strings.Index(appear, "} }")+3]
	if !strings.HasPrefix(appear, ".onAppear { bittensorFlow.onAdded = {") || strings.Contains(appear, "api.") {
		t.Errorf("the add sign-in method sheet's appear action is %q, expected only its wallet flow's wiring", appear)
	}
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
}
