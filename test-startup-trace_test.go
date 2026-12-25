package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The packet tunnel extension's side of the sdk's startup trace (owner
// 2026-12-17, "instrument the phone") is Swift that cannot be compiled here,
// so these tests read the sources. They check these things:
//   - the extension gives the sdk a startup trace host whose footprint is the
//     task_info read the memory brake's is, and whose log is os_log at the
//     notice level, which `log stream` and a device's live syslog show
//     without asking for more;
//   - the extension sets the host after its log directory, on iOS and macOS
//     alike, before the memory report, which writes the repeat-start line
//     through it, and before the memory monitor, whose start-requested
//     sample starts a trace;
//   - the host's methods and the start event are the sdk's, when the sdk
//     checkout sits beside this one.
// The sdk pins the trace itself (startup_trace_test.go).
// Run: GOWORK=off go test -count=1 test-startup-trace_test.go

// A source file of the repository, by its path from the root.
func startupTraceRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The index of want in source, or the test fails.
func startupTraceIndex(t *testing.T, source, want, what string) int {
	t.Helper()
	at := strings.Index(source, want)
	if at < 0 {
		t.Fatalf("%s lacks %q", what, want)
	}
	return at
}

// The Swift declaration that starts at the index of declaration, through its
// closing brace at the declaration's indentation and the newline after it.
func startupTraceBody(t *testing.T, source, declaration, indent, what string) string {
	t.Helper()
	at := startupTraceIndex(t, source, declaration, what)
	end := strings.Index(source[at:], "\n"+indent+"}\n")
	if end < 0 {
		t.Fatalf("%s's %q has no end", what, declaration)
	}
	return source[at : at+end+len("\n"+indent+"}\n")]
}

func TestStartupTraceHostReadsTheFootprintAndLogsAtNotice(t *testing.T) {
	const what = "ExtensionMemoryMonitor.swift"
	monitor := startupTraceRead(t, "app/extension/ExtensionMemoryMonitor.swift")
	host := startupTraceBody(t, monitor, "final class ExtensionStartupTraceHost: NSObject, SdkExtensionStartupTraceHostProtocol {", "", what)

	footprint := startupTraceBody(t, host, "func physicalFootprintByteCount() -> Int64 {", "    ", what)
	if !strings.Contains(footprint, "ExtensionMemoryFootprint.capture().currentByteCount ?? -1") {
		t.Errorf("the host's footprint is not the task_info read: %q", footprint)
	}
	if strings.Contains(footprint, "Sdk") {
		t.Error("the host's footprint calls into the sdk")
	}

	log := startupTraceBody(t, host, "func memoryLogLine(_ line: String?) {", "    ", what)
	if !strings.Contains(log, `logger.notice("\(line, privacy: .public)")`) {
		t.Errorf("the host does not log the line public at notice: %q", log)
	}
	if regexp.MustCompile(`logger\.(info|debug|trace)\(`).MatchString(log) {
		t.Error("the host logs a line at a level a live capture leaves out")
	}
	if strings.Contains(log, "Sdk") {
		t.Error("the host's log calls into the sdk")
	}
}

func TestStartupTraceHostIsSetBeforeTheReportAndTheMonitor(t *testing.T) {
	const what = "PacketTunnelProvider"
	provider := startupTraceRead(t, "app/extension/PacketTunnelProvider.swift")

	logDir := startupTraceIndex(t, provider, "ExtensionDiagnosticsLogLocation.configure()", what)
	host := startupTraceIndex(t, provider, "SdkSetExtensionStartupTraceHost(ExtensionStartupTraceHost(logger: logger))", what)
	report := startupTraceIndex(t, provider, "#if os(iOS)\n        SdkStartExtensionMemoryReport(ExtensionMemoryReportHost.shared)\n        #endif", what)
	monitor := startupTraceIndex(t, provider, "memoryMonitor?.start()", what)
	startRequested := startupTraceIndex(t, provider, `memoryMonitor?.sample(event: "start-requested")`, what)
	if !(logDir < host && host < report && report < monitor && monitor < startRequested) {
		t.Fatal("the startup trace's host is not set after the log directory and before the memory report, the monitor and the start's sample")
	}
	// both platforms: the host is outside the report's iOS-only block
	before := provider[:host]
	if strings.Count(before, "#if ")+strings.Count(before, "#if\t") != strings.Count(before, "#endif") {
		t.Fatal("the startup trace's host is set inside a conditional block")
	}
}

// The host's methods and the trace's start event are the sdk's.
func TestStartupTraceHostMatchesTheSdk(t *testing.T) {
	monitor := startupTraceRead(t, "app/extension/ExtensionMemoryMonitor.swift")
	provider := startupTraceRead(t, "app/extension/PacketTunnelProvider.swift")
	_, source, _, _ := runtime.Caller(0)
	sdkDir := filepath.Join(filepath.Dir(source), "..", "sdk")
	host, err := os.ReadFile(filepath.Join(sdkDir, "startup_trace_ios_extension.go"))
	if err != nil {
		t.Skipf("no sdk checkout with the startup trace beside this one: %v", err)
	}
	for _, want := range []string{
		"type ExtensionStartupTraceHost interface {",
		"\tPhysicalFootprintByteCount() int64\n",
		"\tMemoryLogLine(line string)\n",
		"func SetExtensionStartupTraceHost(host ExtensionStartupTraceHost) {",
	} {
		if !strings.Contains(string(host), want) {
			t.Errorf("the sdk's startup trace host lacks %q", want)
		}
	}
	for _, want := range []string{"func physicalFootprintByteCount() -> Int64 {", "func memoryLogLine(_ line: String?) {"} {
		if !strings.Contains(monitor, want) {
			t.Errorf("the extension's host lacks %q", want)
		}
	}

	trace, err := os.ReadFile(filepath.Join(sdkDir, "startup_trace.go"))
	if err != nil {
		t.Fatal(err)
	}
	events := regexp.MustCompile(`StartEventNames:\s*\[\]string\{([^}]*)\}`).FindSubmatch(trace)
	if events == nil {
		t.Fatal("the sdk's startup trace names no start event")
	}
	for _, event := range regexp.MustCompile(`"([a-z-]+)"`).FindAllSubmatch(events[1], -1) {
		if !strings.Contains(provider, `memoryMonitor?.sample(event: "`+string(event[1])+`")`) {
			t.Errorf("the extension never samples the sdk's start event %q", event[1])
		}
	}
}
