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

// The network's referral program is the sdk's ReferralCodeViewController
// (owner, 2026-12-08: "Fix now, through the SDK"), opened app-wide on the
// signed-in device; the screens draw its snapshot and call its actions.
//   - Refer and earn's stats card drew "0" and "0/20" while the referral read
//     was out and after it failed (audit item 18), as did the gold panel's
//     progress line. They draw the sdk's load state.
//   - A failed referral network lookup read as "no referral network", which
//     offered Add referral code (item 20). The card draws the sdk's four
//     states, the failure with Try again among them.
//   - The update sheet enabled Update at 6 or more untrimmed characters, sent
//     them untrimmed, and worded every refusal as an invalid code. The sdk
//     normalizes, gates (SdkReferralCodeComplete) and answers with an outcome
//     kind, which the sheet words.
//   - The app's own poll (every 60 s), its load state and its default terms
//     are gone; the sdk's are the ones every app draws.
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-sdk-state_test.go

func referralStateRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift with its comments blanked (string literals kept), every run of
// white space one space.
func referralStateCode(source string) string {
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
		default:
			if strings.HasPrefix(source[i:], "//") {
				inLineComment = true
				i++
			} else if strings.HasPrefix(source[i:], "/*") {
				blockDepth = 1
				i++
			} else {
				if c == '"' {
					inString = true
				}
				code.WriteByte(c)
			}
		}
	}
	return strings.Join(strings.Fields(code.String()), " ")
}

func referralStateRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(referralStateRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return referralStateCode(string(data))
}

// The code from `from` through the next `to`, or the test fails.
func referralStateBetween(t *testing.T, code, from, to, what string) string {
	t.Helper()
	at := strings.Index(code, from)
	if at < 0 {
		t.Fatalf("%s has no %q; update this test", what, from)
	}
	rest := code[at:]
	end := strings.Index(rest[len(from):], to)
	if end < 0 {
		t.Fatalf("cannot find the end of %q in %s", from, what)
	}
	return rest[:len(from)+end]
}

func referralStateRequire(t *testing.T, code, what string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, want) {
			t.Errorf("%s has no %q", what, want)
		}
	}
}

const (
	referralStateModel = "app/network/Shared/Views/ReferralShareLink/ReferralShareLinkViewModel.swift"
	referralStateView  = "app/network/Main/Account/Referrals/ReferralsView.swift"
)

// One sdk controller, opened and closed on the signed-in device, polls while
// the app is active; the app keeps only its celebrations, fed from read counts.
func TestReferralProgramIsTheSdkController(t *testing.T) {
	code := referralStateRead(t, referralStateModel)
	referralStateRequire(t, code, referralStateModel,
		"init(device: SdkDeviceRemote) {",
		"let viewController = device.openReferralCodeViewController()",
		"device.close(viewController)",
		"snapshotSub = viewController?.add(ReferralSnapshotChangeListener {",
		"if active { viewController?.start() } else { viewController?.stop() }",
		"func retry() { viewController?.retry() }",
		"func refreshReferralNetwork() { viewController?.refreshReferralNetwork() }",
		"viewController?.updateReferralNetwork(code, callback: Self.outcomeCallback(onOutcome)) ?? false",
		"viewController?.unlinkReferralNetwork(Self.outcomeCallback(onOutcome)) ?? false",
		"if snapshot.loadState == SdkReferralLoadLoaded { maybeCelebrate(code: code, count: total) }",
	)
	// the app's own poll and its load state
	for _, own := range []string{"Timer.scheduledTimer", "pollingInterval", "isLoading", "loadFailed", "referralsCounted"} {
		if strings.Contains(code, own) {
			t.Errorf("%s keeps its own poll or load state (%s)", referralStateModel, own)
		}
	}
	for _, rel := range []string{
		"app/network/iOS/Navigation/MainTabView.swift",
		"app/network/mac0S/Navigation/MainNavigationSplitView.swift",
	} {
		referralStateRequire(t, referralStateRead(t, rel), rel,
			"ReferralLinkViewModel(device: device)",
			"referralLoad: referralLinkViewModel.load,",
			"retryReferralCode: { referralLinkViewModel.retry() }",
		)
	}
}

// No screen or service calls the referral api itself: the reads, the lookup,
// the link and the unlink are the sdk controller's.
func TestReferralApiCallsAreTheSdks(t *testing.T) {
	own := regexp.MustCompile(`\b(getNetworkReferralCode|getReferralNetwork|setNetworkReferral)\b|\bapi\??\.unlinkReferralNetwork\(|func unlinkReferralNetwork\(\) async`)
	root := filepath.Join(referralStateRoot(t), "app/network")
	checked := 0
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		checked += 1
		if match := own.FindString(referralStateCode(string(data))); match != "" {
			rel, _ := filepath.Rel(referralStateRoot(t), path)
			t.Errorf("%s calls the referral api itself: %s", rel, match)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if checked < 100 {
		t.Fatalf("read only %d Swift files under app/network", checked)
	}
}

// Item 18: the count and its "joined/cap" wait for the sdk's read, as a
// spinner, or as the failure with Try again; never 0 or 0/20.
func TestReferralStatsCardDrawsTheSdkLoad(t *testing.T) {
	code := referralStateRead(t, referralStateView)
	card := referralStateBetween(t, code, "private var statsCard: some View {", "Divider()", referralStateView)
	referralStateRequire(t, card, referralStateView+" statsCard",
		`if referralLinkViewModel.load == .loaded { Text(verbatim: "\(referralLinkViewModel.totalReferrals)/\(referralLinkViewModel.terms.maxReferrals)")`,
		"switch referralLinkViewModel.load {",
		`case .loaded: Text(verbatim: "\(referralLinkViewModel.totalReferrals)")`,
		"case .loading: HStack { KitSpinner() Spacer() }",
		"case .failed: SectionLoadFailedView(retry: { referralLinkViewModel.retry() }) }",
	)
	// the root cause: the count drawn with no regard to the read
	if strings.Contains(card, "let totalReferrals = referralLinkViewModel.totalReferrals") {
		t.Errorf("%s statsCard draws the count whatever the read did", referralStateView)
	}
	if n := strings.Count(card, "totalReferrals"); n != 2 {
		t.Errorf("%s statsCard reads the count %d times, want the 2 drawn once it is read", referralStateView, n)
	}
}

// The gold panel on the same screen (and the introduction's refer page) drew
// "0 / 20" and "No friends yet" for a count that was not read.
func TestReferralGoldPanelDrawsTheSdkLoad(t *testing.T) {
	const rel = "app/network/Shared/Views/Introduction/ReferralGoldPanel.swift"
	code := referralStateRead(t, rel)
	referralStateRequire(t, code, rel,
		"let load: SectionLoad",
		"switch load { case .loaded:",
		"case .loading: KitSpinner(color: .urReferralGoldLight)",
		"if load == .loaded { Spacer().frame(height: KitSpace.l) ReferralProgressBar(count: totalReferrals, maxReferrals: terms.maxReferrals)",
		"totalReferrals, earnedGiBPerDay )",
	)
	if strings.Contains(code, "loadFailed") || strings.Contains(code, "ReferralCodeSlot") {
		t.Errorf("%s derives its load state itself", rel)
	}
	referralStateRequire(t, referralStateRead(t, referralStateView), referralStateView,
		"load: referralLinkViewModel.load, onRetry: { referralLinkViewModel.retry() }",
	)
}

// Item 20: a lookup that failed is not "no referral network". The card draws
// the sdk's state: a spinner, Add referral code, the network with Update, or
// the failure with Try again (and neither Add referral code nor Update).
func TestReferralNetworkCardDrawsTheSdkState(t *testing.T) {
	model := referralStateRead(t, referralStateModel)
	referralStateRequire(t, model, referralStateModel,
		"case SdkReferralNetworkStateNone: return .notLinked",
		"case SdkReferralNetworkStateLinked: return .linked(name: name)",
		"case SdkReferralNetworkStateFailed: return .failed",
		"default: return .loading",
	)
	code := referralStateRead(t, referralStateView)
	card := referralStateBetween(t, code, "private var referralNetworkCard: some View {", "private func refresh()", referralStateView)
	referralStateRequire(t, card, referralStateView+" referralNetworkCard",
		"switch referralLinkViewModel.referralNetwork {",
		"case .notLinked: UrButton( text: \"Add referral code\",",
		"case .linked(let name):",
		"case .loading: HStack { KitSpinner() Spacer() }",
		"case .failed: SectionLoadFailedView(retry: { referralLinkViewModel.refreshReferralNetwork() }) }",
	)
	refresh := referralStateBetween(t, code, "private func refresh() async {", "}", referralStateView)
	referralStateRequire(t, refresh, referralStateView+" refresh",
		"referralLinkViewModel.refreshReferralNetwork() referralLinkViewModel.retry()",
	)
}

// The sheet's Update waits for a complete code, as the sdk counts it, and
// both actions wait while a change is out; the outcome kinds are worded with
// the app's strings, and a failure is never an invalid code.
func TestUpdateReferralNetworkSheetGoesThroughTheSdk(t *testing.T) {
	const sheet = "app/network/Main/Account/Referrals/UpdateReferralNetworkSheet/UpdateReferralNetworkSheet.swift"
	code := referralStateRead(t, sheet)
	referralStateRequire(t, code, sheet,
		".disabled(!SdkReferralCodeComplete(viewModel.referralCode) || referralLinkViewModel.referralNetworkUpdating)",
		"if case .linked(let referralNetworkName) = referralLinkViewModel.referralNetwork {",
		"viewModel.unlinkAlertVisible = true } .disabled(referralLinkViewModel.referralNetworkUpdating)",
		".onAppear { referralLinkViewModel.refreshReferralNetwork() }",
	)
	// the root cause: its own gate, 6 or more characters as typed
	if strings.Contains(code, "referralCode.count") {
		t.Errorf("%s gates Update on the typed text's length itself", sheet)
	}
	const model = "app/network/Main/Account/Referrals/UpdateReferralNetworkSheet/UpdateReferralNetworkSheetViewModel.swift"
	code = referralStateRead(t, model)
	referralStateRequire(t, code, model,
		"referral.updateReferralNetwork(code: referralCode) { [weak self] outcome in if outcome == SdkReferralNetworkUpdateOutcomeLinked { onLinked() }",
		"referral.unlinkReferralNetwork { [weak self] outcome in if outcome == SdkReferralNetworkUpdateOutcomeUnlinked { onUnlinked() }",
		`case SdkReferralNetworkUpdateOutcomeInvalid: return "Invalid referral code. Please try again."`,
		`case SdkReferralNetworkUpdateOutcomeCapped: return "This code has been used up"`,
		`default: return "Something went wrong. Please try again later."`,
	)
	for _, own := range []string{"api.", "isUpdatingReferralNetwork", "isUnlinkingReferralNetwork"} {
		if strings.Contains(code, own) {
			t.Errorf("%s keeps its own link or unlink (%s)", model, own)
		}
	}
}

// The terms and the earned GiB/day are the sdk's: its display defaults while
// the server reports none, and its paid referrals times the bonus.
func TestReferralTermsAreTheSdks(t *testing.T) {
	const rel = "app/network/Shared/Views/Introduction/ReferralTerms.swift"
	code := referralStateRead(t, rel)
	referralStateRequire(t, code, rel,
		"init(_ snapshot: SdkReferralSnapshot) { self.init( maxReferrals: Int(snapshot.maxReferrals), bonusGiBPerDay: Int(snapshot.bonusGibPerDay), referredBonusGiBPerDay: Int(snapshot.referredBonusGibPerDay) ) }",
		"static func of(load: SectionLoad, totalReferrals: Int, earnedGiBPerDay: Int) -> ReferralBonusLine { switch load { case .loaded: return .earned(totalReferrals: totalReferrals, gibPerDay: earnedGiBPerDay) case .loading: return .loading case .failed: return .unavailable } }",
	)
	for _, own := range []string{"static func from(", "positiveOr", "func paidReferrals(", "func earnedGiBPerDay("} {
		if strings.Contains(code, own) {
			t.Errorf("%s keeps its own terms rule (%s)", rel, own)
		}
	}
	referralStateRequire(t, referralStateRead(t, referralStateModel), referralStateModel,
		"let earned = Int(snapshot.earnedGibPerDay)",
		"let nextTerms = ReferralTerms(snapshot)",
		".of(load: load, totalReferrals: totalReferrals, earnedGiBPerDay: earnedGiBPerDay)",
	)
}
