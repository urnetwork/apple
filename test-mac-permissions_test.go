package main

import (
	"encoding/xml"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// Every permission of the two Mac apps and of the parts inside them, and nothing
// else: what each signature claims, from the entitlements file, and what Xcode
// adds to it from the build settings. App Review asks for the reason of each
// one, so a new permission fails here until it is listed with its reason, and
// with a line for the review notes (the App Store app's).
//
// Of the sandbox's:
//   - files.bookmarks.app-scope: the person picks folders for their agents
//     (Settings > Agents > Folders). Without it the sandbox forgets each folder
//     when the app quits. The direct app also keeps the Applications folder with
//     it, where its updater replaces the app.
//   - ENABLE_USER_SELECTED_FILES: reads and writes only what the person picks in
//     an open or save panel: those folders, an attachment, an exported program.
//   - the two network settings: the app connects out, and accepts connections
//     from the person's own devices and for the local proxy; the tunnel does
//     both, and the split tunnel only connects out.
//   - temporary-exception.files.home-relative-path.read-write, the direct app
//     alone: the one folder of each web browser where it looks for the programs
//     that answer its extensions. The app writes a file there that names its own
//     program, so that URnetwork's extension finds Burner
//     (MacBrowserManifests.swift). The App Store app has none: the person picks
//     the folder.
//
// autofill-credential-provider is Apple's to grant: the person can have Burner
// fill their logins in other apps, once they turn it on in the system's
// settings. The extension that does it has no network at all.
//
// associated-domains is Apple's to grant: links to ur.io alone may open the
// app, and only at a section (test-section-links_test.go).
func TestMacAppsHoldExactlyThesePermissions(t *testing.T) {
	const (
		bookmarks = "com.apple.security.files.bookmarks.app-scope"
		browsers  = "com.apple.security.temporary-exception.files.home-relative-path.read-write"
		groups    = "com.apple.security.application-groups"
		extension = "com.apple.developer.networking.networkextension"
		install   = "com.apple.developer.system-extension.install"
		vpn       = "com.apple.developer.networking.vpn.api"
		sustained = "com.apple.developer.sustained-execution"
		domains   = "com.apple.developer.associated-domains"
		keychain  = "keychain-access-groups"
		autofill  = "com.apple.developer.authentication-services.autofill-credential-provider"

		forMac = "CODE_SIGN_ENTITLEMENTS[sdk=macosx*]"
		only   = "CODE_SIGN_ENTITLEMENTS"

		sandbox  = "ENABLE_APP_SANDBOX"
		incoming = "ENABLE_INCOMING_NETWORK_CONNECTIONS"
		outgoing = "ENABLE_OUTGOING_NETWORK_CONNECTIONS"
		picked   = "ENABLE_USER_SELECTED_FILES"
		// the Block Wizard leaves out the people in the contacts, once the person said yes to the system's question
		contacts = "ENABLE_RESOURCE_ACCESS_CONTACTS"
	)
	storeGroup := []any{"6BGU69Q742.group.network.ur"}
	directGroup := []any{"6BGU69Q742.group.com.bringyour.urnetwork"}
	app := map[string]string{sandbox: "YES", incoming: "YES", outgoing: "YES", picked: "readwrite", contacts: "YES"}
	tunnel := map[string]string{sandbox: "YES", incoming: "YES", outgoing: "YES"}
	splitTunnel := map[string]string{sandbox: "YES", outgoing: "YES"}
	for _, part := range []struct {
		target, setting, file string
		entitlements          map[string]any
		settings              map[string]string
	}{
		{
			target: "URnetwork", setting: forMac, file: "network/network-macOS.entitlements", settings: app,
			entitlements: map[string]any{
				bookmarks:                             true,
				groups:                                storeGroup,
				extension:                             []any{"dns-settings", "packet-tunnel-provider", "dns-proxy", "app-proxy-provider"},
				install:                               true,
				keychain:                              []any{"$(AppIdentifierPrefix)network.ur.tunnel-credentials", "$(AppIdentifierPrefix)network.ur.bittensor-key", "$(AppIdentifierPrefix)network.ur.fill"},
				autofill:                              true,
				"aps-environment":                     "development",
				"com.apple.developer.aps-environment": "development",
				"com.apple.developer.applesignin":     []any{"Default"},
				domains:                               []any{"applinks:ur.io"},
				"com.apple.developer.kernel.increased-memory-limit": true,
				vpn:       []any{"allow-vpn"},
				sustained: true,
			},
		},
		{
			target: "URnetworkVPN", setting: forMac, file: "extension/extension-macOS.entitlements", settings: tunnel,
			entitlements: map[string]any{
				groups:    storeGroup,
				extension: []any{"packet-tunnel-provider", "dns-settings", "dns-proxy"},
				vpn:       []any{"allow-vpn"},
				sustained: true,
				keychain:  []any{"$(AppIdentifierPrefix)network.ur.tunnel-credentials"},
			},
		},
		{
			target: "URnetworkSplitTunnel", setting: only, file: "splittunnel/splittunnel.entitlements", settings: splitTunnel,
			entitlements: map[string]any{groups: storeGroup, extension: []any{"app-proxy-provider"}},
		},
		{
			target: "URnetworkWidgets", setting: forMac, file: "widgets/widgets-macOS.entitlements", settings: map[string]string{sandbox: "YES"},
			entitlements: map[string]any{groups: storeGroup, extension: []any{"packet-tunnel-provider"}},
		},
		{
			target: "URnetworkFill", setting: forMac, file: "fill/fill-macOS.entitlements", settings: map[string]string{sandbox: "YES"},
			entitlements: map[string]any{groups: storeGroup, autofill: true, keychain: []any{"$(AppIdentifierPrefix)network.ur.fill"}},
		},
		{
			target: "URnetworkFillDirect", setting: only, file: "fill/fill-direct.entitlements", settings: map[string]string{sandbox: "YES"},
			entitlements: map[string]any{groups: directGroup, autofill: true, keychain: []any{"$(AppIdentifierPrefix)com.bringyour.urnetwork.fill"}},
		},
		{
			target: "URnetworkDirect", setting: only, file: "network/network-macOS-direct.entitlements", settings: app,
			entitlements: map[string]any{
				bookmarks: true,
				browsers: []any{
					"/Library/Application Support/Google/Chrome/NativeMessagingHosts/",
					"/Library/Application Support/Chromium/NativeMessagingHosts/",
					"/Library/Application Support/Microsoft Edge/NativeMessagingHosts/",
					"/Library/Application Support/BraveSoftware/Brave-Browser/NativeMessagingHosts/",
					"/Library/Application Support/Mozilla/NativeMessagingHosts/",
				},
				domains:   []any{"applinks:ur.io"},
				groups:    directGroup,
				extension: []any{"packet-tunnel-provider-systemextension", "dns-settings", "app-proxy-provider-systemextension"},
				install:   true,
				autofill:  true,
				keychain:  []any{"$(AppIdentifierPrefix)com.bringyour.urnetwork.tunnel-credentials", "$(AppIdentifierPrefix)network.ur.bittensor-key", "$(AppIdentifierPrefix)com.bringyour.urnetwork.fill"},
			},
		},
		{
			target: "URnetworkVPNSystem", setting: only, file: "extension/extension-macOS-sysext.entitlements", settings: tunnel,
			entitlements: map[string]any{groups: directGroup, extension: []any{"packet-tunnel-provider-systemextension"}},
		},
		{
			target: "URnetworkSplitTunnelDirect", setting: only, file: "splittunnel/splittunnel-direct.entitlements", settings: splitTunnel,
			entitlements: map[string]any{groups: directGroup, extension: []any{"app-proxy-provider-systemextension"}},
		},
	} {
		has := readEntitlements(t, filepath.Join(repoRoot(t), "app", filepath.FromSlash(part.file)))
		for key, value := range has {
			if want, ok := part.entitlements[key]; !ok {
				t.Errorf("%s claims a permission that is not in this test's list: %s = %v", part.file, key, value)
			} else if !reflect.DeepEqual(value, want) {
				t.Errorf("%s claims %s = %v, and the list says %v", part.file, key, value, want)
			}
		}
		for key := range part.entitlements {
			if _, ok := has[key]; !ok {
				t.Errorf("%s lacks %s", part.file, key)
			}
		}
		for _, configuration := range []string{"Debug", "Release"} {
			set := targetBuildSettings(t, part.target, configuration)
			if set[part.setting] != part.file {
				t.Errorf("%s %s is signed with %q, not with %q", part.target, configuration, set[part.setting], part.file)
			}
			if granted := grantedBySettings(set); !reflect.DeepEqual(granted, part.settings) {
				t.Errorf("%s %s takes %v from its build settings, and the list says %v", part.target, configuration, granted, part.settings)
			}
		}
	}
	for _, configuration := range []string{"Debug", "Release"} {
		if granted := grantedBySettings(buildSettingsOf(t, `PBXProject "app"`, configuration)); len(granted) != 0 {
			t.Errorf("the project's %s settings give every target %v", configuration, granted)
		}
	}
}

// Where both Mac apps keep the Sidecar's keys: the Keychain group of the app's
// own identifier. The signature has it without an entitlement, so the list above
// doesn't. A tunnel or a widget that named it could read the keys, and an app
// that named it could have it come first, where every other item then lands.
func TestMacAppsKeepSidecarKeysInAGroupOfTheirOwn(t *testing.T) {
	const own = "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)"
	info := readEntitlements(t, filepath.Join(repoRoot(t), "app", "URnetwork-Info.plist"))
	if info["URSidecarKeychainAccessGroup"] != own {
		t.Errorf("the apps keep the Sidecar's keys in %v, not in %s", info["URSidecarKeychainAccessGroup"], own)
	}
	files, err := filepath.Glob(filepath.Join(repoRoot(t), "app", "*", "*.entitlements"))
	if err != nil || len(files) == 0 {
		t.Fatalf("no entitlements file was found: %v", err)
	}
	for _, target := range []string{"URnetwork", "URnetworkDirect"} {
		for _, configuration := range []string{"Debug", "Release"} {
			set := targetBuildSettings(t, target, configuration)
			if set["INFOPLIST_FILE"] != "URnetwork-Info.plist" {
				t.Errorf("%s %s has the Info.plist %q", target, configuration, set["INFOPLIST_FILE"])
			}
			id := set["PRODUCT_BUNDLE_IDENTIFIER"]
			if id == "" || strings.Contains(id, "$(") {
				t.Fatalf("%s %s has the bundle id %q", target, configuration, id)
			}
			for _, file := range files {
				groups, _ := readEntitlements(t, file)["keychain-access-groups"].([]any)
				for _, group := range groups {
					if group == own || group == "$(AppIdentifierPrefix)"+id || strings.Contains(group.(string), "*") {
						t.Errorf("%s names %s, the group of %s's own keys", filepath.Base(file), group, target)
					}
				}
			}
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

// A Mac's own sign-in is sealed under a key in that group: the app opens its
// folder with the sealer, and nothing else in the app or in a part of it opens
// one without, since an unsealing process would write the sign-in in the clear.
// The tunnel's extension opens the folder of its own container.
func TestMacAppsSealTheirSignIn(t *testing.T) {
	opened := map[string]int{}
	for _, root := range []string{"app/network", "app/widgets", "app/extension"} {
		err := filepath.WalkDir(filepath.Join(repoRoot(t), root), func(path string, entry os.DirEntry, err error) error {
			if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return err
			}
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			if n := strings.Count(string(data), "SdkNewNetworkSpaceManager"); 0 < n {
				rel, err := filepath.Rel(repoRoot(t), path)
				if err != nil {
					return err
				}
				opened[filepath.ToSlash(rel)] = n
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	const manager = "app/network/Shared/ViewModels/DeviceManager.swift"
	want := map[string]int{manager: 2, "app/extension/PacketTunnelProvider.swift": 1}
	if !reflect.DeepEqual(opened, want) {
		t.Errorf("space managers are opened in %v, want %v", opened, want)
	}
	data, err := os.ReadFile(filepath.Join(repoRoot(t), manager))
	if err != nil {
		t.Fatal(err)
	}
	fields := strings.Join(strings.Fields(string(data)), " ")
	for _, held := range []string{
		"SdkNewNetworkSpaceManagerWithLocalStateSealer( storagePath, true, LocalStateKeychainSealer.app() ) #else",
		"authArgs.adminRefused = Self.mintsAdminRefused",
	} {
		if !strings.Contains(fields, held) {
			t.Errorf("%s has no %q", manager, held)
		}
	}
}
