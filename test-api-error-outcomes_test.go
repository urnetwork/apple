package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Apple reads an api call's failure only through the sdk's kind of its error,
// SdkApiErrorKindFor (owner 2026-12-14 and 2026-12-15, decisions 5 and 8: the
// api-error-outcomes port android, windows, linux and ur.io got on 12-15), and
// a failed call says so in the app's words instead of nothing or a spinner
// that never ends (support 10279/10280/10282, alert 239 with 10398/10426/10520).
//
// The root causes on main:
//   - Settings' sign-in methods drew "Loading sign-in methods..." while the
//     network user was nil. The user loads once, when the main screen starts;
//     a load that failed kept no state and nothing loaded again, so the
//     spinner never ended.
//   - Auth code's Create dropped a failed create (it only printed it): the
//     button did nothing.
//   - API keys flattened every failure to one "Try again" line, also for a
//     call the sdk never sent for want of the network credential, which fails
//     the same on every retry until the person signs in again.
//   - A seedphrase's generate and a sign-in method's remove kept the call's
//     own text (localizedDescription) in an error that no view showed; an
//     add showed the call's own text.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-api-error-outcomes_test.go

func apiOutcomesRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift source at rel (from the repo root), its comments blanked and every
// run of white space one space. String literals are kept.
func apiOutcomesCode(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(apiOutcomesRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	source := string(data)
	var code strings.Builder
	inLineComment := false
	blockDepth := 0
	inString := false
	for i := 0; i < len(source); i++ {
		c := source[i]
		switch {
		case inLineComment:
			if c == '\n' {
				inLineComment = false
				code.WriteByte(c)
			}
		case 0 < blockDepth:
			if c == '*' && i+1 < len(source) && source[i+1] == '/' {
				blockDepth--
				i++
			} else if c == '/' && i+1 < len(source) && source[i+1] == '*' {
				blockDepth++
				i++
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(source) {
				i++
				code.WriteByte(source[i])
			} else if c == '"' || c == '\n' {
				inString = false
			}
		case c == '/' && i+1 < len(source) && source[i+1] == '/':
			inLineComment = true
			i++
		case c == '/' && i+1 < len(source) && source[i+1] == '*':
			blockDepth++
			i++
		case c == '"':
			inString = true
			code.WriteByte(c)
		default:
			code.WriteByte(c)
		}
	}
	return strings.Join(strings.Fields(code.String()), " ")
}

func apiOutcomesRequire(t *testing.T, rel string, code string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, strings.Join(strings.Fields(want), " ")) {
			t.Errorf("%s has no %q", rel, want)
		}
	}
}

// The shared reading: the kind comes from the sdk's classifier, applied to the
// call's error as the sdk handed it over, and busy and sign in again have
// their shared lines.
func TestApiFailureIsTheSdksKindOfTheCallsError(t *testing.T) {
	const rel = "app/network/Shared/ApiFailure.swift"
	apiOutcomesRequire(t, rel, apiOutcomesCode(t, rel),
		`let kind = SdkApiErrorKindFor(err)`,
		`retryAfterMillis: SdkApiErrorRetryAfterMillisFor(err)`,
		`kind == SdkApiErrorKindOutcomeUnknown || kind == SdkApiErrorKindInProgress`,
		`return String(localized: "The service is busy right now. Try again in a moment.")`,
		`return String(localized: "Sign in again, then try once more.")`,
	)
}

// A failed load of the network user keeps its failure, and Settings says so
// with Try again on both platforms, and loads again when it appears; the
// spinner shows only while a load may still answer.
func TestSignInMethodsSayALoadFailedInsteadOfLoadingForever(t *testing.T) {
	const model = "app/network/Shared/ViewModels/NetworkUserViewModel.swift"
	modelCode := apiOutcomesCode(t, model)
	apiOutcomesRequire(t, model, modelCode,
		`@Published private(set) var loadFailure: ApiFailure?`,
		`self.loadFailure = Self.loadFailure(of: error)`,
		`return ApiFailure.of(error) ?? ApiFailure.failed`,
		`func loadIfNeeded() { guard networkUser == nil, !isFetchingNetworkUser else { return } initializeNetworkUser() }`,
	)
	if strings.Contains(modelCode, "NSLocalizedDescriptionKey: resultError.message") {
		t.Errorf("%s still makes the server's refusal an error's text", model)
	}
	for _, form := range []string{
		"app/network/Main/Account/Settings/SettingsForm-iOS.swift",
		"app/network/Main/Account/Settings/SettingsForm-macOS.swift",
	} {
		code := apiOutcomesCode(t, form)
		apiOutcomesRequire(t, form, code,
			`let loadFailure = networkUserViewModel.loadFailure, !networkUserViewModel.isFetchingNetworkUser {`,
			`Text(verbatim: NetworkUserViewModel.loadFailureText(loadFailure))`,
			`networkUserViewModel.loadIfNeeded() }) { Text("Try again") }`,
			`.onAppear { networkUserViewModel?.loadIfNeeded() }`,
		)
		// the spinner's branch comes after the failure's
		failure := strings.Index(code, "NetworkUserViewModel.loadFailureText(loadFailure)")
		loading := strings.Index(code, `Text("Loading sign-in methods...")`)
		if failure < 0 || loading < 0 || loading < failure {
			t.Errorf("%s does not show a failed load before the spinner", form)
		}
	}
}

// Create says why no auth code came, by the sdk's kind, instead of nothing.
func TestAuthCodeCreateSaysWhyNoCodeCame(t *testing.T) {
	const model = "app/network/Main/Account/Settings/AuthCodeCreate/AuthCodeCreateViewModel.swift"
	apiOutcomesRequire(t, model, apiOutcomesCode(t, model),
		`self.failureText = Self.failureText(ApiFailure.of(error) ?? ApiFailure.failed)`,
		`failed: String(localized: "We couldn't create an auth code. Try again.")`,
		`outcomeUnknown: String(localized: "We couldn't confirm the code was created. Create another: a code that isn't used expires on its own.")`,
	)
	const view = "app/network/Main/Account/Settings/AuthCodeCreate/AuthCodeCreate.swift"
	apiOutcomesRequire(t, view, apiOutcomesCode(t, view),
		`} else if viewModel.failureText != nil { viewModel.isFailurePresented = true }`,
		`isPresented: $viewModel.isFailurePresented, presenting: viewModel.failureText`,
		`Text(verbatim: failureText)`,
	)
}

// API keys keep the sdk's kind of each failed call and word the load, the
// create and the delete by it; a create says "Still working…" past about 10 s.
func TestApiKeysWordEachFailureByTheSdksKind(t *testing.T) {
	const store = "app/network/Main/Account/ApiKeys/ApiKeysStore.swift"
	storeCode := apiOutcomesCode(t, store)
	apiOutcomesRequire(t, store, storeCode,
		`ApiFailure.of(err).map { ApiKeysRequestFailed(kind: $0.kind) }`,
		`case naming(failed: Bool, failureKind: String = "")`,
		`createStep = .naming(failed: true, failureKind: failure.kind)`,
		`snapshot.loadFailureKind = failure.kind`,
		`failed: true, failureKind: failure.kind))`,
	)
	// each answer reads the call's error before anything else
	if n := strings.Count(storeCode, "if let failed = callFailed(err) { return .failure(failed) }"); n != 3 {
		t.Errorf("%s reads the call's kind in %d answers, want 3", store, n)
	}
	const presentation = "app/network/Main/Account/ApiKeys/ApiKeysPresentation.swift"
	apiOutcomesRequire(t, presentation, apiOutcomesCode(t, presentation),
		`static func create(kind: String) -> String { failure(kind).text( failed: create, outcomeUnknown: String(localized: "We couldn't confirm the API key was created. If a new key appears in the list, its secret can't be shown again: delete it and create another.") ) }`,
		`static func load(kind: String) -> String { failure(kind).text(failed: load) }`,
		`static func delete(kind: String) -> String { failure(kind).text(failed: delete) }`,
	)
	const view = "app/network/Main/Account/ApiKeys/ApiKeysView.swift"
	viewCode := apiOutcomesCode(t, view)
	apiOutcomesRequire(t, view, viewCode,
		`case .naming(let failed, let failureKind): nameForm(creating: false, failureText: failed ? ApiKeysFailure.create(kind: failureKind) : nil)`,
		`Text(verbatim: ApiKeysFailure.load(kind: snapshot.loadFailureKind))`,
		`if let deleteFailureText = row.deleteFailureText {`,
		`StillWorkingText(active: creating)`,
	)
	for _, flat := range []string{"Text(verbatim: ApiKeysFailure.create)", "Text(verbatim: ApiKeysFailure.load)", "Text(verbatim: ApiKeysFailure.delete)"} {
		if strings.Contains(viewCode, flat) {
			t.Errorf("%s still shows %s for every kind", view, flat)
		}
	}
}

// The seedphrase and the sign-in methods' changes word a failure by the sdk's
// kind (a refusal the server worded in its words), say it, and read the
// sign-in methods again when the outcome is unknown; never the call's text.
func TestSettingsChangesWordAFailureByTheSdksKind(t *testing.T) {
	const model = "app/network/Main/Account/Settings/SettingsViewModel.swift"
	modelCode := apiOutcomesCode(t, model)
	apiOutcomesRequire(t, model, modelCode,
		`self.seedphraseError = Self.generateSeedphraseFailureText(error) recheckNetworkUserIfUnsure(error)`,
		`self.seedphraseError = Self.regenerateSeedphraseFailureText(error) recheckNetworkUserIfUnsure(error)`,
		`self.removeAuthError = Self.removeAuthFailureText(error) recheckNetworkUserIfUnsure(error)`,
		`guard ApiFailure.of(error)?.outcomeUnknown == true else { return }`,
	)
	if m := regexp.MustCompile(`(seedphraseError|removeAuthError|addAuthError) = error\.localizedDescription`).FindString(modelCode); m != "" {
		t.Errorf("%s still keeps the call's own text: %s", model, m)
	}
	const view = "app/network/Main/Account/Settings/SettingsView.swift"
	viewCode := apiOutcomesCode(t, view)
	for _, shown := range []string{
		`.onChange(of: viewModel.seedphraseError) { newValue in if let newValue { snackbarManager.showSnackbar(message: newValue) viewModel.seedphraseError = nil } }`,
		`.onChange(of: viewModel.removeAuthError) { newValue in if let newValue { snackbarManager.showSnackbar(message: newValue) viewModel.removeAuthError = nil } }`,
	} {
		// once for iOS and once for macOS
		if n := strings.Count(viewCode, shown); n != 2 {
			t.Errorf("%s shows %q %d times, want 2", view, shown, n)
		}
	}
	const service = "app/network/Shared/Services/UrApiService/UrApiService.swift"
	if n := strings.Count(apiOutcomesCode(t, service), "continuation.resume(throwing: ApiRefusedError(message: errMsg))"); n != 3 {
		t.Errorf("%s throws %d typed refusals, want 3 (generate, regenerate, remove)", service, n)
	}
	const refusal = "app/network/Shared/SignInRefusal.swift"
	refusalCode := apiOutcomesCode(t, refusal)
	apiOutcomesRequire(t, refusal, refusalCode,
		`failed: String(localized: "We couldn't add the sign-in method. Try again."),`,
	)
	if strings.Contains(refusalCode, "guard error is SignInRefusedError else { return error.localizedDescription }") {
		t.Errorf("%s still shows a failed add's own text", refusal)
	}
	const flow = "app/network/Main/Account/Settings/AddAuthBittensorFlow.swift"
	if strings.Contains(apiOutcomesCode(t, flow), "return error.localizedDescription") {
		t.Errorf("%s still shows a failed add's own text", flow)
	}
}
