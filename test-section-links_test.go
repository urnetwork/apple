// Links that open the app at Burner, the Bot, Support or Account: urnetwork://open/burner and https://ur.io/app/burner.
// Which address means what is the sdk's rule (SidecarShellSectionForAddress, tested there). Swift can't be run here, so
// this reads the source for the app's part: both systems' windows ask that rule before they hand an unknown address to
// Google's sign-in, nothing prints it, and the three apps claim ur.io's links and no other host's.
package main

import (
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

func TestSectionLinksOpenOnBothSystems(t *testing.T) {
	_, sourcePath, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	read := func(name string) string {
		t.Helper()
		content, err := os.ReadFile(filepath.Join(filepath.Dir(sourcePath), "app", name))
		if err != nil {
			t.Fatal(err)
		}
		return string(content)
	}

	windows := strings.Split(read("network/NetworkApp.swift"), ".onOpenURL { url in")[1:]
	if len(windows) != 2 {
		t.Fatalf("NetworkApp.swift: %d places receive an address, not one for each system", len(windows))
	}
	for i, window := range windows {
		handler, _, _ := strings.Cut(window, "GIDSignIn.sharedInstance.handle(url)")
		asks := strings.Index(handler, "let sectionId = SidecarSectionLink.section(of: url)")
		opens := strings.Index(handler, "deepLinkRouter.openSection(sectionId)")
		if asks < 0 || opens < asks {
			t.Errorf("NetworkApp.swift: place %d does not open the section an address means", i+1)
		}
		if regexp.MustCompile(`\b(print|NSLog|os_log)\(|[lL]ogger\.`).MatchString(handler) {
			t.Errorf("NetworkApp.swift: place %d prints while it holds an address", i+1)
		}
	}

	if info := read("URnetwork-Info.plist"); !strings.Contains(info, "<string>urnetwork</string>") {
		t.Error("URnetwork-Info.plist: the app no longer has its own scheme")
	}
}

// iPhone and iPad, the Mac App Store and the Mac download. Which of ur.io's addresses open the app is in the site's
// apple-app-site-association. ?mode=developer is for a development build alone, and the App Store takes none with it.
func TestTheAppsClaimLinksOfUrIoAlone(t *testing.T) {
	files, err := filepath.Glob(filepath.Join(repoRoot(t), "app", "*", "*.entitlements"))
	if err != nil {
		t.Fatal(err)
	}
	claiming := 0
	for _, file := range files {
		claimed, claims := readEntitlements(t, file)["com.apple.developer.associated-domains"]
		switch name := filepath.Base(file); name {
		case "network.entitlements", "network-macOS.entitlements", "network-macOS-direct.entitlements":
			claiming++
			if !reflect.DeepEqual(claimed, []any{"applinks:ur.io"}) {
				t.Errorf("%s claims %v, not applinks:ur.io alone", name, claimed)
			}
		default:
			if claims {
				t.Errorf("%s claims %v, and only the apps open links", name, claimed)
			}
		}
	}
	if claiming != 3 {
		t.Errorf("%d of the three apps' entitlements files were found", claiming)
	}
}
