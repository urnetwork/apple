package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The can't reach prompt comes only from the sdk's own connectivity
// detection, never from a referral or leaderboard call (coordinator,
// 2026-12-08, under the owner's "Fix now, through the SDK"). The referral
// calls moved into the sdk's ReferralCodeViewController and no longer report;
// the Data tab's ranking read and its visibility switch still fed their
// transport errors to the prompt (reportUrnetworkReachability).
//
// Swift cannot be built here, so this reads the source with its comments
// blanked and white space collapsed.
// Run: GOWORK=off go test -count=1 test-referral-no-reach-prompt_test.go

func noReachCode(t *testing.T, rel string) string {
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

// the body of `func <name>(` up to the next `func `
func noReachFunc(t *testing.T, code string, name string) string {
	t.Helper()
	start := strings.Index(code, "func "+name+"(")
	if start < 0 {
		t.Fatalf("no func %s", name)
	}
	end := strings.Index(code[start+5:], "func ")
	if end < 0 {
		return code[start:]
	}
	return code[start : start+5+end]
}

func TestLeaderboardCallsDoNotReportCantReach(t *testing.T) {
	const service = "app/network/Shared/Services/UrApiService/UrApiService.swift"
	code := noReachCode(t, service)
	for _, name := range []string{"getLeaderboardRanking", "setNetworkRankingPublic"} {
		body := noReachFunc(t, code, name)
		if strings.Contains(body, "reportUrnetworkReachability") {
			t.Errorf("%s: %s reports a transport error to the can't reach prompt", service, name)
		}
		if !strings.Contains(body, "if let err = err { continuation.resume(throwing: err) return }") {
			t.Errorf("%s: %s does not hand its transport error back as it is", service, name)
		}
	}
}
