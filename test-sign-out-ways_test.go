package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"slices"
	"strings"
	"testing"
)

// Every way a person has out of this device's sign-in asks first what goes with
// the device: work that is saved nowhere else, and on the free plan the
// network's storage. So the app's own logout runs from the window's one
// sign-out alone, which asks (SidecarSignOut), and no page revokes this app's
// own session or signs the sidecar out by itself.
//
// The Swift can't run here, so these read it, comment lines dropped.
// Run: GOWORK=off go test -count=1 test-sign-out-ways_test.go

func signOutWaysSources(t *testing.T) map[string]string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	root := filepath.Join(filepath.Dir(source), "app/network")
	files := map[string]string{}
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || filepath.Ext(path) != ".swift" {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		lines := []string{}
		for line := range strings.Lines(string(data)) {
			trimmed := strings.TrimSpace(line)
			if !strings.HasPrefix(trimmed, "//") && !strings.HasPrefix(trimmed, "*") && !strings.HasPrefix(trimmed, "/*") {
				lines = append(lines, trimmed)
			}
		}
		rel, err := filepath.Rel(root, path)
		code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
		// what a function is named is no call of it
		files[filepath.ToSlash(rel)] = strings.ReplaceAll(code, "func logout(", "func ")
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(files) < 100 {
		t.Fatalf("read %d Swift files, so this looked at too few", len(files))
	}
	return files
}

// signOutWaysCalls is how often each file matches, by its path.
func signOutWaysCalls(files map[string]string, pattern string) map[string]int {
	calls := map[string]int{}
	for path, code := range files {
		if n := len(regexp.MustCompile(pattern).FindAllString(code, -1)); n != 0 {
			calls[path] = n
		}
	}
	return calls
}

func TestOnlyTheOneSignOutEndsTheSignIn(t *testing.T) {
	files := signOutWaysSources(t)
	for _, check := range []struct {
		what    string
		pattern string
		calls   map[string]int
	}{
		{"the app's own logout", `\blogout\((finished: finished)?\)`, map[string]int{
			// the person's, after the question
			"ContentView.swift": 1,
			"NetworkApp.swift":  1, // the menu of the Mac
			// nobody calls it: GuestAccountConversionTests holds that
			"Main/Account/GuestAccount.swift": 1,
			// what the window or the menu above gave them
			"Shared/ViewModels/ConnectViewModel.swift": 1,
			"Shared/Views/AccountMenu.swift":           1,
			// the server's: the person is out already, and all of it stays for their next sign-in
			"Shared/ViewModels/DeviceManager.swift": 1,
			// their account or Team is deleted, which they confirmed on a page of its own
			"Shared/Extensions/DeletedNetwork.swift": 1,
			// they left their Team, which they confirmed on a page of its own (TestATeamThatWasLeftEndsItsOwnSignInAlone)
			"Shared/Extensions/LeftTeam.swift": 1,
		}},
		{"the end of one session at the server", `\.revokeSession\(`, map[string]int{"Main/Account/Sessions/SessionsStore.swift": 1}},
		{"the sidecar's sign-out", `\.(signOut|deleteStorageAndSignOut|leaveStorageAndSignOut|signOutAndLeave)\(version\)`, map[string]int{
			"Main/Sidecar/SignOut/SidecarSignOut.swift": 4,
		}},
		{"the question", `\bsignOut\.begin\(?`, map[string]int{
			"ContentView.swift": 2, "NetworkApp.swift": 1,
			// Sign out on the page of a removed device that still keeps its storage
			"Main/Sidecar/Shell/SidecarScreen.swift": 1,
		}},
	} {
		found := signOutWaysCalls(files, check.pattern)
		for path, n := range found {
			if check.calls[path] != n {
				t.Errorf("%s: %s calls it %d times, want %d", check.what, path, n, check.calls[path])
			}
		}
		for path := range check.calls {
			if found[path] == 0 {
				t.Errorf("%s: %s doesn't call it any more", check.what, path)
			}
		}
	}
}

func TestEachWayOutOfTheWindowIsNamed(t *testing.T) {
	files := signOutWaysSources(t)
	window := files["ContentView.swift"]
	// The one exception, on purpose: "Sign in" on a page that needs a newer sign-in asks nothing. The device stays in
	// its network and nothing is taken away, while the question's yes would take the device out and could delete the
	// storage. If another person signs in then, the first one's storage is left here, and Storage lists it without a name.
	_, ways, found := strings.Cut(window, "switch way {")
	ways, _, _ = strings.Cut(ways, "} }")
	want := "case .signOut: sidecarHost.signOut.begin { signOutOfApp(started: started, finished: finished) } " +
		"case .switching: sidecarHost.signOut.begin( onlyIfLost: true, signedOut: { signOutOfApp(started: started, finished: finished) }, stays: stays ) " +
		"case .signInAgain: signOutOfApp(started: started, finished: finished)"
	if !found || strings.TrimSpace(ways) != want {
		t.Errorf("the ways out are\n%s\nwant\n%s", ways, want)
	}
	if n := strings.Count(window, "signOutOfApp(started: started"); n != 3 {
		t.Errorf("the window signs the app out at %d places, want the 3 ways", n)
	}
	named := []string{}
	for _, call := range regexp.MustCompile(`[^.\w]signOut\((\.\w+)`).FindAllStringSubmatch(window, -1) {
		named = append(named, call[1])
	}
	slices.Sort(named)
	if want := []string{".signInAgain", ".signOut", ".signOut", ".switching"}; !slices.Equal(named, want) {
		t.Errorf("the window's ways out are %q, want %q", named, want)
	}
	// the Mac's menu asks too
	if !strings.Contains(files["NetworkApp.swift"], "sidecarShell.host.signOut.begin { Task {") {
		t.Error("the Mac's menu signs out without the question")
	}
}

// This app's own row among the sessions is Account's Sign out.
func TestTheSessionsPageSignsThisAppOutAsAccountDoes(t *testing.T) {
	files := signOutWaysSources(t)
	for path, want := range map[string][]string{
		"Main/Account/Sessions/SessionsStore.swift": {"case .signOut(_, _, _, true, _): signOutHere() return case .signOut(let sessionId, _, _, _, _): controller.revokeSession(sessionId)"},
		"Main/Account/Sessions/SessionsView.swift": {
			"if row.isCurrent, sidecarHost.asksAtSignOut { signOutHere?(isKeyWarned: false) } else { store.requestSignOut(sessionId: row.id) }",
			"store.confirm(confirmation) { signOutHere?(isKeyWarned: keyNeedsBackup) }",
		},
		"ContentView.swift": {".environment(\\.signOutHere, SignOutHereAction { signOut(.signOut, isKeyWarned: $0) })"},
	} {
		for _, code := range want {
			if !strings.Contains(files[path], code) {
				t.Errorf("%s hasn't %q", path, code)
			}
		}
	}
}

// What this device keeps of a deleted network goes before the sign-in it is read from, and by the id the server answered:
// the network signed in to may be a Team, which stays when a member deletes their own account.
func TestADeletedNetworkIsErasedBeforeItsSignOut(t *testing.T) {
	files := signOutWaysSources(t)
	leave := files["Shared/Extensions/DeletedNetwork.swift"]
	at := -1
	for _, step := range []string{
		"if signIn.isOf(id) { BittensorLocalKeyStore.queue.async {",
		"guard let device = signIn.device, self.device === device else { return }",
		"host.eraseDeletedNetwork(id) {",
		"guard let self, let device, self.device === device else { return } self.logout()",
	} {
		next := strings.Index(leave, step)
		if next <= at {
			t.Errorf("%q isn't there, or not after the step before it", step)
		}
		at = next
	}
	settings := files["Main/Account/Settings/SettingsView.swift"]
	// the sign-ins at other companies end first, which takes a while: the account that goes is the one of the yes
	if !strings.Contains(settings, "let signIn = deviceManager.deletingSignIn isEndingSignIns = true Task { let mayDelete = await signInsLeft.end(anyway: anyway) isEndingSignIns = false guard mayDelete else { viewModel.isPresentedDeleteAccountConfirmation = true return } guard signIn.isStill(deviceManager.deletingSignIn) else { return } handleResult(await viewModel.deleteAccount(), signIn) }") {
		t.Error("the account is deleted without its sign-ins ended, or in another sign-in than the one it was confirmed in")
	}
	if n := strings.Count(settings, "viewModel.deleteAccount()"); n != 1 {
		t.Errorf("the account is deleted in %d places, want the one that looks at the sign-in", n)
	}
	for button, want := range map[string]int{
		`Button("Delete account", role: .destructive) { deleteAccount() } .disabled(!signInsLeft.shown.canDelete)`: 2,
		"if signInsLeft.shown.canDeleteAnyway { Button(role: .destructive) { deleteAccount(anyway: true) }":        2,
	} {
		if n := strings.Count(settings, button); n != want {
			t.Errorf("%d of the %d forms have %s", n, want, button)
		}
	}
	if !strings.Contains(settings, "case .success(let networkId): deviceManager.leaveDeletedNetwork(id: networkId, signIn, on: sidecarHost)") {
		t.Error("the deleted account isn't left by the network the server named")
	}
	team := files["Main/Sidecar/Team/TeamDeletionSheet.swift"]
	if !strings.Contains(team, "let signIn = deviceManager.deletingSignIn controller?.confirm(deletion) { networkId in DispatchQueue.main.async { guard signIn.isOf(networkId) else { return } deviceManager.leaveDeletedNetwork(id: networkId, signIn, on: host)") {
		t.Error("the deleted Team isn't left in the sign-in it was confirmed in")
	}
	// and one that was deleted elsewhere is asked about where the app is signed out
	if !strings.Contains(files["ContentView.swift"], "DeletedNetworkFirst { LoginNavigationView(") {
		t.Error("the sign-in screen doesn't make way for the page of a deleted network")
	}
}

// Who leaves a Team has lost it at the server, and is asked before that on a page that says what ends and what stays. Then
// the sign-in it was confirmed in ends, no other one, and this device erases nothing: the Team is still there.
func TestATeamThatWasLeftEndsItsOwnSignInAlone(t *testing.T) {
	files := signOutWaysSources(t)
	left := files["Shared/Extensions/LeftTeam.swift"]
	if !strings.Contains(left, "guard signIn.isOf(id), let device = signIn.device, self.device === device else { return false } return logout()") {
		t.Error("the sign-in that ends isn't held to the Team that was left and to the sign-in it was confirmed in")
	}
	for _, erases := range []string{"forgetNetwork", "eraseDeletedNetwork", "forget()", "withdraw()", "removeItem"} {
		if strings.Contains(left, erases) {
			t.Errorf("leaving a Team erases something here: %s", erases)
		}
	}
	if calls := signOutWaysCalls(files, `\.endSignIn\(ofLeftTeam:`); len(calls) != 1 || calls["Main/Sidecar/Team/TeamLeaveSheet.swift"] != 1 {
		t.Errorf("the sign-in of a left Team is ended by %v, want the leaving page alone", calls)
	}
	sheet := files["Main/Sidecar/Team/TeamLeaveSheet.swift"]
	if !strings.Contains(sheet, "let signIn = deviceManager.deletingSignIn") ||
		!strings.Contains(sheet, "controller?.confirm(screen) { networkId in DispatchQueue.main.async { guard deviceManager.endSignIn(ofLeftTeam: networkId, signIn) else { return }") {
		t.Error("the sign-in ends before the server has answered that the person left")
	}
	// the sdk's controller says it once, after the server's yes
	if !strings.Contains(files["Main/Sidecar/Team/TeamLeaveController.swift"], "leaving.confirm(screen.id, listener: TeamLeft(left))") {
		t.Error("the page confirms something else than what it showed")
	}
}
