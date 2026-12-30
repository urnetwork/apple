package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The yes to "Skip the trial and pay now" (owner 2026-12-29: after a free trial that the
// server refused, the button first says what is charged today) counts for one start, one
// price and one offer. It ends when the sheet closes, when the price, the offer or the
// account changes, and with a start that fails.
//
// Swift cannot be built here, so this reads the sources without their comments. What the
// store does with it runs in app/networkTests/StripeSubscriptionStoreTests.swift.
// Run: GOWORK=off go test -count=1 test-pay-now-yes_test.go

// The Swift source, without its comment lines, every run of white space one space.
func payNowYesSwift(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	lines := []string{}
	for _, line := range strings.Split(string(data), "\n") {
		if !strings.HasPrefix(strings.TrimSpace(line), "//") {
			lines = append(lines, line)
		}
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

func payNowYesRequire(t *testing.T, what string, code string, want string) {
	t.Helper()
	if want = strings.Join(strings.Fields(want), " "); strings.Count(code, want) != 1 {
		t.Errorf("%s: %d of %q, want 1", what, strings.Count(code, want), want)
	}
}

func TestPayNowYesIsForOnePriceAndOneStart(t *testing.T) {
	store := payNowYesSwift(t, "app/network/Shared/Billing/StripeSubscriptionStore.swift")
	// the question goes before anything starts, so a second press has none to answer, and
	// it is compared with the one the sdk asks at the page's price by now
	payNowYesRequire(t, "answerPayNowQuestion", store, `
		func answerPayNowQuestion(pay: Bool, shown: PlanPresentation?) {
			guard let asked = payNowQuestion else { return }
			let onSuccess = payNowOnSuccess ?? {}
			endPayNowQuestion()
			guard pay, let now = shown.flatMap({ client.payNowQuestion(shown: $0) }) else { return }
			guard asked.yesCounts(for: now) else {
				payNowOnSuccess = onSuccess
				payNowQuestion = now
				return
			}
			Task { await purchase(plan: .yearly, skipTrial: true, onSuccess: onSuccess) }
		}`)
	// the only other start without the trial is the button's, when there is nothing to ask
	if starts := strings.Count(store, "await purchase(plan: .yearly, skipTrial: true, onSuccess: onSuccess)"); starts != 2 {
		t.Errorf("%d starts without the trial, want 2", starts)
	}
	payNowYesRequire(t, "purchaseWithoutTrial", store, `
		if let question = client.payNowQuestion(shown: shown) {
			payNowOnSuccess = onSuccess
			payNowQuestion = question
			return
		}
		await purchase(plan: .yearly, skipTrial: true, onSuccess: onSuccess)`)
}

func TestPayNowQuestionKnowsThePagesPriceAndGoesWithIt(t *testing.T) {
	question := payNowYesSwift(t, "app/network/Shared/Billing/PayNowQuestion.swift")
	payNowYesRequire(t, "yesCounts", question, "func yesCounts(for now: PayNowQuestion) -> Bool { chargeLine == now.chargeLine }")
	payNowYesRequire(t, "the pay button", question, "action: { store.answerPayNowQuestion(pay: true, shown: shown) }")
	// read again at the press: the tier and the offer of the plan pages
	shown := `store.presentation(
		tier: subscriptionBalanceViewModel.priceTier,
		offer: subscriptionBalanceViewModel.onboardingOffer,
		storefrontCountryName: subscriptionBalanceViewModel.storefrontCountryName
	)`
	payNowYesRequire(t, "the price by now", question, "private var shown: PlanPresentation? { "+shown+" }")
	for _, page := range []string{
		"app/network/Main/Account/AccountRootView.swift",
		"app/network/Main/Connect/ConnectView-macOS.swift",
		"app/network/Shared/Views/Introduction/IntroductionView.swift",
		"app/network/Shared/Views/Introduction/OnboardingOfferSheet.swift",
	} {
		payNowYesRequire(t, page, strings.ReplaceAll(payNowYesSwift(t, page), "subscriptionStore.presentation(", "store.presentation("), shown)
	}
	payNowYesRequire(t, "the closed sheet", question, ".onDisappear { store.answerPayNowQuestion(pay: false, shown: nil) }")
}
