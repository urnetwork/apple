package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Delete account's warning about store subscriptions on Apple (owner
// 2026-12-08: "Restore re-links + warn on delete"). A subscription keeps
// billing after its account is deleted, so each Delete account opens the
// sdk's AccountDeletionViewController (sdk 49747186) on the api, and the
// deletion's confirmation opens once its check ended: Delete account waits
// meanwhile, saying it is checking; a failed check puts the general caution
// in the confirmation; and each subscription that will bill the network again
// gets a line with when it renews and whether deleting the account cancels it
// (the App Store's never), and a Cancel subscription button that opens the
// page the controller gives (a Stripe billing portal is made on tap). Apple
// confirmed the deletion without a word about a subscription.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-delete-account-warning_test.go

func deleteWarningFile(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network", rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func deleteWarningRead(t *testing.T, rel string) string {
	t.Helper()
	return deleteWarningCode(deleteWarningFile(t, rel))
}

// The Swift with its comment lines and trailing comments dropped, and its
// whitespace runs made one space, so prose can't satisfy a check.
func deleteWarningCode(source string) string {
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

// The text from `from` to the first `to` after it.
func deleteWarningSection(t *testing.T, where, code, from, to string) string {
	t.Helper()
	start := strings.Index(code, from)
	if start < 0 {
		t.Fatalf("%s no longer has %q", where, from)
	}
	end := strings.Index(code[start+len(from):], to)
	if end < 0 {
		t.Fatalf("%s: no %q after %q", where, to, from)
	}
	return code[start : start+len(from)+end+len(to)]
}

const deleteWarningSettings = "Main/Account/Settings/"

// The api service opens the sdk's controller; the mock opens none.
func TestDeleteAccountWarningOpensOnTheApi(t *testing.T) {
	protocol := deleteWarningRead(t, "Shared/Services/UrApiService/UrApiServiceProtocol.swift")
	if !strings.Contains(protocol, "func openAccountDeletionViewController() -> SdkAccountDeletionViewController?") {
		t.Error("UrApiServiceProtocol does not open the sdk's AccountDeletionViewController")
	}
	service := deleteWarningRead(t, "Shared/Services/UrApiService/UrApiService.swift")
	if !strings.Contains(service, "func openAccountDeletionViewController() -> SdkAccountDeletionViewController? { api?.openAccountDeletionViewController() }") {
		t.Error("UrApiService does not open the controller on the current api")
	}
	mock := deleteWarningRead(t, "Shared/Services/UrApiService/MockUrApiService.swift")
	if !strings.Contains(mock, "func openAccountDeletionViewController() -> SdkAccountDeletionViewController? { return nil }") {
		t.Error("MockUrApiService does not answer the opener")
	}
}

// The view model checks through the controller, waits for its check to end,
// and asks it for each cancel page.
func TestDeleteAccountWarningIsTheControllers(t *testing.T) {
	model := deleteWarningRead(t, deleteWarningSettings+"SettingsViewModel.swift")
	check := deleteWarningSection(t, "SettingsViewModel.swift", model, "func checkSubscriptionsBeforeDeletion() async -> Bool {", "func cancelPage(")
	for _, want := range []string{
		"closeAccountDeletion()",
		"guard let controller = api.openAccountDeletionViewController() else { deleteAccountWarning = DeleteAccountWarning(checking: false, checkFailed: true) return true }",
		"accountDeletionSub = controller.add(AccountDeletionChangeListener { [weak self] in",
		"self?.accountDeletionChanged()",
		"controller.start()",
		"guard deleteAccountWarning.checking else { return true }",
		"isCheckingDeleteAccountSubscriptions = true",
		"accountDeletionWaiting.append(continuation)",
	} {
		if !strings.Contains(check, want) {
			t.Errorf("checkSubscriptionsBeforeDeletion: missing %s", want)
		}
	}
	changed := deleteWarningSection(t, "SettingsViewModel.swift", model, "private func accountDeletionChanged() {", "private func endAccountDeletionWait(")
	for _, want := range []string{
		"deleteAccountWarning = DeleteAccountWarning.of(controller.getSnapshot())",
		"if !deleteAccountWarning.checking { endAccountDeletionWait(checked: true) }",
	} {
		if !strings.Contains(changed, want) {
			t.Errorf("accountDeletionChanged: missing %s", want)
		}
	}
	closeBody := deleteWarningSection(t, "SettingsViewModel.swift", model, "private func closeAccountDeletion() {", "deinit {")
	for _, want := range []string{"accountDeletionSub?.close()", "accountDeletionController?.close()", "endAccountDeletionWait(checked: false)"} {
		if !strings.Contains(closeBody, want) {
			t.Errorf("closeAccountDeletion: missing %s", want)
		}
	}
	page := deleteWarningSection(t, "SettingsViewModel.swift", model, "func cancelPage(_ store: String) async -> SubscriptionCancelPage {", "private func accountDeletionChanged() {")
	for _, want := range []string{
		"controller.cancelPage(store, callback: AccountDeletionCancelPageAnswer { url, errorId in",
		"continuation.resume(returning: SubscriptionCancelPage.of(url: url, errorId: errorId))",
	} {
		if !strings.Contains(page, want) {
			t.Errorf("cancelPage: missing %s", want)
		}
	}
	for _, own := range []string{"stripeCreateCustomerPortal", "getSubscriptionDetails"} {
		if strings.Contains(check+page, own) {
			t.Errorf("the warning makes its own request: %s", own)
		}
	}
}

// The snapshot as plain values, with this app's words for each store.
func TestDeleteAccountWarningIsTheSnapshot(t *testing.T) {
	model := deleteWarningRead(t, deleteWarningSettings+"SettingsViewModel.swift")
	for _, want := range []string{
		"for i in 0..<list.len() { guard let subscription = list.get(i) else { continue }",
		"store: subscription.store, periodEndTime: subscription.periodEndTime, deletionCancels: subscription.deletionCancels",
		"checking: snapshot.checking, checkFailed: snapshot.checkFailed, showWarning: snapshot.showWarning, subscriptions: subscriptions",
		`case SdkSubscriptionStoreApple: return String(localized: "Your App Store subscription renews on \(date).")`,
		`case SdkSubscriptionStoreGoogle: return String(localized: "Your Google Play subscription renews on \(date).")`,
		`default: return String(localized: "Your UR Pro subscription renews on \(date).")`,
		`deletionCancels ? String(localized: "Deleting your account cancels this subscription, and any time left on it is lost.") : String(localized: "Deleting your account doesn't cancel this subscription. Cancel it first, or it keeps charging you.")`,
		`if checkFailed { return [String(localized: "Couldn't check your subscriptions. Deleting your account doesn't cancel an App Store subscription, so if you have one, cancel it first.")] }`,
		"showWarning ? subscriptions : []",
	} {
		if !strings.Contains(model, want) {
			t.Errorf("DeleteAccountWarning: missing %s", want)
		}
	}
}

// The confirmation opens once the check ended, with the warning and a Cancel
// subscription for each subscription, on iOS and on macOS; Delete account
// waits meanwhile.
func TestDeleteAccountConfirmationDrawsTheWarning(t *testing.T) {
	view := deleteWarningRead(t, deleteWarningSettings+"SettingsView.swift")
	confirm := deleteWarningSection(t, "SettingsView.swift", view, "private func confirmDeleteAccount() {", "private var deleteAccountMessage: String {")
	if !strings.Contains(confirm, "async let isLatest = viewModel.checkSubscriptionsBeforeDeletion() await signInsLeft.read(sidecarHost.openedSource) if await isLatest { viewModel.isPresentedDeleteAccountConfirmation = true }") {
		t.Error("the confirmation does not wait for the subscriptions' check and the sign-ins at other companies")
	}
	if strings.Count(confirm, "viewModel.isPresentedDeleteAccountConfirmation = true") != 1 {
		t.Error("the confirmation opens apart from the subscriptions' check")
	}
	for _, want := range []string{
		"ForEach(viewModel.deleteAccountWarning.shownSubscriptions, id: \\.store) { subscription in Button(\"Cancel subscription\") { openCancelPage(subscription.store) } }",
		"} message: { if !deleteAccountMessage.isEmpty { Text(deleteAccountMessage) } }",
		"isCheckingDeleteAccountSubscriptions: viewModel.isCheckingDeleteAccountSubscriptions",
	} {
		if strings.Count(view, want) != 2 {
			t.Errorf("SettingsView.swift: not on iOS and macOS both: %s", want)
		}
	}
	message := deleteWarningSection(t, "SettingsView.swift", view, "private var deleteAccountMessage: String {", "private func openCancelPage(")
	if !strings.Contains(message, "var lines = viewModel.deleteAccountWarning.storageLines + viewModel.deleteAccountWarning.lines") {
		t.Error("the confirmation's message is not the warning's")
	}
	page := deleteWarningSection(t, "SettingsView.swift", view, "private func openCancelPage(_ store: String) {", "private func copyToPasteboard(")
	for _, want := range []string{
		"switch await viewModel.cancelPage(store) {",
		"case .opened(let url): openURL(url)",
		"case .failed(let line): snackbarManager.showSnackbar(message: line)",
	} {
		if !strings.Contains(page, want) {
			t.Errorf("openCancelPage: missing %s", want)
		}
	}
	for _, form := range []string{"SettingsForm-iOS.swift", "SettingsForm-macOS.swift"} {
		code := deleteWarningRead(t, deleteWarningSettings+form)
		for _, want := range []string{
			"let isCheckingDeleteAccountSubscriptions: Bool",
			"Text(\"Delete account\") } .disabled(isCheckingDeleteAccountSubscriptions)",
			"if isCheckingDeleteAccountSubscriptions {",
			"Text(\"Checking your subscriptions…\")",
		} {
			if !strings.Contains(code, want) {
				t.Errorf("%s: Delete account does not wait for the check: %s", form, want)
			}
		}
	}
}

// The words are the store's, in the generated catalog.
func TestDeleteAccountWarningStringsAreInTheCatalog(t *testing.T) {
	catalog := deleteWarningFile(t, "Shared/Resources/Localizable.xcstrings")
	for _, key := range []string{
		"Checking your subscriptions…",
		"Couldn't check your subscriptions. Deleting your account doesn't cancel an App Store subscription, so if you have one, cancel it first.",
		"Your App Store subscription renews on %@.",
		"Your Google Play subscription renews on %@.",
		"Your UR Pro subscription renews on %@.",
		"Deleting your account doesn't cancel this subscription. Cancel it first, or it keeps charging you.",
		"Deleting your account cancels this subscription, and any time left on it is lost.",
		"Cancel subscription",
		"Couldn't open the subscription portal. Please try again.",
	} {
		if !strings.Contains(catalog, "\n    \""+key+"\" : {") {
			t.Errorf("Localizable.xcstrings has no %q", key)
		}
	}
}
