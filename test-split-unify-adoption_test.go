package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

// Split tunnel rules are the same on every platform, with the shared logic in
// the sdk (owner 2026-12-21; sdk split_tunnel_*.go): the apps draw the sdk's
// SplitRulesViewController and AppSplitViewController and implement only the
// OS enforcement adapter and their capabilities. The Apple apps kept their
// own copies: the app set derivation (SplitTunnelAppRules), the typed host
// checker (SplitRuleHostInput), the presets (SplitRulePreset), the mode to
// Local/Pin mapping, the rule shapes and the mirror and seed of the rule
// list. This checks the Apple sources hold none of it and reach the sdk's
// instead. Swift cannot be built here, so it reads the sources.
// Run: GOWORK=off go test -count=1 test-split-unify-adoption_test.go

func splitUnifyRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func splitUnifyRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(splitUnifyRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return strings.Join(strings.Fields(string(data)), " ")
}

// The app's own Swift sources (the app, the extensions; not the tests).
func splitUnifySwiftSources(t *testing.T) map[string]string {
	t.Helper()
	root := splitUnifyRoot(t)
	sources := map[string]string{}
	for _, dir := range []string{"app/network", "app/extension", "app/splittunnel"} {
		err := filepath.WalkDir(filepath.Join(root, dir), func(path string, entry fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return nil
			}
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			rel, _ := filepath.Rel(root, path)
			sources[rel] = string(data)
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	return sources
}

func TestSplitRuleLogicIsTheSdks(t *testing.T) {
	root := splitUnifyRoot(t)
	for _, rel := range []string{
		"app/network/Shared/SplitTunnel/SplitTunnelAppRules.swift",
		"app/network/Shared/Utilities/SplitRuleHostInput.swift",
		"app/network/Shared/Utilities/SplitRulePreset.swift",
	} {
		if _, err := os.Stat(filepath.Join(root, rel)); err == nil {
			t.Errorf("%s is back: its logic is the sdk's", rel)
		}
	}
	for rel, source := range splitUnifySwiftSources(t) {
		for _, own := range []string{
			// the app set derivation: the sdk's plan (SplitTunnelEnforcement)
			"SplitTunnelAppRules", "getLocalOverrideAppIds", "getPinnedAppIds",
			// the typed host checker and the presets: the sdk's
			"SplitRuleHostInput", "SplitRulePreset",
			// the mode mapping and the rule shapes: the sdk's builders
			"SplitRuleMode", "toSdkRouteOverride", "SdkNewRouteLocallyOverride", "SdkBlockActionOverrideWithRoute",
			"SdkBlockActionOverride()", "SdkRouteOverride()", "SdkBlockOverride()",
		} {
			if strings.Contains(source, own) {
				t.Errorf("%s keeps the app's own rule logic (%s)", rel, own)
			}
		}
	}
}

func TestSplitRulesScreensDrawTheSdkViewControllers(t *testing.T) {
	rules := splitUnifyRead(t, "app/network/Shared/ViewModels/SplitRulesStore.swift")
	for _, want := range []string{
		"device.openSplitRulesViewController()",
		"viewController.setCapabilities(SplitTunnelPlatform.capabilities())",
		"SdkValidateSplitRuleHost(raw, arrayToStringList(existing))",
		"viewController.applyPreset(presetId)",
	} {
		if !strings.Contains(rules, want) {
			t.Errorf("SplitRulesStore lacks %q", want)
		}
	}
	apps := splitUnifyRead(t, "app/network/Shared/ViewModels/AppSplitStore.swift")
	for _, want := range []string{
		"device.openAppSplitViewController()",
		"viewController.setCapabilities(SplitTunnelPlatform.capabilities())",
		"viewController.setInstalledApps(",
		"viewController.setAppMode(appId, mode: mode)",
	} {
		if !strings.Contains(apps, want) {
			t.Errorf("AppSplitStore lacks %q", want)
		}
	}
	// what the platform can enforce: the sdk's matrix, by platform and macOS
	// version
	if !strings.Contains(rules, "SdkNewSplitTunnelCapabilities( SdkSplitPlatformMacos, ProcessInfo.processInfo.operatingSystemVersion.majorVersion )") ||
		!strings.Contains(rules, "SdkNewSplitTunnelCapabilities(SdkSplitPlatformIos, 0)") {
		t.Error("the capabilities are not the sdk's for macOS and iOS")
	}
}

// macOS: the proxy's excluded apps are the sdk plan's bypass apps, from the
// sdk's enforcement, never a set the app derives.
func TestSplitTunnelProxyFollowsTheSdkPlan(t *testing.T) {
	follower := splitUnifyRead(t, "app/network/Shared/SplitTunnel/SplitTunnelEnforcementFollower.swift")
	for _, want := range []string{
		"device.openSplitTunnelEnforcement()",
		"enforcement.setCapabilities(SplitTunnelPlatform.capabilities())",
		"enforcement.setAdapter(adapter)",
		"let bypassAppIds = Self.strings(plan.bypassAppIds)",
		"proxyController?.setExcludedApps(bypassAppIds)",
	} {
		if !strings.Contains(follower, want) {
			t.Errorf("SplitTunnelEnforcementFollower lacks %q", want)
		}
	}
	app := splitUnifyRead(t, "app/network/NetworkApp.swift")
	if !strings.Contains(app, "splitTunnelEnforcementFollower.setup( deviceManager: deviceManager, proxyController: splitTunnelProxyController )") {
		t.Error("the app does not follow the sdk's plan")
	}
}

// The rules are migrated into the sdk's model before the device reads them,
// and the app no longer seeds the device from a mirror of its own (the sdk's
// DeviceRemote queues and saves the app's copy).
func TestSplitRulesMigrateBeforeTheDevice(t *testing.T) {
	manager := splitUnifyRead(t, "app/network/Shared/ViewModels/DeviceManager.swift")
	migrate := strings.Index(manager, "try localState.migrateSplitTunnelRules(SplitTunnelPlatform.capabilities(), legacyBypassAppIds: nil)")
	create := strings.Index(manager, "let newDevice = SdkNewDeviceRemoteWithDefaults(")
	if migrate < 0 || create < 0 || create < migrate {
		t.Fatalf("the rules are not migrated before the device is made (migrate %d, create %d)", migrate, create)
	}
	if strings.Contains(manager, "device.setBlockActionOverrides(") {
		t.Error("DeviceManager still seeds the device's rules itself")
	}
	store := splitUnifyRead(t, "app/network/Shared/ViewModels/BlockActionsStore.swift")
	for _, own := range []string{"setBlockActionOverrides", "getBlockActionOverrides", "canCreateRule"} {
		if strings.Contains(store, own) {
			t.Errorf("BlockActionsStore still mirrors or gates the rules (%s)", own)
		}
	}
}
