package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The feedback form follows the sdk's rules (owner, 2026-12-08: "Fix now,
// through the SDK"):
//   - Send is enabled by the sdk's rule for the form, SdkFeedbackSendEnabled
//     (text that is not only whitespace, or a rating). The view kept its own
//     copy (any text, or a star).
//   - what goes out is the sdk's, SdkFeedbackSendArgsForForm, and the answer
//     is judged by SdkFeedbackSendErrorKindFor. The api service built the
//     args itself.
//   - the email reason clears through SdkFeedbackEmailReasonAfterSend: it
//     clears only if no newer link set another while the send was out. The
//     view model cleared it unconditionally, so a newer link's answer never
//     went out.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-feedback-sdk-rules_test.go

// The code of a Swift source with its comments gone, every run of white space
// one space.
func feedbackRulesSwift(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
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

// The code from the first `from` through the next `to`, or the test fails.
func feedbackRulesBetween(t *testing.T, code, from, to, what string) string {
	t.Helper()
	at := strings.Index(code, from)
	if at < 0 {
		t.Fatalf("%s no longer has %q; update this test", what, from)
	}
	rest := code[at:]
	end := strings.Index(rest[len(from):], to)
	if end < 0 {
		t.Fatalf("cannot find the end of %q in %s", from, what)
	}
	return rest[:len(from)+end]
}

func TestFeedbackSendEnabledIsTheSdksRule(t *testing.T) {
	view := feedbackRulesSwift(t, "app/network/Main/Feedback/FeedbackView.swift")
	if !strings.Contains(view, "enabled: !viewModel.isSending && viewModel.canSend") {
		t.Error("Send is not enabled by the view model's canSend")
	}
	if strings.Contains(view, "!viewModel.feedback.isEmpty") {
		t.Error("the view keeps its own rule for Send")
	}
	model := feedbackRulesSwift(t, "app/network/Main/Feedback/FeedbackViewModel.swift")
	canSend := feedbackRulesBetween(t, model, "var canSend: Bool {", "}", "FeedbackViewModel.swift")
	if !strings.Contains(canSend, "SdkFeedbackSendEnabled(feedback, starCount ?? 0)") {
		t.Error("canSend is not the sdk's rule (SdkFeedbackSendEnabled)")
	}
}

func TestFeedbackSendGoesOutAsTheSdkBuildsIt(t *testing.T) {
	service := feedbackRulesSwift(t, "app/network/Shared/Services/UrApiService/UrApiService.swift")
	send := feedbackRulesBetween(t, service, "func sendFeedback(", "api.sendFeedback(args, callback: callback)", "UrApiService.swift")
	if !strings.Contains(send, "SdkFeedbackSendArgsForForm(feedback, starCount, emailReason)") {
		t.Error("sendFeedback does not build the feedback with the sdk (SdkFeedbackSendArgsForForm)")
	}
	if !strings.Contains(send, "SdkFeedbackSendErrorKindFor(result,") {
		t.Error("sendFeedback does not judge the answer with the sdk (SdkFeedbackSendErrorKindFor)")
	}
	for _, own := range []string{"SdkFeedbackSendArgs()", "SdkFeedbackSendNeeds()", "args.starCount ="} {
		if strings.Contains(send, own) {
			t.Errorf("sendFeedback builds the feedback itself (%s)", own)
		}
	}
}

func TestFeedbackEmailReasonClearsByTheSdksRule(t *testing.T) {
	model := feedbackRulesSwift(t, "app/network/Main/Feedback/FeedbackViewModel.swift")
	send := feedbackRulesBetween(t, model, "func sendFeedback()", "return .success(result)", "FeedbackViewModel.swift")
	if !strings.Contains(send, "let sentReason = self.prefilledReason") {
		t.Error("sendFeedback does not keep the reason this feedback carries")
	}
	if !strings.Contains(send, "emailReason: sentReason") {
		t.Error("sendFeedback does not send the reason it kept")
	}
	if !strings.Contains(send, "self.prefilledReason = SdkFeedbackEmailReasonAfterSend(self.prefilledReason, sentReason)") {
		t.Error("the email reason does not clear through the sdk (SdkFeedbackEmailReasonAfterSend)")
	}
	// the root cause: a newer link's reason, set while the send was out, was cleared
	if strings.Contains(send, `self.prefilledReason = ""`) {
		t.Error("sendFeedback clears the email reason unconditionally")
	}
}
