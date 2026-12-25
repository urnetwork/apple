// The onboarding's connector mark moves smoothly with the step bubbles' bar
// (owner 2026-12-18: "On the ios onboarding screen, the movement of the
// connector icon on the progress bar is messed up. it isn't a smooth
// movement.").
//
// The root cause: after page 1 the host's overlay drew the mark over the
// pages, not the bar. The bar's slot (each page's top bar, inside the page's
// ScrollView, pushed by a NavigationStack) only reported its frames, and the
// overlay snapped the mark to the last report: while a page slid in or out
// the mark stood still over the moving bar and then jumped, and on a scroll
// it trailed the bar by an update. The flight up from page 1 also inserted
// the overlay's mark and animated its frame in the same update, so SwiftUI
// drew it at the header at once, with no flight. Now the bar's slot draws the
// mark whenever it is not flying (IntroConnectorFlight.swift decides who
// draws it), and the overlay, always in the hierarchy and hidden at rest,
// draws only the flight, at one animated progress between the two slots'
// latest frames.
//
// From the workspace root:
//
//	GOMAXPROCS=2 go test -p 1 -parallel 1 -count=1 apple/test-onboarding-connector-smooth_test.go
//
// UR_ONBOARDING_CONNECTOR_SOURCE_ROOT runs the same checks against another
// copy of the apple sources, such as a pre-fix export.
package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

const onboardingConnectorDirectory = "app/network/Shared/Views/Introduction"

// The sources under test: this checkout's apple directory unless the alternate
// source root is set.
func onboardingConnectorSourceRoot(t *testing.T) string {
	t.Helper()
	if alternate := os.Getenv("UR_ONBOARDING_CONNECTOR_SOURCE_ROOT"); alternate != "" {
		return alternate
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the onboarding connector test source")
	}
	return filepath.Dir(source)
}

func onboardingConnectorRead(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(onboardingConnectorSourceRoot(t), onboardingConnectorDirectory, name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comment lines gone and every run of
// white space one space.
func onboardingConnectorCode(source string) string {
	var lines []string
	for _, line := range strings.Split(source, "\n") {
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

// The code of the Swift declaration that starts with head, to its closing brace.
func onboardingConnectorDeclaration(t *testing.T, code string, head string) string {
	t.Helper()
	start := strings.Index(code, head)
	if start < 0 {
		t.Fatalf("missing %q", head)
	}
	depth := 0
	for i := start; i < len(code); i++ {
		switch code[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return code[start : i+1]
			}
		}
	}
	t.Fatalf("unterminated %q", head)
	return ""
}

// One bounded command in its own process group, so a hung compiler or
// program cannot outlive the test.
func onboardingConnectorRun(t *testing.T, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// The driver walks the flow: page 1, on to page 2 before and after its bar has
// a frame, the bar moving at rest (pages pushed and popped behind it, a
// scroll), back to page 1, on again during that flight, and the same without
// motion. Then the flight's frames between a synthetic route slot and header
// slot, the header slot still sliding in.
const onboardingConnectorDriver = `import CoreGraphics

func name(_ holder: IntroConnectorHolder) -> String {
    switch holder {
    case .route: return "route"
    case .header: return "header"
    case .host: return "host"
    }
}

var flight = IntroConnectorFlight()

func show(_ label: String, inHeader: Bool, routeKnown: Bool = true, headerKnown: Bool = true, animate: Bool = true) {
    let started = flight.show(inHeader: inHeader, routeKnown: routeKnown, headerKnown: headerKnown, animate: animate)
    print("\(label) started=\(started.map { String($0) } ?? "none") holder=\(name(flight.holder)) progress=\(flight.progress)")
}

func land(_ label: String, _ landed: Int) {
    flight.land(landed)
    print("\(label) holder=\(name(flight.holder))")
}

func frame(_ label: String, route: CGRect, header: CGRect, progress: Double) {
    let f = introConnectorFlightFrame(route: route, header: header, progress: progress)
    print("\(label) \(f.minX) \(f.minY) \(f.width) \(f.height)")
}

print("page1 holder=\(name(flight.holder)) progress=\(flight.progress)")
show("page2-unmeasured", inHeader: true, headerKnown: false)
show("page2", inHeader: true)
land("page2-landed", 1)
show("page3-bar-moves", inHeader: true)
show("page2-bar-moves", inHeader: true)
show("page1-again", inHeader: false)
show("page2-during-flight", inHeader: true)
land("replaced-landed", 2)
land("page2-again-landed", 3)

flight = IntroConnectorFlight()
show("still-page2", inHeader: true, animate: false)
show("still-page1", inHeader: false, animate: false)

let route = CGRect(x: 16, y: 200, width: 72, height: 72)
let header = CGRect(x: 150, y: 60, width: 34, height: 34)
frame("frame-0", route: route, header: header, progress: 0)
frame("frame-half", route: route, header: header, progress: 0.5)
frame("frame-1", route: route, header: header, progress: 1)
frame("frame-sliding", route: route, header: header.offsetBy(dx: 390, dy: 0), progress: 0.25)
frame("frame-slid", route: route, header: header, progress: 1)
`

const onboardingConnectorExpected = `page1 holder=route progress=0.0
page2-unmeasured started=none holder=route progress=0.0
page2 started=1 holder=host progress=1.0
page2-landed holder=header
page3-bar-moves started=none holder=header progress=1.0
page2-bar-moves started=none holder=header progress=1.0
page1-again started=2 holder=host progress=0.0
page2-during-flight started=3 holder=host progress=1.0
replaced-landed holder=host
page2-again-landed holder=header
still-page2 started=none holder=header progress=1.0
still-page1 started=none holder=route progress=0.0
frame-0 16.0 200.0 72.0 72.0
frame-half 83.0 130.0 53.0 53.0
frame-1 150.0 60.0 34.0 34.0
frame-sliding 147.0 165.0 62.5 62.5
frame-slid 150.0 60.0 34.0 34.0
`

// At rest after page 1 the bar holds the mark, and a bar that moves at rest
// (a page sliding in or out, a scroll) starts nothing in the host: the mark
// moves with the bar because the bar draws it. The host holds the mark only
// during a flight, which lands on the header slot's latest frame; a flight
// replaced by a newer one does not end the newer one.
func TestOnboardingConnectorRestsInTheBarAndFliesOnlyBetweenSlots(t *testing.T) {
	if runtime.GOOS != "darwin" {
		t.Skip("swiftc runs on macOS")
	}
	model := filepath.Join(onboardingConnectorSourceRoot(t), onboardingConnectorDirectory, "IntroConnectorFlight.swift")
	if _, err := os.Stat(model); err != nil {
		t.Fatalf("no flight model, so the host draws the mark at rest: %v", err)
	}
	temporary := t.TempDir()
	if err := os.WriteFile(filepath.Join(temporary, "main.swift"), []byte(onboardingConnectorDriver), 0o644); err != nil {
		t.Fatal(err)
	}
	program := filepath.Join(temporary, "flight")
	onboardingConnectorRun(t, "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		model, filepath.Join(temporary, "main.swift"), "-o", program)
	output := onboardingConnectorRun(t, program)
	if output != onboardingConnectorExpected {
		t.Fatalf("the flight model:\n%s\nwant:\n%s", output, onboardingConnectorExpected)
	}
}

// Each page's top bar draws the mark in its own slot whenever the mark is not
// flying, so the mark is part of the bar; page 1's route draws it the same
// way. Before, the bar's slot was an empty frame that only reported where it
// was.
func TestOnboardingConnectorBarDrawsItsOwnMark(t *testing.T) {
	topBar := onboardingConnectorCode(onboardingConnectorRead(t, "IntroductionTopBar.swift"))
	bar := onboardingConnectorDeclaration(t, topBar, "struct IntroductionTopBar: View {")
	if !strings.Contains(bar, "if step > 1 { IntroConnectorHeaderSlot() }") {
		t.Errorf("the top bar's slot after page 1 is not IntroConnectorHeaderSlot:\n%s", bar)
	}
	if strings.Contains(bar, "Color.clear") {
		t.Errorf("the top bar's slot is an empty frame:\n%s", bar)
	}

	connector := onboardingConnectorCode(onboardingConnectorRead(t, "IntroConnector.swift"))
	slot := onboardingConnectorDeclaration(t, connector, "struct IntroConnectorHeaderSlot: View {")
	for _, want := range []string{
		"if let state { IntroConnectorSlotMark(state: state, holder: .header) } else { IntroConnectorMark() }",
		".frame(width: introductionHeaderConnectorSize, height: introductionHeaderConnectorSize) .introConnectorHeaderSlot()",
	} {
		if !strings.Contains(slot, want) {
			t.Errorf("the header slot lacks %q:\n%s", want, slot)
		}
	}
	slotMark := onboardingConnectorDeclaration(t, connector, "struct IntroConnectorSlotMark: View {")
	if !strings.Contains(slotMark, "if state.flight.holder == holder { IntroConnectorMark() }") {
		t.Errorf("a slot does not draw the mark while it holds it:\n%s", slotMark)
	}

	traveller := onboardingConnectorCode(onboardingConnectorRead(t, "IntroTraveller.swift"))
	if !strings.Contains(traveller, "if connector.flight.holder == .route { IntroConnectorMark() }") {
		t.Errorf("page 1's route does not draw the mark while it holds it")
	}
}

// The host draws the mark only while it flies. The mark stays in the
// hierarchy, hidden at rest, so the flight's animation has a drawn start;
// its frame comes from one animated progress between the slots' latest
// frames, and nothing in the host follows the header slot at rest. Before,
// the mark was inserted by "if state.floating" in the update that animated
// its frame, and a settled mark was snapped to each new header frame.
func TestOnboardingConnectorHostDrawsOnlyTheFlight(t *testing.T) {
	connector := onboardingConnectorCode(onboardingConnectorRead(t, "IntroConnector.swift"))
	host := onboardingConnectorDeclaration(t, connector, "struct FloatingIntroConnector: View {")
	for _, unwanted := range []string{"if state.floating", "settledInHeader", "frame = target"} {
		if strings.Contains(host, unwanted) {
			t.Errorf("the host still has %q:\n%s", unwanted, host)
		}
	}
	for _, want := range []string{
		"ZStack(alignment: .topLeading) { IntroConnectorMark() .modifier(IntroConnectorFlightEffect( progress: progress, route: state.heroFrame ?? .zero, header: state.headerFrame ?? .zero, origin: origin )) .opacity(state.flight.holder == .host ? 1 : 0) }",
		"state.flight = next guard let started else { progress = next.progress return } withAnimation(.easeInOut(duration: Self.flightSeconds)) { progress = next.progress }",
		"state.flight.land(started)",
	} {
		if !strings.Contains(host, want) {
			t.Errorf("the host lacks %q:\n%s", want, host)
		}
	}

	effect := onboardingConnectorDeclaration(t, connector, "private struct IntroConnectorFlightEffect: ViewModifier, Animatable {")
	for _, want := range []string{
		"var animatableData: Double { get { progress } set { progress = newValue } }",
		"let frame = introConnectorFlightFrame(route: route, header: header, progress: progress)",
	} {
		if !strings.Contains(effect, want) {
			t.Errorf("the flight's frame lacks %q:\n%s", want, effect)
		}
	}
}

// The flow holds the connector's state without observing it: the slots report
// their frames on every scroll step, and observing them re-ran the whole
// flow's body (its NavigationStack and every page) on the main thread each
// step.
func TestOnboardingConnectorStateIsNotObservedByTheFlow(t *testing.T) {
	flow := onboardingConnectorCode(onboardingConnectorRead(t, "IntroductionView.swift"))
	if strings.Contains(flow, "@StateObject private var introConnector") {
		t.Errorf("the flow observes the connector's state")
	}
	if !strings.Contains(flow, "@State private var introConnector = IntroConnectorState()") {
		t.Errorf("the flow does not hold the connector's state")
	}
}
