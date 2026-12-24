package main

import (
	"encoding/xml"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// Every permission of the two Mac apps, and nothing else: what their signature
// claims, from the entitlements file, and what Xcode adds to it from the build
// settings. App Review asks for the reason of each one, so a new permission
// fails here until it is listed with its reason, and with a line for the review
// notes (the App Store app's).
//
// Of the sandbox's:
//   - files.bookmarks.app-scope: the person picks folders for their agents
//     (Settings > Agents > Folders). Without it the sandbox forgets each folder
//     when the app quits. The direct app also keeps the Applications folder with
//     it, where its updater replaces the app.
//   - ENABLE_USER_SELECTED_FILES: reads and writes only what the person picks in
//     an open or save panel: those folders, an attachment, an exported program.
//   - the two network settings: the app connects out, and accepts connections
//     from the person's own devices and for the local proxy.
func TestMacAppsHoldExactlyThesePermissions(t *testing.T) {
	const (
		bookmarks = "com.apple.security.files.bookmarks.app-scope"
		groups    = "com.apple.security.application-groups"
		extension = "com.apple.developer.networking.networkextension"
		install   = "com.apple.developer.system-extension.install"
		keychain  = "keychain-access-groups"
	)
	settings := map[string]string{
		"ENABLE_APP_SANDBOX":                  "YES",
		"ENABLE_INCOMING_NETWORK_CONNECTIONS": "YES",
		"ENABLE_OUTGOING_NETWORK_CONNECTIONS": "YES",
		"ENABLE_USER_SELECTED_FILES":          "readwrite",
	}
	for _, app := range []struct {
		target, setting, file string
		entitlements          map[string]any
	}{
		{
			target: "URnetwork", setting: "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]", file: "network-macOS.entitlements",
			entitlements: map[string]any{
				bookmarks:                             true,
				groups:                                []any{"6BGU69Q742.group.network.ur"},
				extension:                             []any{"dns-settings", "packet-tunnel-provider", "dns-proxy", "app-proxy-provider"},
				install:                               true,
				keychain:                              []any{"$(AppIdentifierPrefix)network.ur.tunnel-credentials", "$(AppIdentifierPrefix)network.ur.bittensor-key"},
				"aps-environment":                     "development",
				"com.apple.developer.aps-environment": "development",
				"com.apple.developer.applesignin":     []any{"Default"},
				"com.apple.developer.kernel.increased-memory-limit": true,
				"com.apple.developer.networking.vpn.api":            []any{"allow-vpn"},
				"com.apple.developer.sustained-execution":           true,
			},
		},
		{
			target: "URnetworkDirect", setting: "CODE_SIGN_ENTITLEMENTS", file: "network-macOS-direct.entitlements",
			entitlements: map[string]any{
				bookmarks: true,
				groups:    []any{"6BGU69Q742.group.com.bringyour.urnetwork"},
				extension: []any{"packet-tunnel-provider-systemextension", "dns-settings", "app-proxy-provider-systemextension"},
				install:   true,
				keychain:  []any{"$(AppIdentifierPrefix)com.bringyour.urnetwork.tunnel-credentials", "$(AppIdentifierPrefix)network.ur.bittensor-key"},
			},
		},
	} {
		has := readEntitlements(t, filepath.Join(repoRoot(t), "app", "network", app.file))
		for key, value := range has {
			if want, ok := app.entitlements[key]; !ok {
				t.Errorf("%s claims a permission that is not in this test's list: %s = %v", app.file, key, value)
			} else if !reflect.DeepEqual(value, want) {
				t.Errorf("%s claims %s = %v, and the list says %v", app.file, key, value, want)
			}
		}
		for key := range app.entitlements {
			if _, ok := has[key]; !ok {
				t.Errorf("%s lacks %s", app.file, key)
			}
		}
		for _, configuration := range []string{"Debug", "Release"} {
			set := targetBuildSettings(t, app.target, configuration)
			if want := "network/" + app.file; set[app.setting] != want {
				t.Errorf("%s %s is signed with %q, not with %q", app.target, configuration, set[app.setting], want)
			}
			if granted := grantedBySettings(set); !reflect.DeepEqual(granted, settings) {
				t.Errorf("%s %s takes %v from its build settings, and the list says %v", app.target, configuration, granted, settings)
			}
		}
	}
	for _, configuration := range []string{"Debug", "Release"} {
		if granted := grantedBySettings(buildSettingsOf(t, `PBXProject "app"`, configuration)); len(granted) != 0 {
			t.Errorf("the project's %s settings give every target %v", configuration, granted)
		}
	}
}

// A property list's node: its own name, its text, and what is in it.
type plistNode struct {
	XMLName xml.Name
	Text    string      `xml:",chardata"`
	Nodes   []plistNode `xml:",any"`
}

// An entitlements file, read without plutil so that the test runs on any
// machine. It takes the kinds of values these files have and refuses others.
func readEntitlements(t *testing.T, path string) map[string]any {
	t.Helper()
	file, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	var plist plistNode
	if err := xml.Unmarshal(file, &plist); err != nil {
		t.Fatalf("%s is not a well-formed plist: %v", path, err)
	}
	if len(plist.Nodes) != 1 || plist.Nodes[0].XMLName.Local != "dict" {
		t.Fatalf("%s is not one dictionary", path)
	}
	return plistValue(t, path, plist.Nodes[0]).(map[string]any)
}

func plistValue(t *testing.T, path string, node plistNode) any {
	t.Helper()
	switch node.XMLName.Local {
	case "true":
		return true
	case "false":
		return false
	case "string":
		return node.Text
	case "array":
		items := []any{}
		for _, item := range node.Nodes {
			items = append(items, plistValue(t, path, item))
		}
		return items
	case "dict":
		object := map[string]any{}
		if len(node.Nodes)%2 != 0 {
			t.Fatalf("%s has a key without a value", path)
		}
		for i := 0; i < len(node.Nodes); i += 2 {
			key := node.Nodes[i]
			if _, twice := object[key.Text]; key.XMLName.Local != "key" || twice {
				t.Fatalf("%s has no key, or the same one twice, at %q", path, key.Text)
			}
			object[key.Text] = plistValue(t, path, node.Nodes[i+1])
		}
		return object
	}
	t.Fatalf("%s has a value of a kind this test doesn't read: %s", path, node.XMLName.Local)
	return nil
}

// The build settings that add a permission to the signature: the sandbox's
// switches and the hardened runtime's exceptions, those that aren't off.
func grantedBySettings(settings map[string]string) map[string]string {
	granted := map[string]string{}
	for key, value := range settings {
		// a setting may name an sdk or an architecture: SETTING[sdk=macosx*]
		name, _, _ := strings.Cut(key, "[")
		permission := name == "ENABLE_APP_SANDBOX" || name == "ENABLE_USER_SELECTED_FILES" || name == "AUTOMATION_APPLE_EVENTS" ||
			strings.HasPrefix(name, "ENABLE_FILE_ACCESS_") || strings.HasPrefix(name, "ENABLE_RESOURCE_ACCESS_") ||
			strings.HasSuffix(name, "_NETWORK_CONNECTIONS") || strings.HasPrefix(name, "RUNTIME_EXCEPTION_")
		if permission && value != "NO" && value != "" {
			granted[key] = value
		}
	}
	return granted
}
