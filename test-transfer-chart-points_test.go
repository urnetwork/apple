// The transfer chart draws its samples against a clock that is never behind
// the newest sample (app/network/Shared/Views/Stats/TransferChartPoints.swift),
// so the zeros that fill its window stay inside the window whatever the gap
// between the chart's timeline date and the samples. Before, the zeros reached
// back from the first sample to a window start taken from the timeline date,
// one per step of the gap: the chart pauses its timeline while nothing moves,
// and a change of the device's clock moves the samples' times. The Android
// chart, which filled its window the same way, ran out of memory in that loop
// (Play Android vitals, 1105365180) and stopped responding in it and in the
// draw of its points (1073121200, 1111074470). These tests compile the points
// file with a driver and read the chart's draw. From the workspace root:
//
//	GOMAXPROCS=2 go test -p 1 -parallel 1 -count=1 apple/test-transfer-chart-points_test.go
//
// UR_TRANSFER_CHART_POINTS_SOURCE_ROOT runs the same checks against another
// copy of the apple sources, such as a pre-fix export.
package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// A synthetic clock, unix seconds.
const transferChartPointsT0 = 1_000_000_000.0

const transferChartPointsHour = 3600.0

// The chart's window and its ease of the newest sample, as TransferChart uses them.
const transferChartPointsWindow = 60.0

const transferChartPointsTransition = 0.5

// The zeros a window may hold: one at its start, and one per step of at least
// 0.2 s back to it.
const transferChartPointsMaxZeros = 60/0.2 + 1

// The sources under test: this checkout's apple directory unless the alternate
// source root is set.
func transferChartPointsSourceRoot(t *testing.T) string {
	t.Helper()
	if alternate := os.Getenv("UR_TRANSFER_CHART_POINTS_SOURCE_ROOT"); alternate != "" {
		return alternate
	}
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the transfer chart points test source")
	}
	return filepath.Dir(source)
}

// One bounded command in its own process group, so a hung compiler or
// program cannot outlive the test.
func transferChartPointsRun(t *testing.T, stdin string, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	command.Stdin = strings.NewReader(stdin)
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s failed: %v\n%s", name, err, output)
	}
	return string(output)
}

// The driver: per case, "case <name> <now>", "s <time> <value>" per sample,
// then "end". Per case it prints "case <name> clock <clock> count <n>", then
// "p <time> <value>" per point when there are at most 1000 points.
const transferChartPointsDriver = `import Foundation

func lerp(_ from: Int64, _ to: Int64, _ fraction: Double) -> Int64 {
    return from + Int64((Double(to - from) * fraction).rounded())
}

var name = ""
var now: TimeInterval = 0
var samples: [(time: TimeInterval, sample: Int64)] = []
while let line = readLine() {
    let parts = line.split(separator: " ").map(String.init)
    switch parts.first {
    case "case":
        name = parts[1]
        now = TimeInterval(parts[2])!
        samples = []
    case "s":
        samples.append((time: TimeInterval(parts[1])!, sample: Int64(parts[2])!))
    case "end":
        let chart = transferChartPoints(
            samples: samples,
            now: now,
            window: 60,
            transitionDuration: 0.5,
            zero: 0,
            lerp: lerp
        )
        print("case \(name) clock \(String(format: "%.3f", chart.clock)) count \(chart.points.count)")
        if chart.points.count <= 1000 {
            for point in chart.points {
                print("p \(String(format: "%.3f", point.time)) \(point.sample)")
            }
        }
    default:
        print("? \(line)")
    }
}
`

type transferChartPointsCase struct {
	name    string
	now     float64
	samples [][2]float64
}

type transferChartPointsResult struct {
	clock  float64
	count  int
	points [][2]float64
}

// count samples step seconds apart, the newest at newest, each of the value
func transferChartPointsSamples(count int, newest float64, step float64, value float64) [][2]float64 {
	samples := make([][2]float64, 0, count)
	for i := 0; i < count; i++ {
		samples = append(samples, [2]float64{newest - float64(count-1-i)*step, value})
	}
	return samples
}

// Compiles the points file with the driver and runs the cases through it.
func transferChartPointsDraw(t *testing.T, cases []transferChartPointsCase) map[string]transferChartPointsResult {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the transfer chart points checks require the Swift toolchain")
	}
	sourceRoot := transferChartPointsSourceRoot(t)
	temporary := t.TempDir()
	if err := os.WriteFile(filepath.Join(temporary, "main.swift"), []byte(transferChartPointsDriver), 0600); err != nil {
		t.Fatal(err)
	}
	program := filepath.Join(temporary, "transfer-chart-points")
	transferChartPointsRun(t, "", "/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		filepath.Join(sourceRoot, "app/network/Shared/Views/Stats/TransferChartPoints.swift"),
		filepath.Join(temporary, "main.swift"), "-o", program)

	var input strings.Builder
	for _, c := range cases {
		fmt.Fprintf(&input, "case %s %.3f\n", c.name, c.now)
		for _, sample := range c.samples {
			fmt.Fprintf(&input, "s %.3f %.0f\n", sample[0], sample[1])
		}
		input.WriteString("end\n")
	}
	output := transferChartPointsRun(t, input.String(), program)

	results := map[string]transferChartPointsResult{}
	caseLine := regexp.MustCompile(`^case (\S+) clock (\S+) count (\d+)$`)
	name := ""
	for _, line := range strings.Split(strings.TrimSpace(output), "\n") {
		if match := caseLine.FindStringSubmatch(line); match != nil {
			name = match[1]
			clock, _ := strconv.ParseFloat(match[2], 64)
			count, _ := strconv.Atoi(match[3])
			results[name] = transferChartPointsResult{clock: clock, count: count}
			continue
		}
		fields := strings.Fields(line)
		if len(fields) != 3 || fields[0] != "p" || name == "" {
			t.Fatalf("unexpected driver output: %q", line)
		}
		pointTime, _ := strconv.ParseFloat(fields[1], 64)
		value, _ := strconv.ParseFloat(fields[2], 64)
		result := results[name]
		result.points = append(result.points, [2]float64{pointTime, value})
		results[name] = result
	}
	return results
}

// A chart whose timeline date is behind its samples draws only its window,
// with the newest sample at the right edge: a timeline paused six hours ago,
// the device's clock set a day forward (samples at the shortest step), and the
// device's clock set an hour back (the samples taken before the change an hour
// ahead of the ones after it).
func TestTransferChartPointsStayInTheWindowWhenTheClockIsBehindTheSamples(t *testing.T) {
	cases := []transferChartPointsCase{
		{
			name:    "paused",
			now:     transferChartPointsT0 - 6*transferChartPointsHour,
			samples: transferChartPointsSamples(60, transferChartPointsT0, 1, 0),
		},
		{
			name:    "forward",
			now:     transferChartPointsT0,
			samples: transferChartPointsSamples(60, transferChartPointsT0+24*transferChartPointsHour, 0.2, 0),
		},
		{
			name: "back",
			now:  transferChartPointsT0,
			samples: append(
				transferChartPointsSamples(30, transferChartPointsT0+transferChartPointsHour, 1, 0),
				transferChartPointsSamples(30, transferChartPointsT0, 1, 0)...,
			),
		},
	}
	results := transferChartPointsDraw(t, cases)
	for _, c := range cases {
		result, ok := results[c.name]
		if !ok {
			t.Errorf("%s: no result", c.name)
			continue
		}
		newest := c.samples[0][0]
		for _, sample := range c.samples {
			newest = max(newest, sample[0])
		}
		if float64(len(c.samples))+transferChartPointsMaxZeros < float64(result.count) {
			t.Errorf("%s: %d points for %d samples", c.name, result.count, len(c.samples))
			continue
		}
		if result.clock != newest {
			t.Errorf("%s: the right edge is %.3f, want the newest sample's %.3f", c.name, result.clock, newest)
		}
		for _, point := range result.points {
			if point[0] < newest-transferChartPointsWindow && point[1] == 0 && !transferChartPointsIsSample(c.samples, point[0]) {
				t.Errorf("%s: a zero at %.3f, before the window's start %.3f", c.name, point[0], newest-transferChartPointsWindow)
				break
			}
		}
	}
}

func transferChartPointsIsSample(samples [][2]float64, pointTime float64) bool {
	for _, sample := range samples {
		if sample[0] == pointTime {
			return true
		}
	}
	return false
}

// A running timeline draws the window as before: the window start, zeros a
// sample step apart up to the first sample, the samples with the newest eased
// in, and the newest held out to the clock.
func TestTransferChartPointsDrawARunningWindowAsBefore(t *testing.T) {
	samples := make([][2]float64, 0, 10)
	for i := 0; i < 10; i++ {
		samples = append(samples, [2]float64{transferChartPointsT0 - 0.4 - float64(9-i), float64(i+1) * 100})
	}
	results := transferChartPointsDraw(t, []transferChartPointsCase{
		{name: "running", now: transferChartPointsT0, samples: samples},
	})
	result := results["running"]
	if result.clock != transferChartPointsT0 {
		t.Fatalf("the right edge is %.3f, want the clock %.3f", result.clock, transferChartPointsT0)
	}
	var want [][2]float64
	want = append(want, [2]float64{transferChartPointsT0 - transferChartPointsWindow, 0})
	for k := 49; 0 <= k; k-- {
		want = append(want, [2]float64{transferChartPointsT0 - 10.4 - float64(k), 0})
	}
	want = append(want, samples[:9]...)
	// 0.4 s into the 0.5 s ease: 1 - 0.2^3 of the way from 900 to 1000, rounded
	want = append(want, [2]float64{samples[9][0], 999}, [2]float64{transferChartPointsT0, 999})
	if len(result.points) != len(want) {
		t.Fatalf("%d points, want %d: %v", len(result.points), len(want), result.points)
	}
	for i := range want {
		if fmt.Sprintf("%.3f %.0f", result.points[i][0], result.points[i][1]) != fmt.Sprintf("%.3f %.0f", want[i][0], want[i][1]) {
			t.Errorf("point %d is %.3f %.0f, want %.3f %.0f", i, result.points[i][0], result.points[i][1], want[i][0], want[i][1])
		}
	}
}

// The chart draws these points against their clock, and fills its window
// nowhere else.
func TestTransferChartDrawsThePointsAgainstTheirClock(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(transferChartPointsSourceRoot(t), "app/network/Shared/Views/Stats/TransferChart.swift"))
	if err != nil {
		t.Fatal(err)
	}
	// the code without its comments
	source := regexp.MustCompile(`(?s)/\*.*?\*/`).ReplaceAllString(string(data), "")
	source = regexp.MustCompile(`(?m)//.*$`).ReplaceAllString(source, "")
	start := strings.Index(source, "    private func draw(\n")
	end := strings.Index(source, "    private func drawPeakLabel(")
	if start < 0 || end < start {
		t.Fatal("TransferChart.swift no longer has draw before drawPeakLabel; update this contract")
	}
	draw := source[start:end]
	for _, want := range []string{"transferChartPoints(", "(clock - time) / window"} {
		if !strings.Contains(draw, want) {
			t.Errorf("the draw does not contain %q", want)
		}
	}
	if n := len(regexp.MustCompile(`drawPeakLabel\([^\n]*now: clock,`).FindAllString(draw, -1)); n != 2 {
		t.Errorf("%d peak labels drawn at the points' clock, want 2", n)
	}
	if strings.Contains(draw, "while ") {
		t.Error("the draw fills the window itself")
	}
	// past the call, the draw reads the clock only from the points
	if _, after, ok := strings.Cut(draw, "let clock = chart.clock"); !ok || regexp.MustCompile(`\bnow\b`).MatchString(strings.ReplaceAll(after, "now: clock", "")) {
		t.Error("the draw reads the timeline date past the points' clock")
	}
}
