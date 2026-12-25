package main

import (
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// The Home Screen widget shows the newest location, also when it changes
// while the tunnel is starting. WidgetSnapshotWriter.start asked the device for
// its location and added the listener afterwards, so a change in between was
// told to nobody, and the widget kept the old location until the next change.
// The same went for the provide switch, the provide mode and the providers.
//
// Swift cannot be built here and the writer belongs to the packet tunnel, so
// this reads the order of start() from the source, with comments dropped, and
// goes through it with a stand-in device whose value changes while it answers.
// Run: GOWORK=off go test -count=1 test-widget-newest-state_test.go

// The code of WidgetSnapshotWriter.start, without comments, every run of white
// space one space.
func widgetStartCode(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/extension/WidgetSnapshotWriter.swift"))
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, line := range strings.Split(string(data), "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			continue
		}
		lines = append(lines, line)
	}
	code := strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
	start := strings.Index(code, "func start() { queue.async { [self] in")
	if start < 0 {
		t.Fatal("WidgetSnapshotWriter.start no longer runs on its queue")
	}
	end := strings.Index(code[start:], "func tunnelStarted() {")
	if end < 0 {
		t.Fatal("WidgetSnapshotWriter: no tunnelStarted after start")
	}
	return code[start : start+end]
}

// Where `part` is in `code`, which has it once.
func widgetStartIndex(t *testing.T, code, part string) int {
	t.Helper()
	if count := strings.Count(code, part); count != 1 {
		t.Fatalf("WidgetSnapshotWriter.start has %q %d times, not once", part, count)
	}
	return strings.Index(code, part)
}

// A device whose value changes while it is asked: it reports the new value to
// its listener, if it has one yet, and then answers the old one.
type widgetChangingDevice struct {
	report func(string)
}

func (self *widgetChangingDevice) listen(report func(string)) {
	self.report = report
}

func (self *widgetChangingDevice) ask() string {
	if self.report != nil {
		self.report("new")
	}
	return "old"
}

// What the widget shows once start() and the reports behind it on the queue
// ran, with the question and the listener in the order start() has them.
func widgetShownAfterStart(askAt, listenAt int) string {
	device := &widgetChangingDevice{}
	shown := ""
	queue := []func(){}
	ask := func() {
		shown = device.ask()
	}
	listen := func() {
		device.listen(func(value string) {
			queue = append(queue, func() { shown = value })
		})
	}
	if askAt < listenAt {
		ask()
		listen()
	} else {
		listen()
		ask()
	}
	for _, report := range queue {
		report()
	}
	return shown
}

func TestWidgetShowsAChangeThatCameWhileItStarted(t *testing.T) {
	code := widgetStartCode(t)
	for _, c := range []struct{ value, ask, listen string }{
		{"location", "location = Self.locationSnapshot(device.getConnectLocation())",
			"device.add(WidgetConnectLocationListener { [weak self] location in self?.queue.async {"},
		{"provide switch", "providing = device.getProvideEnabled()",
			"device.add(WidgetProvideListener { [weak self] provideEnabled in self?.queue.async {"},
		{"provide mode", "provideMode = device.getProvideControlMode()",
			"device.add(WidgetProvideControlModeListener { [weak self] mode in self?.queue.async {"},
		{"providers", "providers = Self.providerSnapshots(Self.orderedProviders(device))",
			"device.add(WidgetConnectedProvidersListener { [weak self] in self?.queue.async {"},
	} {
		shown := widgetShownAfterStart(widgetStartIndex(t, code, c.ask), widgetStartIndex(t, code, c.listen))
		if shown != "new" {
			t.Errorf("the widget keeps the %s value of the %s after a change that came while it was starting", shown, c.value)
		}
	}
}

// The traffic counters go the other way round: they add up what each report
// has more than the one before, so the first count comes before any report.
func TestWidgetAsksItsCountersBeforeTheirReports(t *testing.T) {
	code := widgetStartCode(t)
	for _, c := range []struct{ ask, listen string }{
		{"device.getPacketStats()", "device.add(WidgetPacketStatsListener {"},
		{"device.getProviderPacketStats()", "device.addProviderPacketStatsChangeListener(WidgetPacketStatsListener {"},
	} {
		if widgetStartIndex(t, code, c.listen) < widgetStartIndex(t, code, c.ask) {
			t.Errorf("%s is asked after its listener is added: an older report would follow the answer and be counted twice", c.ask)
		}
	}
}
