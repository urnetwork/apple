package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// A sign-up referral code whose check failed (the sdk ReferralCodeEntry's
// check_failed) shows a neutral note, not a red error: the code still goes
// with network create, and the server checks it there (coordinator,
// 2026-12-08, under the owner's "Fix now, through the SDK"). The field drew it
// .invalid, in red, with "Something went wrong. Please try again later." The
// note is the store's referral_code_check_failed, whose source is the literal
// below.
//
// Swift cannot be built here, so this reads the source with its comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-entry-note_test.go

func entryNoteCode(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	var code strings.Builder
	text := string(data)
	inLineComment, blockDepth, inString := false, 0, false
	for i := 0; i < len(text); i++ {
		c := text[i]
		switch {
		case inLineComment:
			if c == '\n' {
				inLineComment = false
				code.WriteByte(c)
			}
		case 0 < blockDepth:
			if strings.HasPrefix(text[i:], "*/") {
				blockDepth -= 1
				i++
			} else if strings.HasPrefix(text[i:], "/*") {
				blockDepth += 1
				i++
			}
		case inString:
			code.WriteByte(c)
			if c == '\\' && i+1 < len(text) {
				code.WriteByte(text[i+1])
				i++
			} else if c == '"' || c == '\n' {
				inString = false
			}
		default:
			if strings.HasPrefix(text[i:], "//") {
				inLineComment = true
				i++
			} else if strings.HasPrefix(text[i:], "/*") {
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

func TestReferralCheckFailedIsANeutralNote(t *testing.T) {
	const field = "app/network/Shared/Views/ReferralCodeField/ReferralCodeField.swift"
	code := entryNoteCode(t, field)
	for _, want := range []string{
		`case SdkReferralCodeVerdictCheckFailed: return "Couldn't check this code. It will be checked when you create your network."`,
		// red only for a refused code; a failed check falls to the neutral state
		"case SdkReferralCodeVerdictInvalid, SdkReferralCodeVerdictCapped: return .invalid default: return .notChecked",
	} {
		if !strings.Contains(code, want) {
			t.Errorf("%s does not have %q", field, want)
		}
	}
	if strings.Contains(code, "Something went wrong. Please try again later.") {
		t.Errorf("%s still words a failed check as an error", field)
	}
}
