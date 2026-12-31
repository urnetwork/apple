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

// A code or a reset link whose send got no answer may be on its way: the
// screens say so rather than that it failed.
func TestASendNobodyCanConfirmSaysSo(t *testing.T) {
	const notice = "app/network/Authenticate/CreateNetworkVerify/VerifySendNotice.swift"
	apiOutcomesRequire(t, notice, apiOutcomesCode(t, notice),
		`static func callFailed(_ error: Error) -> VerifySendNotice { ApiFailure.of(error)?.outcomeUnknown == true ? .unconfirmed : .sendFailed }`,
		`case .unconfirmed: return String(localized: "We couldn't confirm the code was sent. Check your inbox before asking for another.")`,
		`case .unconfirmed: return String(localized: "We couldn't confirm the reset link was sent. Check your inbox before asking for another.")`,
		`return notice == .unconfirmed ? .success(notice) : .failure(err)`,
	)
	for _, model := range []string{
		"app/network/Authenticate/CreateNetworkVerify/CreateNetworkVerifyViewModel.swift",
		"app/network/Main/Account/Settings/AddedSignInVerifyModel.swift",
	} {
		apiOutcomesRequire(t, model, apiOutcomesCode(t, model),
			`err.map(VerifySendNotice.callFailed) ?? VerifySendNotice.decide(`,
		)
	}
}

// An email change is asked for through the sdk's calls that look up what a
// lost answer did, and the sheet says what they found.
func TestAnEmailChangeLooksUpALostAnswer(t *testing.T) {
	const service = "app/network/Shared/Services/UrApiService/UrApiService.swift"
	serviceCode := apiOutcomesCode(t, service)
	apiOutcomesRequire(t, service, serviceCode,
		`api.authEmailChangeAndRecheck(args, callback: callback)`,
		`api.authEmailChangeConfirmAndRecheck(args, newEmail: newEmail, callback: callback)`,
	)
	const model = "app/network/Main/Account/Settings/EmailChangeModel.swift"
	apiOutcomesRequire(t, model, apiOutcomesCode(t, model),
		`if change?.outcome == SdkRecheckOutcomeUnknown { mayWait = true errorMessage = String(localized: "We couldn't confirm the codes were sent. Check your inbox, and wait a moment before asking again: a new request makes the first codes stop working.") return }`,
		`if change?.outcome == SdkRecheckOutcomeUnknown { mayBeChanged = true errorMessage = Self.unconfirmedText return false }`,
		`String(localized: "We couldn't confirm the change yet. Wait a moment, then try again: a code that wasn't used still works.")`,
		`if change?.errorKind.isEmpty == false { errorMessage = String(localized: "Your email isn't changed yet. Try again: a code that wasn't used still works.") }`,
		`return ApiFailure(kind: kind ?? "").text(failed: genericText)`,
		`} else if !mayWait { return }`,
	)
}

// A request for codes or a confirmation without an answer may still run, and a new request for codes stops the first ones:
// both buttons wait, as on the other apps.
func TestAnEmailChangeWaitsAfterALostAnswer(t *testing.T) {
	const model = "app/network/Main/Account/Settings/EmailChangeModel.swift"
	code := apiOutcomesCode(t, model)
	apiOutcomesRequire(t, model, code,
		`var canSendCodes: Bool { !isBusy && !isHeld && `,
		`var canConfirm: Bool { !isBusy && !isHeld && `,
		`guard canSendCodes else { return }`,
		`guard outcome == SdkRecheckOutcomeUnknown else { return } let millis = max(Self.holdMillis, retryAfterMillis ?? 0) isHeld = true`,
	)
	if got := strings.Count(code, "holdIfUnknown(change?.outcome, retryAfterMillis: change?.retryAfterMillis)"); got != 2 {
		t.Errorf("%s waits after %d of its 2 requests", model, got)
	}
}

// A confirmation without an answer may have changed the email, and the server then says to the next one that no change
// waits. The sheet reads the account's email before it says that the change ended.
func TestAnEmailThatIsChangedIsNotCalledEnded(t *testing.T) {
	const model = "app/network/Main/Account/Settings/EmailChangeModel.swift"
	apiOutcomesRequire(t, model, apiOutcomesCode(t, model),
		`if error.code == SdkAuthEmailChangeErrorCodeNoChange, change?.errorKind.isEmpty == true, mayBeChanged { let email = try? await api.networkUser().emailSignIn()`,
		`guard let email else { errorMessage = Self.unconfirmedText return false } if email.caseInsensitiveCompare(newEmail) == .orderedSame { step = .done(email: email, otherSessionsSignedOut: false) return true } } if error.endsRequest() {`,
	)
}

// The wallet's code may have been sent and the wallet disconnected without an
// answer, and Claim now never shows the sdk's own text.
func TestEarningsSayAnUnknownOutcome(t *testing.T) {
	const wallet = "app/network/Main/Account/Earnings/WalletDisconnectSheet.swift"
	walletCode := apiOutcomesCode(t, wallet)
	apiOutcomesRequire(t, wallet, walletCode,
		`if failure.outcomeUnknown { step = .enterCode(sentTo: nil) canSendAgain = false`,
		`return Text("We couldn't confirm a code was sent. If one arrives, enter it. Otherwise, ask for a new one in a minute.")`,
		`if sentTo == nil { UrButton( text: "Send a new code",`,
		`enabled: model.canSendAgain && !model.isBusy,`,
		`String(localized: "We couldn't confirm the wallet was disconnected. Try again: the code still works if it wasn't used.")`,
	)
	if strings.Contains(walletCode, "err.localizedDescription") {
		t.Errorf("%s still reads a failed call's own text", wallet)
	}
	const claim = "app/network/Main/Account/Earnings/EarningsModels.swift"
	apiOutcomesRequire(t, claim, apiOutcomesCode(t, claim),
		`case SdkSnErrorCodeOutcomeUnknown, SdkSnErrorCodeInProgress: return String(localized: "We couldn't confirm the claim. Checking its status.")`,
		`default: return String(localized: "The claim couldn't be asked for. Try again later.")`,
	)
	const client = "app/network/Main/Account/Earnings/EarningsClient.swift"
	clientCode := apiOutcomesCode(t, client)
	apiOutcomesRequire(t, client, clientCode,
		`if let error = result.error { return .failed(SnClaimText.claimNowFailed(code: error.code)) }`,
	)
	for _, raw := range []string{`.failed("empty_result")`, `.failed("local_state_unavailable")`} {
		if strings.Contains(clientCode, raw) {
			t.Errorf("%s still hands out %s, which the sheet shows", client, raw)
		}
	}
}

// A disconnect whose answer was lost may have used the code. The sdk's call reads the wallet then, and where that can't tell
// and the next try finds no code waiting, the wallet is read before the sheet says that the code expired: a person whose
// wallet is gone isn't sent for a new code.
func TestAWalletsDisconnectLooksUpALostAnswer(t *testing.T) {
	const client = "app/network/Main/Account/Earnings/EarningsClient.swift"
	clientCode := apiOutcomesCode(t, client)
	apiOutcomesRequire(t, client, clientCode, `api.snWalletDisconnectAndRecheck(code, callback: callback)`)
	if strings.Contains(clientCode, "api.snWalletDisconnect(") {
		t.Errorf("%s disconnects without looking up a lost answer", client)
	}
	const wallet = "app/network/Main/Account/Earnings/WalletDisconnectSheet.swift"
	apiOutcomesRequire(t, wallet, apiOutcomesCode(t, wallet),
		`if disconnect?.outcome == SdkRecheckOutcomeDone { return .disconnected }`,
		`if disconnect?.outcome == SdkRecheckOutcomeUnknown { mayBeDisconnected = true errorMessage = Self.unconfirmedText return nil }`,
		`case SdkSnWalletDisconnectErrorCodeCodeExpired: if mayBeDisconnected { guard let read = try? await client.fetchWalletRead() else { errorMessage = Self.unconfirmedText return nil } if !read.disconnectable { return .disconnected }`,
	)
}

// A code whose sign-in got no answer may be used up. It goes from the field, as on the other apps, before its line is set:
// a change of the field takes the line away.
func TestACodeThatMayBeUsedLeavesTheField(t *testing.T) {
	const code = "app/network/Authenticate/LoginAuthCode/LoginAuthCodeViewModel.swift"
	apiOutcomesRequire(t, code, apiOutcomesCode(t, code),
		`if ApiFailure.of(error)?.outcomeUnknown == true { self.authCode = "" } self.loginFailed = true`,
	)
}

// A sign-in or a sign-up that may have gone through says how to go on, and one
// whose account is there never says that making it failed.
func TestSigningInSaysAnUnknownOutcome(t *testing.T) {
	const code = "app/network/Authenticate/LoginAuthCode/LoginAuthCodeViewModel.swift"
	apiOutcomesRequire(t, code, apiOutcomesCode(t, code),
		`signInErrorWords(for: error) ?? (ApiFailure.of(error)?.outcomeUnknown == true ? String(localized: "We couldn't confirm the sign-in. The code may have been used: get a new code and try again.") : nil)`,
	)
	const login = "app/network/Authenticate/LoginInitial/LoginInitialViewModel.swift"
	apiOutcomesRequire(t, login, apiOutcomesCode(t, login),
		`return String(localized: "We couldn't confirm the sign-in. Sign with your wallet again.")`,
		`error is WalletSignatureMismatchError else { return walletSignInUnconfirmedText(result) }`,
	)
	const view = "app/network/Authenticate/LoginInitial/LoginInitialView.swift"
	apiOutcomesRequire(t, view, apiOutcomesCode(t, view),
		`failureMessage: walletSignInUnconfirmedText(result))`,
		`failureMessage: bittensorSignInFailureText(result, walletId: proof.walletId)`,
	)
	const create = "app/network/Authenticate/CreateNetwork/CreateNetworkViewModel.swift"
	apiOutcomesRequire(t, create, apiOutcomesCode(t, create),
		`if ApiFailure.of(error)?.outcomeUnknown == true { return String(localized: "We couldn't confirm your account was created. Try again without changing anything: if it was created, you'll be signed in to it.") }`,
	)
	const instant = "app/network/Authenticate/CreateNetworkInstant/CreateNetworkInstantViewModel.swift"
	apiOutcomesRequire(t, instant, apiOutcomesCode(t, instant),
		`if ApiFailure.of(error)?.outcomeUnknown == true { errorMessage = String(localized: "We couldn't confirm your account was created. Try again now without changing anything: if it was created, its recovery phrase will be shown.")`,
	)
	const refusal = "app/network/Shared/SignInRefusal.swift"
	apiOutcomesRequire(t, refusal, apiOutcomesCode(t, refusal),
		`return triesAgain ? String(localized: "Your account was created, but this device couldn't finish signing in. Try again.") : String(localized: "Your account may already have been created. Sign in to continue.")`,
		`return String(localized: "We couldn't confirm this device was signed in. Try again.")`,
	)
	const content = "app/network/ContentView.swift"
	contentCode := apiOutcomesCode(t, content)
	apiOutcomesRequire(t, content, contentCode,
		`deviceSignInFailureText(error, newNetwork: login.newNetwork)`,
		`deviceSignInFailureText(error, newNetwork: limit.login.newNetwork, triesAgain: true)`,
	)
	if strings.Contains(contentCode, "There was an error creating your network") {
		t.Errorf("%s says that the network wasn't created after it was", content)
	}
}

// Every add of a sign-in method, a change of the network's name and a change
// of the caller's own leaderboard row word a failure by the sdk's kind. The
// root cause: an added wallet, email or phone, a new name and the leaderboard
// showed the call's own text ("Post ...: context deadline exceeded"), which
// says nothing of a change that may have been made; and an add whose line
// says to check the list left the list as it was read before.
func TestEveryAccountChangeWordsAFailureByTheSdksKind(t *testing.T) {
	const sheet = "app/network/Main/Account/Settings/AddAuthSheet.swift"
	sheetCode := apiOutcomesCode(t, sheet)
	apiOutcomesRequire(t, sheet, sheetCode,
		`private func addFailed(_ error: Error, generic: String) async { isAdding = false addError = addAuthFailureText(error, generic: generic) if ApiFailure.of(error)?.outcomeUnknown == true { _ = await networkUserViewModel?.refreshNetworkUser() } }`,
		`bittensorFlow.onUnsure = { _ = await networkUserViewModel?.refreshNetworkUser() }`,
		`addError = apiFailureText(error, failed: String(localized: "We couldn't add the sign-in method. Try again."))`,
	)
	// each goes to the network that asked for it (test-add-auth-network_test.go)
	adds, failures := strings.Count(sheetCode, "try await api.addAuth(args, askedBy: askedByNetworkId)"), strings.Count(sheetCode, "await addFailed(error, generic: ")
	if every := strings.Count(sheetCode, "api.addAuth("); every != adds {
		t.Errorf("%s adds a sign-in method in %d places, and in %d of them for the network that asked", sheet, every, adds)
	}
	if adds == 0 || failures != adds {
		t.Errorf("%s adds a sign-in method in %d places and ends %d of them through addFailed", sheet, adds, failures)
	}
	const flow = "app/network/Main/Account/Settings/AddAuthBittensorFlow.swift"
	apiOutcomesRequire(t, flow, apiOutcomesCode(t, flow),
		`if ApiFailure.of(error)?.outcomeUnknown == true { await onUnsure() }`,
	)
	const name = "app/network/Main/Account/Profile/ProfileViewModel.swift"
	nameCode := apiOutcomesCode(t, name)
	if n := strings.Count(nameCode, `self.networkNameError = apiFailureText(error, failed: sidecarText("something_went_wrong"))`); n != 2 {
		t.Errorf("%s words %d failed changes of the name by the sdk's kind, want 2 (change, claim)", name, n)
	}
	if n := strings.Count(nameCode, "continuation.resume(throwing: ApiRefusedError(message: errMsg))"); n != 2 {
		t.Errorf("%s throws %d typed refusals, want 2 (change, claim)", name, n)
	}
	const board = "app/network/Main/Leaderboard/PointsLeaderboardStore.swift"
	boardCode := apiOutcomesCode(t, board)
	apiOutcomesRequire(t, board, boardCode,
		`apiFailureText(error, failed: sidecarText("something_went_wrong"))`,
		`completion(pointsLeaderboardChangeFailureText(err))`,
		`completion(.failure(.message(pointsLeaderboardChangeFailureText(err))))`,
		`let error = vc.getErrorMessage().isEmpty ? "" : sidecarText("something_went_wrong")`,
	)
	own := regexp.MustCompile(`(addError = |networkNameError = |completion\(|\.message\()(err|error)\.localizedDescription|"[^"]*\\\(error\.localizedDescription\)"`)
	for rel, code := range map[string]string{sheet: sheetCode, name: nameCode, board: boardCode} {
		if m := own.FindString(code); m != "" {
			t.Errorf("%s still shows the call's own text: %s", rel, m)
		}
	}
}

// A signature on a Team's change whose answer was lost says to look before
// another one, as on android, windows and linux. It said "This shows what's
// saved" over a question that still showed the change asked for.
func TestATeamSignatureWithoutAnAnswerSaysToLook(t *testing.T) {
	const sheet = "app/network/Main/Sidecar/Team/TeamRoleChangeSheet.swift"
	apiOutcomesRequire(t, sheet, apiOutcomesCode(t, sheet),
		`case SdkSidecarTeamErrorUnknown: return sidecarText("connections_check")`,
	)
}
