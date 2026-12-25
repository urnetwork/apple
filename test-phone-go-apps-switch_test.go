package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// Go apps on iPhone and iPad have a build setting of their own,
// UR_PHONE_GO_APPS (sidecar DESIGN-COMPUTE.md section 58): with NO the app is
// built without them, and nothing else of it changes. The Mac has no such
// setting, so NO on the command line of a build must reach the phone alone.
//
// Reads the project and the sources; no Xcode, build or simulator.
// Run: GOWORK=off go test -count=1 test-phone-go-apps-switch_test.go

const (
	phoneGoAppsSetting = "UR_PHONE_GO_APPS"
	phoneGoAppsOff     = "UR_PHONE_GO_APPS_OFF"
	phoneGoAppsFlags   = "SWIFT_ACTIVE_COMPILATION_CONDITIONS"
	phoneGoAppsLeftOut = "EXCLUDED_SOURCE_FILE_NAMES"
	phoneGoAppsSdk     = "[sdk=iphone*]"
)

func phoneGoAppsRead(t *testing.T, rel string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the repo root")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The settings of each configuration of the project itself, whose lists every
// target takes over.
func phoneGoAppsSettings(t *testing.T) map[string]map[string]string {
	t.Helper()
	project := phoneGoAppsRead(t, "app/app.xcodeproj/project.pbxproj")
	list := regexp.MustCompile(`(?s)Build configuration list for PBXProject "app" \*/ = \{.*?buildConfigurations = \((.*?)\);`).FindStringSubmatch(project)
	if list == nil {
		t.Fatal("project.pbxproj has no configurations of its own")
	}
	setting := regexp.MustCompile(`(?m)^\t{4}"?([A-Z][A-Za-z0-9_]*(?:\[[^\]]*\])?)"? = "?(.*?)"?;$`)
	settings := map[string]map[string]string{}
	for _, match := range regexp.MustCompile(`([0-9A-F]{24}) /\* (\w+) \*/`).FindAllStringSubmatch(list[1], -1) {
		block := regexp.MustCompile(`(?s)\t\t` + match[1] + ` /\* \w+ \*/ = \{(.*?)\n\t\t\};`).FindStringSubmatch(project)
		if block == nil {
			t.Fatalf("project.pbxproj has no configuration %s", match[2])
		}
		settings[match[2]] = map[string]string{}
		for _, line := range setting.FindAllStringSubmatch(block[1], -1) {
			settings[match[2]][line[1]] = line[2]
		}
	}
	return settings
}

// The words of a setting, the settings in it put in from the innermost.
func phoneGoAppsWords(settings map[string]string, key string) []string {
	inner := regexp.MustCompile(`\$\((\w+)\)`)
	value := settings[key]
	for inner.MatchString(value) {
		value = inner.ReplaceAllStringFunc(value, func(name string) string {
			return settings[name[2:len(name)-1]]
		})
	}
	return strings.Fields(value)
}

func phoneGoAppsHas(words []string, word string) bool {
	for _, each := range words {
		if each == word {
			return true
		}
	}
	return false
}

func TestPhoneGoAppsSwitch(t *testing.T) {
	configurations := phoneGoAppsSettings(t)
	if len(configurations) != 2 {
		t.Fatalf("the project has %d configurations, not Debug and Release", len(configurations))
	}
	for name, settings := range configurations {
		if value := settings[phoneGoAppsSetting]; value != "YES" {
			t.Errorf("%s: %s is %q, but Go apps are on unless a build says otherwise", name, phoneGoAppsSetting, value)
		}
		for _, value := range []string{"YES", "NO"} {
			settings[phoneGoAppsSetting] = value
			isOff := value == "NO"
			flags := phoneGoAppsWords(settings, phoneGoAppsFlags+phoneGoAppsSdk)
			if phoneGoAppsHas(flags, phoneGoAppsOff) != isOff {
				t.Errorf("%s: with %s the phone's code has the flags %v", name, value, flags)
			}
			leftOut := phoneGoAppsWords(settings, phoneGoAppsLeftOut+phoneGoAppsSdk)
			if phoneGoAppsHas(leftOut, "goapp") != isOff || !isOff && len(leftOut) != 0 {
				t.Errorf("%s: with %s the phone's package leaves out %v", name, value, leftOut)
			}
			// what the phone's flags say in place of is still there
			for _, flag := range phoneGoAppsWords(settings, phoneGoAppsFlags) {
				if !phoneGoAppsHas(flags, flag) {
					t.Errorf("%s: the phone lost the flag %s", name, flag)
				}
			}
			mac := append(phoneGoAppsWords(settings, phoneGoAppsFlags), phoneGoAppsWords(settings, phoneGoAppsLeftOut)...)
			if phoneGoAppsHas(mac, phoneGoAppsOff) || phoneGoAppsHas(mac, "goapp") {
				t.Errorf("%s: with %s the Mac changes too: %v", name, value, mac)
			}
		}
	}
}

// Without Go apps the app has no engine for them, and the sdk is told to show
// nothing of them.
func TestPhoneGoAppsOffHasNoEngine(t *testing.T) {
	engines := phoneGoAppsRead(t, "app/network/Shared/Sidecar/Core/SidecarGoAppEngines.swift")
	guarded := regexp.MustCompile(`(?s)^(?://[^\n]*\n|\n)*#if !` + phoneGoAppsOff + `\n.*\n#endif\n$`)
	if !guarded.MatchString(engines) {
		t.Error("SidecarGoAppEngines.swift has code outside its condition")
	}
	connection := phoneGoAppsRead(t, "app/network/Shared/Sidecar/Core/SidecarAppConnection.swift")
	parts := regexp.MustCompile(`(?s)#if ` + phoneGoAppsOff + `\n(.*?)#else\n(.*?)#endif\n`).FindStringSubmatch(connection)
	if parts == nil {
		t.Fatal("SidecarAppConnection.swift doesn't ask for " + phoneGoAppsOff)
	}
	if !strings.Contains(parts[1], "host.setGoAppsHidden(true)") || strings.Contains(parts[1], "Engine(") {
		t.Errorf("without Go apps the sdk is told %q", parts[1])
	}
	if !strings.Contains(parts[2], "host.setGoAppEngine(SidecarGoAppEngineHost())") {
		t.Errorf("with Go apps the sdk is told %q", parts[2])
	}
	if strings.Count(connection, "SidecarGoAppEngineHost") != 1 {
		t.Error("an engine is given outside of the condition")
	}
}
