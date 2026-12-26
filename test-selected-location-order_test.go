package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The connect screen shows the location that is selected, also when two
// changes come close together. The sdk reports a new location from the thread
// that changed it, so the older change's report can come last. ConnectViewModel
// showed the location each report carried, and stayed on the older one until
// the next change. A report still on its way when the window hid, or when
// another device took over, was shown too.
//
// Swift cannot be built here and the view model needs the sdk, so this reads
// from the source, with comments dropped, what a report does on the main queue,
// and goes through it with a stand-in controller. The app's own tests do the
// same with the view model (networkTests/ConnectTapStateTests.swift, "the
// selected location").
// Run: GOWORK=off go test -count=1 test-selected-location-order_test.go

// The code of ConnectViewModel.addSelectedLocationListener, without comments,
// every run of white space one space.
func selectedLocationListenerCode(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), "app/network/Shared/ViewModels/ConnectViewModel.swift"))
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
	_, code, ok = strings.Cut(code, "private func addSelectedLocationListener() {")
	if !ok {
		t.Fatal("ConnectViewModel no longer has addSelectedLocationListener")
	}
	code, _, ok = strings.Cut(code, "selectedLocationListenerSub = connectViewController?.add(listener)")
	if !ok {
		t.Fatal("addSelectedLocationListener no longer adds its listener to the controller")
	}
	return code
}

// The connect screen with a stand-in controller: what it shows, the location
// its controller has, and how often it was hidden or given another controller.
type selectedLocationScreen struct {
	shown      string
	selected   string
	generation int
}

var selectedLocationShownPattern = regexp.MustCompile(`self\.selectedProvider = ([\w.?()]+)`)

// What a report of `location` does once it is on the main queue, as
// addSelectedLocationListener has it. The listener was added when this is
// called.
func (self *selectedLocationScreen) reportOnMain(t *testing.T, code string) func(location string) {
	t.Helper()
	before, onMain, ok := strings.Cut(code, "DispatchQueue.main.async {")
	if !ok {
		t.Fatal("a report of the selected location no longer goes to the main queue")
	}
	shows := selectedLocationShownPattern.FindAllStringSubmatchIndex(onMain, -1)
	if len(shows) != 1 {
		t.Fatalf("a report sets the selected location %d times on the main queue, not once", len(shows))
	}
	value := onMain[shows[0][2]:shows[0][3]]
	dropsRetired := strings.Contains(before, "let generation = deviceListenerGeneration ") &&
		strings.Contains(onMain[:shows[0][0]], "guard let self, self.deviceListenerGeneration == generation else { return }")
	generation := self.generation
	return func(location string) {
		if dropsRetired && self.generation != generation {
			return
		}
		switch value {
		case "selectedLocation":
			self.shown = location
		case "self.connectViewController?.getSelectedLocation()":
			self.shown = self.selected
		default:
			t.Fatalf("a report shows %q, which this test does not know", value)
		}
	}
}

func TestSelectedLocationReportsInTheOtherOrderShowTheNewestLocation(t *testing.T) {
	screen := &selectedLocationScreen{}
	report := screen.reportOnMain(t, selectedLocationListenerCode(t))
	screen.selected = "newer"
	report("newer")
	report("older")
	if screen.shown != "newer" {
		t.Errorf("the connect screen shows the %s location after the reports of two changes came in the other order", screen.shown)
	}
}

func TestSelectedLocationReportOfARetiredControllerChangesNothing(t *testing.T) {
	screen := &selectedLocationScreen{}
	report := screen.reportOnMain(t, selectedLocationListenerCode(t))
	// the window hid or another device took over, with the report on its way
	screen.generation++
	screen.shown = "shown now"
	screen.selected = ""
	report("retired")
	if screen.shown != "shown now" {
		t.Errorf("a report of the retired controller put %q in place of the location shown", screen.shown)
	}
}
