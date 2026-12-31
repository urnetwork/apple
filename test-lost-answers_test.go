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

// What a person sees after a call whose answer is lost, or comes when its
// screen is gone. The production models run against a synthetic URnetworkSdk and
// a server that does what it is asked and loses the answer
// (tests/native/lost-answers). No Xcode runs.
// UR_LOST_ANSWERS_SOURCE_ROOT runs the same checks against another source tree.
// Run: GOWORK=off go test -count=1 test-lost-answers_test.go

func lostAnswersRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func lostAnswersCommand(t *testing.T, name string, args ...string) (string, error) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 300*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	return string(output), err
}

// Compiles the app's sources (in app/network) with the driver
// tests/native/lost-answers/<name>.swift and runs it.
func runLostAnswers(t *testing.T, name string, sources []string, options ...string) {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the lost answers' checks need the Apple toolchain")
	}
	root := lostAnswersRoot(t)
	fixtures := filepath.Join(root, "tests/native/lost-answers")
	if alternate := os.Getenv("UR_LOST_ANSWERS_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	temporary := t.TempDir()
	swiftc := func(args ...string) {
		t.Helper()
		args = append([]string{"-swift-version", "5", "-j", "2", "-num-threads", "2",
			"-module-cache-path", filepath.Join(temporary, "module-cache")}, args...)
		if output, err := lostAnswersCommand(t, "/usr/bin/swiftc", args...); err != nil {
			t.Fatalf("swiftc failed: %v\n%s", err, output)
		}
	}
	swiftc("-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(fixtures, "URnetworkSdk.swift"), "-o", filepath.Join(temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(temporary, name)
	args := append([]string{"-parse-as-library"}, options...)
	for _, source := range append([]string{
		"Shared/ApiFailure.swift",
		"Shared/Models/AuthLoginResult.swift",
		"Shared/Views/Components/UrTextField/ValidationState.swift",
	}, sources...) {
		args = append(args, filepath.Join(root, "app/network", source))
	}
	swiftc(append(args, filepath.Join(fixtures, "App.swift"), filepath.Join(fixtures, name+".swift"),
		"-I", temporary, "-L", temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", temporary, "-o", binary)...)
	if output, err := lostAnswersCommand(t, binary); err != nil || !strings.Contains(output, "lost answers: all right") {
		t.Errorf("%s: %v\n%s", name, err, output)
	}
}

var lostAnswersSignUp = []string{
	"Authenticate/CreateNetwork/CreateNetworkViewModel.swift",
	"Authenticate/CreateNetworkInstant/CreateNetworkInstantViewModel.swift",
}

// A sign-up whose answer is lost may have made the account. The sdk sends its
// request again for a few minutes, and only the same one, byte for byte
// (api_sign_up_resume.go), so Create network and Create instant account hold
// their form and send what they sent; a refusal that comes later is about the
// person's own new account, and leads to its sign-in. Create network said that
// the network name was taken then, and Create instant account made a second
// account and lost the first one's recovery phrase.
func TestASignUpWithoutAnAnswerLeadsToItsAccount(t *testing.T) {
	runLostAnswers(t, "sign-up", lostAnswersSignUp)
}

// The page is opened again while the sign-up waits, an instant one after a
// restart too: it shows what was sent and offers to finish it.
func TestAWaitingSignUpIsOfferedToFinish(t *testing.T) {
	runLostAnswers(t, "sign-up", lostAnswersSignUp, "-D", "WAITING")
}

// The Change email sheet closes while its request runs. Codes that are sent for
// a sheet that is gone end with it, a confirmation isn't cancelled while it
// runs, and an email that it changed is read again.
func TestAnEmailChangeOfAClosedSheetIsEndedOrTold(t *testing.T) {
	runLostAnswers(t, "email-change", []string{"Main/Account/Settings/EmailChangeModel.swift"})
}

// A request says that it still runs once it takes long, as on the other apps.
func TestAnEmailChangeSaysThatItStillWorks(t *testing.T) {
	const sheet = "app/network/Main/Account/Settings/EmailChangeSheet.swift"
	data, err := os.ReadFile(filepath.Join(lostAnswersRoot(t), sheet))
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Count(string(data), "StillWorkingText(active: model.isBusy)"); got != 2 {
		t.Errorf("%s says that it still works beside %d of its 2 requests", sheet, got)
	}
}

// The pages hold every field of the waiting sign-up, and go to the account's
// sign-in. While the sign-up is sent, a switch and a check box keep their look
// and take no press, which is the control's own rule.
func TestTheSignUpPagesHoldAWaitingSignUpsFields(t *testing.T) {
	const pages = "app/network/Authenticate"
	for name, wants := range map[string][]string{
		"../Shared/Views/Components/UrSwitchToggle.swift": {
			"if !isBusy { isPressed = true configuration.isOn.toggle() }",
			".toggleStyle(UrSwitchToggleStyle(takesLabel: takesLabel, isBusy: isBusy)) .disabled(!isEnabled)",
		},
		"../Main/Sidecar/Kit/KitMarks.swift": {
			"if !isBusy { configuration.isOn.toggle() }",
			".toggleStyle(KitCheckBoxStyle(takesLabel: takesLabel, isBusy: isBusy)) .disabled(!isEnabled)",
		},
		"CreateNetwork/CreateNetworkView.swift": {
			"userAuth: authLoginArgs.userAuth,",
			"!viewModel.isCreatingNetwork && !viewModel.detailsHeld }",
			"isEnabled: detailsEnabled, validationState: viewModel.networkNameValidationState",
			"isEnabled: !viewModel.isCreatingNetwork && !viewModel.passwordHeld",
			"isOn: $viewModel.termsAgreed, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingNetwork",
			"isOn: $viewModel.productUpdates, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingNetwork",
			`isEnabled: detailsEnabled, accessibilityIdentifier: "acceptance.create.referral"`,
			"enabled: viewModel.formIsValid && !viewModel.isCreatingNetwork && !viewModel.isHeld",
			"if case SignUpMayExistError.signsInWithPassword(let userAuth) = error { navigate(.password(userAuth)) }",
		},
		"CreateNetworkInstant/CreateNetworkInstantView.swift": {
			"!viewModel.isCreatingAccount && !viewModel.detailsHeld }",
			"isOn: $viewModel.termsAgreed, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingAccount",
			"isOn: $viewModel.productUpdates, isEnabled: !viewModel.detailsHeld, isBusy: viewModel.isCreatingAccount",
			`isEnabled: detailsEnabled, accessibilityIdentifier: "acceptance.instant.referral"`,
			"enabled: viewModel.formIsValid && !viewModel.isHeld",
		},
	} {
		data, err := os.ReadFile(filepath.Join(lostAnswersRoot(t), pages, name))
		if err != nil {
			t.Fatal(err)
		}
		code := strings.Join(strings.Fields(string(data)), " ")
		for _, want := range wants {
			if !strings.Contains(code, want) {
				t.Errorf("%s has no %q", name, want)
			}
		}
	}
}

// A new recovery phrase ends the one that the person wrote down as it is made,
// and it is shown once. Its answer went with the Settings page that asked, and
// so did the line that the old phrase may be dead; a second press made two
// phrases at once, of which nobody can tell which one counts.
func TestANewRecoveryPhraseOutlivesItsSettingsPage(t *testing.T) {
	runLostAnswers(t, "recovery-phrase", []string{
		"Main/Account/Settings/SeedphraseChange.swift",
		"Main/Account/Settings/SettingsViewModel.swift",
		"Main/Sidecar/Team/TeamInvitationHeld.swift",
		"Main/Sidecar/Team/TeamSecret.swift",
		"Shared/Utilities/SdkCallback.swift",
		"Shared/ViewModels/NetworkUserViewModel.swift",
	})
}

// The sign-in page shows a new recovery phrase whose network was signed out
// before the person had saved it, which is the only way back in by then: the
// change belonged to the signed-in screens and went with them. The main screens
// say whose it is, so that no other network is shown it, and the sign-in itself
// says so before them: one that failed at its client or its device, or ended
// before they showed, left its person on the sign-in page with the phrase of the
// network before.
func TestANewRecoveryPhraseOutlivesItsSignOut(t *testing.T) {
	for name, want := range map[string]string{
		"ContentView.swift": ".modifier(UnsavedSeedphraseSheet( isSignInPage: viewModel.contentViewPath == .authenticate && !isSwitchingNetwork ))",
		"Main/Account/Settings/UnsavedSeedphraseSheet.swift":               "get: { isSignInPage ? changes.onSignInPage : nil },",
		"iOS/Navigation/MainTabView.swift":                                 "NetworkUserViewModel(api: api, networkId: networkId?.idStr)",
		"mac0S/Navigation/MainNavigationSplitView.swift":                   "NetworkUserViewModel(api: api, networkId: networkId?.idStr)",
		"Shared/ViewModels/DeviceManager.swift":                            "SeedphraseChanges.shared.signedIn(byJwt: jwt) do { guard try acceptNetworkLogin({ try localState.setByJwt(jwt) }) else {",
		"Authenticate/CreateNetworkInstant/CreateNetworkInstantView.swift": "SeedphraseChanges.shared.signedIn(byJwt: jwt) accountResult = InstantAccountResult(",
	} {
		data, err := os.ReadFile(filepath.Join(lostAnswersRoot(t), "app/network", name))
		if err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(strings.Join(strings.Fields(string(data)), " "), want) {
			t.Errorf("%s has no %q", name, want)
		}
	}
}

// Settings on both platforms tells its model when it shows, and says before a
// new phrase is made that the saved one stops working: Regenerate asked what
// the first phrase asks, and said nothing of it.
func TestRegenerateSaysThatTheSavedPhraseStopsWorking(t *testing.T) {
	const view = "app/network/Main/Account/Settings/SettingsView.swift"
	data, err := os.ReadFile(filepath.Join(lostAnswersRoot(t), view))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{
		".onAppear { viewModel.setOnScreen(true) }",
		".onDisappear { viewModel.setOnScreen(false) }",
		`Text("Your recovery phrase can't be shown again, so a new one will be made and shown once. Any recovery phrase you saved before will stop working.")`,
	} {
		// once for iOS and once for macOS
		if got := strings.Count(string(data), want); got != 2 {
			t.Errorf("%s has %q %d times, want 2", view, want, got)
		}
	}
}

// A change of the product updates whose answer is lost may be in force. The
// row put its tick back and said that it couldn't save, on this app only: the
// sdk's controller, which the other apps use, reads the row again and shows
// what the server keeps.
func TestAPreferenceWithoutAnAnswerShowsWhatIsSaved(t *testing.T) {
	runLostAnswers(t, "preferences", []string{
		"Shared/Utilities/SdkCallback.swift",
		"Shared/ViewModels/AccountPreferencesViewModel.swift",
	})
}
