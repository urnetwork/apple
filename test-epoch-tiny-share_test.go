package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// A paid epoch with a share under 0.01% reads "<0.01%" and its SN25α in the
// epoch history, never 0 or "—" (support inbox 10855). The server rounds a
// settlement v2 epoch's share down to whole basis points, so a network with
// under 0.01% of an epoch has share_bps 0 beside its amount_rao. The history
// showed "0.00% of block" and "—" for its SN25α, since a v2 epoch has no v1
// claim, and the app's own formatters printed an amount under 0.0001 α as
// "0.0000". The rules are the sdk's (FormatEpochShare, FormatAlphaAmount),
// with their tests there; the app draws them.
//
// The Swift cannot be compiled here, so these read it, comments dropped.
// Run: GOWORK=off go test -count=1 test-epoch-tiny-share_test.go

func epochTinyShareRead(t *testing.T, name string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Main/Account/Earnings", name))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if code, _, _ := strings.Cut(line, "//"); strings.TrimSpace(code) != "" {
			lines = append(lines, code)
		}
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// The app's alpha formatters are the sdk's, so a nonzero amount never reads
// as zero, and the epoch share is the sdk's FormatEpochShare.
func TestEpochTinyShareFormattersAreTheSdks(t *testing.T) {
	format := epochTinyShareRead(t, "EarningsFormat.swift")
	for _, want := range []string{
		"static func format(rao: Int64) -> String { SdkFormatAlpha(rao) }",
		"static func formatAmount(rao: Int64) -> String { SdkFormatAlphaAmount(rao) }",
		"static func formatEpochShare(_ shareBps: Int64, amountRao: Int64) -> String { SdkFormatEpochShare(shareBps, amountRao) }",
	} {
		if !strings.Contains(format, want) {
			t.Errorf("EarningsFormat.swift lacks %q", want)
		}
	}
	if regexp.MustCompile(`String\(format: "%\.4f %@"`).MatchString(format) {
		t.Error("SnAlpha formats alpha with its own four decimals, which read an amount under 0.0001 α as 0.0000")
	}
	client := epochTinyShareRead(t, "EarningsClient.swift")
	if !strings.Contains(client, "func formatEpochShare(_ shareBps: Int64, amountRao: Int64) -> String { SdkFormatEpochShare(shareBps, amountRao) }") {
		t.Error("the sdk client does not format the epoch share with SdkFormatEpochShare")
	}
	if strings.Contains(client, "formatShareBps") {
		t.Error("EarningsClient.swift still formats an epoch's share from its basis points alone")
	}
}

// The epoch read carries each epoch's amount, and the history row shows the
// share from it and the amount when the epoch has no v1 claim.
func TestEpochTinyShareHistoryShowsAPaidEpoch(t *testing.T) {
	client := epochTinyShareRead(t, "EarningsClient.swift")
	if !strings.Contains(client, "shareBps: epoch.shareBps, amountRao: epoch.amountRao ))") {
		t.Error("the epoch read drops amount_rao, so a share under 0.01% reads as 0")
	}
	tiles := epochTinyShareRead(t, "EarningsTiles.swift")
	if !strings.Contains(tiles, `Text("\(formatEpochShare(epoch.shareBps, epoch.amountRao)) of block")`) {
		t.Error("the history row does not format its share from the epoch's amount too")
	}
	if !strings.Contains(tiles, "} else if 0 < epoch.amountRao { Text(verbatim: formatAlpha(epoch.amountRao))") {
		t.Error("the history row shows no SN25α for a settlement v2 epoch, which has no v1 claim")
	}
}
