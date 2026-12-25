package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The packet tunnel extension's memory report and the feedback screen's
// confirmation (owner 2026-12-17) are Swift that cannot be compiled here, so
// these tests read the sources. They check these things:
//   - the extension starts the sdk's memory report on iOS before its memory
//     monitor's first sample, names each session's device after giving it the
//     footprint source, samples a "network-changed" line at each settled path
//     change, keeps the last stop's reason, and writes the report when the app
//     asks it to flush before reading the logs;
//   - the host's JSON carries every field the sdk reads (sdk memoryReportHost),
//     when the sdk checkout sits beside this one;
//   - the unit tests compile the host's pure file;
//   - the feedback screen shows the sent feedback's id and follows its logs'
//     upload, whose outcome is the sdk's (SdkFeedbackLogUploadOutcomeFor), and
//     the extension's upload asks for its result.
// The sdk pins the report itself (memory_report_test.go);
// ExtensionMemoryReportHostInfoTests and FeedbackLogUploadTests run the Swift
// in CI.
// Run: GOWORK=off go test -count=1 test-feedback-memory-report_test.go

// The Apple repository's root, where this file is.
func feedbackMemoryReportRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// A source file of the repository, by its path from the root.
func feedbackMemoryReportRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(feedbackMemoryReportRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The index of want in source, or the test fails.
func feedbackMemoryReportIndex(t *testing.T, source, want, what string) int {
	t.Helper()
	at := strings.Index(source, want)
	if at < 0 {
		t.Fatalf("%s lacks %q", what, want)
	}
	return at
}

func TestMemoryReportExtensionWiresTheReport(t *testing.T) {
	const what = "PacketTunnelProvider"
	provider := feedbackMemoryReportRead(t, "app/extension/PacketTunnelProvider.swift")

	start := feedbackMemoryReportIndex(t, provider, "#if os(iOS)\n        SdkStartExtensionMemoryReport(ExtensionMemoryReportHost.shared)\n        #endif", what)
	limit := feedbackMemoryReportIndex(t, provider, "SdkSetMemoryLimit(TunnelDeviceMemoryTarget.processBudgetByteCount)", what)
	monitor := feedbackMemoryReportIndex(t, provider, "memoryMonitor = ExtensionMemoryMonitor(logger: logger)", what)
	if !(limit < start && start < monitor) {
		t.Fatal("the report does not start after the Go limit and before the memory monitor")
	}

	source := feedbackMemoryReportIndex(t, provider, "device.setPhysicalFootprintSource(ExtensionPhysicalFootprintSource())", what)
	device := feedbackMemoryReportIndex(t, provider, "SdkSetExtensionMemoryReportDevice(device)", what)
	if device < source {
		t.Fatal("the report's device is set before the device has its footprint source")
	}

	// every switch of the settled path's interface kinds, past the path
	// lines' bound, sampled off the path's queue
	pathLine := regexp.MustCompile(`let writePathLine = \{ \(diagnostic: TunnelPathDiagnostic\) in\n\s*if let line = pathLineFilter\.admit\(diagnostic\.line\) \{\n[^\n]*\n\s*\}\n[\s\S]*?if ExtensionMemoryReportHost\.shared\.state\.setNetwork\(network\) \{\n\s*DispatchQueue\.global\(qos: \.utility\)\.async \{ \[weak self\] in\n\s*self\?\.memoryMonitor\?\.sample\(event: "network-changed"\)`)
	if !pathLine.MatchString(provider) {
		t.Fatal("a settled path's network switch does not sample network-changed off the path's queue")
	}

	stop := feedbackMemoryReportIndex(t, provider, "override func stopTunnel(with reason: NEProviderStopReason", what)
	stopReason := feedbackMemoryReportIndex(t, provider, "ExtensionMemoryReportHost.shared.state.setLastStopReason(\"\\(reasonClass) (\\(reason.rawValue))\")", what)
	stopping := feedbackMemoryReportIndex(t, provider, "self.memoryMonitor?.sample(event: \"tunnel-stopping\")", what)
	if !(stop < stopReason && stopReason < stopping) {
		t.Fatal("the stop's reason is not kept before the tunnel stops")
	}

	flush := feedbackMemoryReportIndex(t, provider, "== flushLogsProviderMessage {", what)
	write := feedbackMemoryReportIndex(t, provider, "SdkWriteExtensionMemoryReport(\"flush-logs\")", what)
	if !(flush < write && write < flush+1200) {
		t.Fatal("the flush the app asks for before reading the logs does not write the report")
	}
	if !strings.Contains(provider[write:], "SdkFlushGlog()") || strings.Index(provider[write:], "SdkFlushGlog()") > 200 {
		t.Fatal("the report is not written before the flush's glog flush")
	}
}

// The host's JSON names every field the sdk reads, and the sdk's host is the
// extension's.
func TestMemoryReportHostCarriesTheSdksFields(t *testing.T) {
	host := feedbackMemoryReportRead(t, "app/extension/ExtensionMemoryReportHostInfo.swift")
	monitor := feedbackMemoryReportRead(t, "app/extension/ExtensionMemoryMonitor.swift")
	if !strings.Contains(monitor, "final class ExtensionMemoryReportHost: NSObject, SdkExtensionMemoryReportHostProtocol {") ||
		!strings.Contains(monitor, "func memoryReportHostJson() -> String {") {
		t.Fatal("ExtensionMemoryMonitor.swift lacks the sdk's report host")
	}
	if strings.Contains(host, "import URnetworkExtensionSdk") || strings.Contains(host, "import URnetworkSdk") {
		t.Fatal("the host's pure file imports an sdk, which the unit tests do not link")
	}

	sdk := filepath.Join(feedbackMemoryReportRoot(t), "..", "sdk", "memory_report.go")
	data, err := os.ReadFile(sdk)
	if err != nil {
		t.Skipf("no sdk checkout beside this one: %v", err)
	}
	block := regexp.MustCompile(`(?s)type memoryReportHost struct \{(.*?)\n\}`).FindSubmatch(data)
	if block == nil {
		t.Skip("the sdk has no memoryReportHost")
	}
	tags := regexp.MustCompile("json:\"([a-z_]+)\"").FindAllSubmatch(block[1], -1)
	if len(tags) == 0 {
		t.Fatal("the sdk's memoryReportHost names no field")
	}
	for _, tag := range tags {
		if !strings.Contains(host, "\""+string(tag[1])+"\":") {
			t.Errorf("the host's JSON lacks the sdk's field %q", tag[1])
		}
	}
}

// The unit tests compile the host's pure file, as they do the diagnostic log's.
func TestMemoryReportHostInfoIsInTheUnitTests(t *testing.T) {
	project := feedbackMemoryReportRead(t, "app/app.xcodeproj/project.pbxproj")
	sources := regexp.MustCompile(`(?s)D1B95A5C2CEBDD6A00542E0E /\* Sources \*/ = \{.*?files = \((.*?)\);`).FindStringSubmatch(project)
	if sources == nil {
		t.Fatal("the project has no networkTests sources phase")
	}
	for _, want := range []string{"extension/TunnelDiagnosticLog.swift in Sources", "extension/ExtensionMemoryReportHostInfo.swift in Sources"} {
		if !strings.Contains(sources[1], want) {
			t.Errorf("the networkTests sources lack %q", want)
		}
	}
	if !strings.Contains(project, "path = extension/ExtensionMemoryReportHostInfo.swift; sourceTree = SOURCE_ROOT;") {
		t.Error("the project has no reference to the host's pure file")
	}
}

// The feedback screen shows the sent feedback's id and follows its logs'
// upload; the outcome is the sdk's, from whichever process took the upload.
func TestFeedbackConfirmationShowsTheIdAndTheUpload(t *testing.T) {
	view := feedbackMemoryReportRead(t, "app/network/Main/Feedback/FeedbackView.swift")
	for _, want := range []string{
		"viewModel.feedbackSent(feedbackId: feedbackIdStr, logsAttached: uploadsLogs)",
		"deviceManager.uploadLogs(feedbackId: feedbackIdStr) { status in",
		"viewModel.logsUploadFinished(feedbackId: feedbackIdStr, status: status)",
		"FeedbackSentConfirmation(sent: sent)",
	} {
		feedbackMemoryReportIndex(t, view, want, "FeedbackView")
	}

	confirmation := feedbackMemoryReportRead(t, "app/network/Main/Feedback/FeedbackSentConfirmation.swift")
	for _, want := range []string{
		"Text(\"Sent! Thanks for your feedback.\")",
		"Text(\"Feedback ID\")",
		"Text(verbatim: sent.feedbackId)",
		".textSelection(.enabled)",
		"Text(\"Copy\")",
		"case .rateLimited:",
	} {
		feedbackMemoryReportIndex(t, confirmation, want, "FeedbackSentConfirmation")
	}

	upload := feedbackMemoryReportRead(t, "app/network/Main/Feedback/FeedbackLogUpload.swift")
	for _, want := range []string{
		"SdkFeedbackLogUploadOutcomeFor(result, err?.localizedDescription ?? \"\")",
		"try device.uploadLogs(feedbackId, callback: FeedbackLogUploadResult(process: \"extension\", finished: finished))",
		"try api.uploadLogs(feedbackId, callback: FeedbackLogUploadResult(process: \"app\", finished: finished))",
	} {
		feedbackMemoryReportIndex(t, upload, want, "FeedbackLogUpload")
	}
	if strings.Contains(upload, "callback: nil") {
		t.Error("an upload still asks for no result")
	}

	deviceManager := feedbackMemoryReportRead(t, "app/network/Shared/ViewModels/DeviceManager.swift")
	feedbackMemoryReportIndex(t, deviceManager, "SdkLogAppInfo(\"feedback\", \"feedback_id=\\(feedbackId) logs=\\(status.logName)\")", "DeviceManager")
}
