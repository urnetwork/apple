package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A Stripe purchase or portal call refused before it was sent says to sign in
// again, as the Windows and Linux apps and ur.io do (owner 2026-12-17, the
// follow-up of sdk 3a33d062).
//
// POST /subscription/stripe/payment-sheet and POST /stripe/customer-portal
// need the network credential (the sdk's apiAdminRouteAccess). When the
// server rejects that credential at a renewal (a 401), the sdk drops it, and
// those calls are refused before anything is sent: the sdk's kind of the
// call's error is not_sent (ApiErrorKindFor), and every retry is refused the
// same way until the person signs in again.
//
// The root causes on main:
//   - SdkStripeBillingClient threw StripeBillingError.unavailable for every
//     call that failed, so the sdk's kind of the error was lost: the
//     checkout's last stage and Manage subscription read "Something went
//     wrong" or "Couldn't open the subscription portal. Please try again." for
//     a call that can only work after a new sign-in.
//   - A crypto invoice start whose call failed carries the sdk's kind as its
//     code and the call's own text as its message; the surface read the kind
//     as a refusal code and showed the call's text under the line (owner
//     decision 5: never the call's text).
//
// Swift cannot be built here, so this reads the sources, with comments
// blanked. Run: GOWORK=off go test -count=1 test-checkout-sign-in-again_test.go

func checkoutSignInAgainRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// The Swift source at rel (from the repo root), its comments blanked and every
// run of white space one space. String literals are kept.
func checkoutSignInAgainSwift(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(checkoutSignInAgainRoot(t), rel))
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

func checkoutSignInAgainRequire(t *testing.T, rel string, code string, wants ...string) {
	t.Helper()
	for _, want := range wants {
		if !strings.Contains(code, strings.Join(strings.Fields(want), " ")) {
			t.Errorf("%s has no %q", rel, want)
		}
	}
}

func checkoutSignInAgainCount(code string, part string) int {
	return strings.Count(code, strings.Join(strings.Fields(part), " "))
}

// The body of the function in code that starts at signature, up to the next
// function.
func checkoutSignInAgainFunc(t *testing.T, rel string, code string, signature string) string {
	t.Helper()
	at := strings.Index(code, signature)
	if at < 0 {
		t.Fatalf("%s has no %q; update this test", rel, signature)
	}
	body := code[at+len(signature):]
	if end := strings.Index(body, " func "); 0 <= end {
		body = body[:end]
	}
	return body
}

const (
	checkoutSignInAgainClient  = "app/network/Shared/Billing/StripeBillingClient.swift"
	checkoutSignInAgainStore   = "app/network/Shared/Billing/StripeSubscriptionStore.swift"
	checkoutSignInAgainAccount = "app/network/Main/Account/AccountRootView.swift"
	checkoutSignInAgainFailure = "app/network/Shared/ApiFailure.swift"
	checkoutSignInAgainCrypto  = "app/network/Shared/Billing/CheckoutRefusal.swift"
)

// The pay sheet, the checkout session and the customer portal keep the sdk's
// kind of the call's error (noAnswer), read from the error as the callback
// handed it over. Only a call without an api, or an answer without the shape
// asked for, is unavailable.
func TestStripeCallFailureKeepsTheSdksKind(t *testing.T) {
	client := checkoutSignInAgainSwift(t, checkoutSignInAgainClient)
	checkoutSignInAgainRequire(t, checkoutSignInAgainClient, client,
		`case noAnswer(ApiFailure)`,
		`static func failed(_ err: Error?) -> StripeBillingError { ApiFailure.of(err).map { StripeBillingError.noAnswer($0) } ?? .unavailable }`,
		`static func failureText(_ error: Error, failed: String) -> String { if case .noAnswer(let failure)? = error as? StripeBillingError { return failure.text(failed: failed) } return failed }`,
	)
	for _, signature := range []string{
		`func paymentSheet(plan: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripePaymentSheetResponse {`,
		`func checkoutSession(itemId: String, uiMode: String, redirectOnCompletion: String, skipTrial: Bool, storefrontCountry: String?) async throws -> StripeCheckoutSessionResponse {`,
		`func customerPortalURL() async throws -> URL {`,
	} {
		body := checkoutSignInAgainFunc(t, checkoutSignInAgainClient, client, signature)
		if n := checkoutSignInAgainCount(body, `continuation.resume(throwing: StripeBillingError.failed(err))`); n != 1 {
			t.Errorf("%s: %s throws the sdk's kind of the call's error %d times, want 1", checkoutSignInAgainClient, signature, n)
		}
		if checkoutSignInAgainCount(body, `continuation.resume(throwing: StripeBillingError.unavailable)`) != 0 {
			t.Errorf("%s: %s drops the sdk's kind of the call's error (unavailable)", checkoutSignInAgainClient, signature)
		}
	}
}

// The checkout's last stage and Manage subscription word a call that failed
// by the sdk's kind: sign in again for not_sent, busy for retry_shortly, else
// their own line (ApiFailure.text): the checkout's says that nothing was charged.
func TestStripeNotSentSaysSignInAgain(t *testing.T) {
	failure := checkoutSignInAgainSwift(t, checkoutSignInAgainFailure)
	checkoutSignInAgainRequire(t, checkoutSignInAgainFailure, failure,
		`var notSent: Bool { kind == SdkApiErrorKindNotSent }`,
		`if notSent { return String(localized: "Sign in again, then try once more.") }`,
	)

	store := checkoutSignInAgainSwift(t, checkoutSignInAgainStore)
	checkoutSignInAgainRequire(t, checkoutSignInAgainStore, store,
		`fail(message: StripeBillingError.failureText(error, failed: CheckoutRefusal.startUnknownLine), errorClass: "transport")`,
	)
	// the hosted stage's catch of a call that failed: the one after its
	// refusal's
	hosted := checkoutSignInAgainFunc(t, checkoutSignInAgainStore, store, `private func openHostedCheckout(attempt: Int) async {`)
	refused := strings.Index(hosted, `catch StripeBillingError.refusal(let code, let message) { guard attempt == self.attempt else { return } refuse(code: code, message: message) }`)
	if refused < 0 {
		t.Fatalf("%s: the hosted stage no longer catches a refusal; update this test", checkoutSignInAgainStore)
	}
	if checkoutSignInAgainCount(hosted[refused:], `fail(message: nil, errorClass: "transport")`) != 0 {
		t.Errorf("%s: a checkout call that failed still reads the sheet's line whatever its kind", checkoutSignInAgainStore)
	}

	account := checkoutSignInAgainSwift(t, checkoutSignInAgainAccount)
	const portalLine = `String(localized: "Couldn't open the subscription portal. Please try again.")`
	checkoutSignInAgainRequire(t, checkoutSignInAgainAccount, account,
		`openURL(try await stripeSubscriptionStore.customerPortalURL()) } catch { snackbarManager.showSnackbar(message: StripeBillingError.failureText(error, failed: `+portalLine+`)) }`,
	)
	// a plan that is billed on ur.io is named, and no page there is opened for it
	for _, web := range []string{"createAuthCode", "manageSubscriptionOnWebURL"} {
		if strings.Contains(account, web) {
			t.Errorf("%s opens ur.io's Manage subscription: %s", checkoutSignInAgainAccount, web)
		}
	}
	if checkoutSignInAgainCount(account, `showSnackbar(message: `+portalLine+`)`) != 0 {
		t.Errorf("%s: Manage subscription still reads its own line whatever the call's kind", checkoutSignInAgainAccount)
	}
}

// A crypto invoice start whose call failed reads the sdk's kind, never the
// call's text: busy, sign in again, else that nothing was charged.
func TestCryptoStartCallFailureIsWordedByItsKind(t *testing.T) {
	failure := checkoutSignInAgainSwift(t, checkoutSignInAgainFailure)
	isKind := checkoutSignInAgainFunc(t, checkoutSignInAgainFailure, failure, `static func isKind(_ code: String) -> Bool {`)
	for _, kind := range []string{
		"SdkApiErrorKindOutcomeUnknown",
		"SdkApiErrorKindInProgress",
		"SdkApiErrorKindNotSent",
		"SdkApiErrorKindRetryShortly",
		"SdkApiErrorKindFailed",
	} {
		if !strings.Contains(isKind, kind) {
			t.Errorf("%s: ApiFailure.isKind leaves out %s", checkoutSignInAgainFailure, kind)
		}
	}

	crypto := checkoutSignInAgainSwift(t, checkoutSignInAgainCrypto)
	refusal := checkoutSignInAgainFunc(t, checkoutSignInAgainCrypto, crypto, `static func refusal(_ refusal: CryptoPurchaseRefusal) -> String {`)
	checkoutSignInAgainRequire(t, checkoutSignInAgainCrypto, refusal,
		`if refusal.code.isEmpty { return startUnknownLine }`,
		`if ApiFailure.isKind(refusal.code) { return ApiFailure(kind: refusal.code).text( failed: startUnknownLine, outcomeUnknown: String(localized: "We couldn't confirm the invoice opened. Start again: if it opened, you'll see it.") ) }`,
		`return message( code: refusal.code, words: refusal.message, screenLine: notChargedLine )`,
	)
	kindAt := strings.Index(refusal, "ApiFailure.isKind(refusal.code)")
	wordsAt := strings.Index(refusal, "words: refusal.message")
	if kindAt < 0 || wordsAt < 0 || wordsAt < kindAt {
		t.Errorf("%s: a failed call's kind is not read before the refusal's words", checkoutSignInAgainCrypto)
	}
}
