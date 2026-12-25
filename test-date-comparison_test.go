package main

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strings"
	"testing"
	"time"
)

// Comparing two dates with <= or >= never calls the operating system's copy
// of the operator (DateComparison.swift). Since the 27.2 SDK Foundation
// declares both @backDeployed(before: 27.2): a build calls the system's
// function through a weak import on 27.2 and later. A 27.2 beta answers that
// it is 27.2 without having the function, so the call jumped to address 0:
// every connect crashed the app there (TestFlight 2026.12.8 and 2026.12.13,
// VPNManager's deadlines).
//
// This Mac has the functions, so the check is the cause itself: what the
// binary imports. The driver (tests/native/date-comparison) compares dates the
// ways the app does and is compiled with the app's file, for macOS and for
// iOS, optimized and not. No Xcode project, simulator or beta runs here.
// UR_DATE_COMPARISON_SOURCE_ROOT runs the same checks against another source
// tree, such as the one before the fix.
// Run: GOWORK=off go test -count=1 test-date-comparison_test.go

const dateComparisonFile = "network/Shared/Extensions/DateComparison.swift"

// Foundation's Date.<= and Date.>=, as a binary imports them.
var dateComparisonImports = map[string]string{
	"_$s10Foundation4DateV2leoiySbAC_ACtFZ": "Date.<=",
	"_$s10Foundation4DateV2geoiySbAC_ACtFZ": "Date.>=",
}

type dateComparisonBuild struct {
	name    string
	sdk     string
	target  string
	options string
	// runs on this Mac
	runs bool
}

var dateComparisonBuilds = []dateComparisonBuild{
	{name: "macOS release", sdk: "macosx", target: "arm64-apple-macos13.5", options: "-O", runs: true},
	{name: "macOS debug", sdk: "macosx", target: "arm64-apple-macos13.5", options: "-Onone", runs: true},
	{name: "iOS release", sdk: "iphoneos", target: "arm64-apple-ios16.0", options: "-O"},
	{name: "iOS debug", sdk: "iphoneos", target: "arm64-apple-ios16.0", options: "-Onone"},
}

// This repository, and the source tree under test.
func dateComparisonRoots(t *testing.T) (repository string, root string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository = filepath.Dir(source)
	root = repository
	if alternate := os.Getenv("UR_DATE_COMPARISON_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return repository, root
}

func dateComparisonRun(t *testing.T, name string, args ...string) string {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	command := exec.CommandContext(ctx, name, args...)
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	if err != nil {
		t.Fatalf("%s %s failed: %v\n%s", name, strings.Join(args, " "), err, output)
	}
	return string(output)
}

// The Foundation date comparisons `binary` imports.
func dateComparisonImported(t *testing.T, binary string) []string {
	t.Helper()
	imported := []string{}
	for _, field := range strings.Fields(dateComparisonRun(t, "xcrun", "dyld_info", "-imports", binary)) {
		if operator, ok := dateComparisonImports[field]; ok {
			imported = append(imported, operator)
		}
	}
	sort.Strings(imported)
	return imported
}

func dateComparisonCompile(t *testing.T, build dateComparisonBuild, sources ...string) string {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the date comparison checks need the Apple SDK")
	}
	binary := filepath.Join(t.TempDir(), "date-comparison")
	args := []string{"--sdk", build.sdk, "swiftc", "-swift-version", "5", build.options, "-target", build.target}
	args = append(args, sources...)
	dateComparisonRun(t, "xcrun", append(args, "-o", binary)...)
	return binary
}

func TestDateComparisonsImportNoSystemOperator(t *testing.T) {
	repository, root := dateComparisonRoots(t)
	driver := filepath.Join(repository, "tests/native/date-comparison/main.swift")
	sources := []string{driver}
	operators := filepath.Join(root, "app", dateComparisonFile)
	if _, err := os.Stat(operators); err == nil {
		sources = append(sources, operators)
	}
	for _, build := range dateComparisonBuilds {
		binary := dateComparisonCompile(t, build, sources...)
		if imported := dateComparisonImported(t, binary); 0 < len(imported) {
			t.Errorf("%s: the binary calls the system's %s, which a 27.2 beta does not have", build.name, strings.Join(imported, " and "))
		}
		if build.runs {
			if answer := strings.TrimSpace(dateComparisonRun(t, binary)); answer != "ok" {
				t.Errorf("%s: %s", build.name, answer)
			}
		}
	}
}

// The check above can see the imports: without the app's file, the same driver
// has both.
func TestDateComparisonCheckSeesTheSystemOperators(t *testing.T) {
	repository, _ := dateComparisonRoots(t)
	driver := filepath.Join(repository, "tests/native/date-comparison/main.swift")
	for _, build := range dateComparisonBuilds {
		imported := dateComparisonImported(t, dateComparisonCompile(t, build, driver))
		if strings.Join(imported, " ") != "Date.<= Date.>=" {
			t.Errorf("%s: the driver alone imports %v, want both operators (an SDK before 27.2 has neither)", build.name, imported)
		}
	}
}

// Every target compiles the file: an operator is preferred to Foundation's
// only inside the module that has it. The UI tests are left out: they run
// beside the app and never ship.
func TestEveryTargetCompilesItsOwnDateComparisons(t *testing.T) {
	_, root := dateComparisonRoots(t)
	data, err := os.ReadFile(filepath.Join(root, "app/app.xcodeproj/project.pbxproj"))
	if err != nil {
		t.Fatal(err)
	}
	project := string(data)
	section := func(isa string) string {
		_, rest, _ := strings.Cut(project, "/* Begin "+isa+" section */")
		body, _, ok := strings.Cut(rest, "/* End "+isa+" section */")
		if !ok {
			t.Fatalf("the project has no %s section", isa)
		}
		return body
	}
	object := regexp.MustCompile(`(?ms)^\t\t([0-9A-F]{24}) /\* ([^\n]*?) \*/ = \{\n(.*?)^\t\t\};`)
	phases := map[string]string{}
	for _, match := range object.FindAllStringSubmatch(section("PBXSourcesBuildPhase"), -1) {
		phases[match[1]] = match[3]
	}
	targets := 0
	for _, match := range object.FindAllStringSubmatch(section("PBXNativeTarget"), -1) {
		name, body := match[2], match[3]
		targets += 1
		if name == "networkUITests" {
			continue
		}
		// the app targets take the whole network folder
		compiles := strings.Contains(body, " /* network */,")
		for id, files := range phases {
			if strings.Contains(body, id) && strings.Contains(files, "/* "+dateComparisonFile+" in Sources */") {
				compiles = true
			}
		}
		if !compiles {
			t.Errorf("target %s does not compile %s", name, dateComparisonFile)
		}
	}
	if targets < 10 {
		t.Fatalf("read %d targets, want the project's 10 or more", targets)
	}
}
