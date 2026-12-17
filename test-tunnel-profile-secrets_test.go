package main

import (
	"context"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"time"
)

// The tunnel's VPN profile carries no secret (owner, 2026-12-17: "Confirm,
// then move to Keychain"). macOS keeps every VPN profile, providerConfiguration
// included, in /Library/Preferences/com.apple.networkextension.plist, which
// every local user can read (0644). Until 2026-12-17 the app put the sign-in
// token (by_jwt), the private key of the rpc server the extension presents
// (rpc_server_pem), the app provider's identity (client_identity) and the
// network space (network_space, with the user's private extender secret, VLESS
// id and connection region) there, and refreshed the token in it at every
// rotation.
//
// The secrets are kept in the keychain now (TunnelProfileSecrets.swift): the
// app and its extension share a data protection keychain item, and the
// direct-download system extension, which runs as root, keeps what the app
// hands over in the System keychain. An earlier build's profile is migrated
// at launch.
//
// The driver runs the production split (TunnelProfileSecrets.swift, with the
// profile owner of TunnelIntentStore.swift) on synthetic values and serializes
// the profile as a property list, as macOS writes it: no secret key or value
// may be in it. VPNManager, the extension and DeviceManager need the SDK and
// NetworkExtension and no Xcode runs here, so how they use the split is read
// from the source, every app and widget source for the writes.
// UR_TUNNEL_PROFILE_SECRETS_SOURCE_ROOT runs the same checks against another
// source tree (the tree before the fix fails them).
// Run: GOWORK=off go test -count=1 test-tunnel-profile-secrets_test.go

func tunnelSecretsRoots(t *testing.T) (repository string, root string) {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	repository = filepath.Dir(source)
	root = repository
	if alternate := os.Getenv("UR_TUNNEL_PROFILE_SECRETS_SOURCE_ROOT"); alternate != "" {
		root = alternate
	}
	return repository, root
}

func tunnelSecretsRead(t *testing.T, rel string) string {
	t.Helper()
	_, root := tunnelSecretsRoots(t)
	data, err := os.ReadFile(filepath.Join(root, rel))
	if err != nil {
		t.Fatalf("%s: %v", rel, err)
	}
	return string(data)
}

// Builds the driver against the production split and runs `scenario` in a
// bounded process group of its own.
func runTunnelSecretsScenario(t *testing.T, scenario string, checks int) {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the tunnel profile checks need the Apple toolchain")
	}
	repository, root := tunnelSecretsRoots(t)
	split := filepath.Join(root, "app/network/Shared/TunnelProfileSecrets.swift")
	if _, err := os.Stat(split); err != nil {
		t.Fatalf("no split of the provider configuration in %s: the profile carries the secrets (%v)", root, err)
	}
	temporary := t.TempDir()
	run := func(name string, args ...string) (string, error) {
		ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
		defer cancel()
		command := exec.CommandContext(ctx, name, args...)
		command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
		command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
		command.WaitDelay = 5 * time.Second
		output, err := command.CombinedOutput()
		return string(output), err
	}
	binary := filepath.Join(temporary, "tunnel-profile-secrets")
	if output, err := run("/usr/bin/swiftc", "-swift-version", "5", "-j", "2", "-num-threads", "2",
		"-module-cache-path", filepath.Join(temporary, "module-cache"),
		split,
		filepath.Join(root, "app/network/Shared/Widgets/TunnelIntentStore.swift"),
		filepath.Join(root, "app/network/Shared/DiagnosticsLogContract.swift"),
		filepath.Join(repository, "tests/native/tunnel-profile-secrets/main.swift"),
		"-o", binary); err != nil {
		t.Fatalf("the driver did not build: %v\n%s", err, output)
	}
	output, err := run(binary, scenario)
	passed := fmt.Sprintf("tunnel profile secrets, %s: %d checks passed", scenario, checks)
	if err != nil || !strings.Contains(output, passed) {
		t.Fatalf("tunnel profile checks of %s failed: %v\n%s", scenario, err, output)
	}
	t.Log(strings.TrimSpace(output))
}

// The profile of a session carries no secret, by key or by value, and a start
// reads every value it read before from the profile and the kept secrets.
func TestTunnelProfileCarriesNoSecret(t *testing.T) {
	runTunnelSecretsScenario(t, "profile", 12)
}

// The kept secrets are read back only whole and of this version, and the
// direct-download handover reaches only its own instance's start.
func TestTunnelSecretsKeptAndHandedOver(t *testing.T) {
	runTunnelSecretsScenario(t, "store", 10)
}

// The controls record their intents for the profile's account without the
// token it was read from.
func TestTunnelProfileOwnerWithoutToken(t *testing.T) {
	runTunnelSecretsScenario(t, "owner", 4)
}

// The code of a swift source with comments blanked (offsets kept), so a key
// named in a comment is not a write.
func tunnelSecretsCode(source string) string {
	code := []byte(source)
	lineComment := regexp.MustCompile(`//[^\n]*`)
	for _, match := range lineComment.FindAllStringIndex(source, -1) {
		// a // inside a string literal on the line (a url) is rare in these
		// sources; the key patterns below need the quotes anyway
		for i := match[0]; i < match[1]; i += 1 {
			code[i] = ' '
		}
	}
	blockComment := regexp.MustCompile(`(?s)/\*.*?\*/`)
	for _, match := range blockComment.FindAllStringIndex(string(code), -1) {
		for i := match[0]; i < match[1]; i += 1 {
			if code[i] != '\n' {
				code[i] = ' '
			}
		}
	}
	return string(code)
}

// A write of a secret key into a dictionary: a literal entry, or a subscript
// assignment by the literal or a key constant.
var tunnelSecretsWrite = regexp.MustCompile(
	`"(?:by_jwt|rpc_server_pem|client_identity|network_space)"\s*:` +
		`|\[\s*(?:"(?:by_jwt|rpc_server_pem|client_identity|network_space)"|[A-Za-z_.]*(?:byJwtKey|rpcServerPemKey|clientIdentityKey|clientIdentityConfigurationKey|networkSpaceKey))\s*\]\s*=[^=]`)

// No app or widget source writes a secret into a provider configuration but
// the split itself: the profile is built without them.
func TestNoAppSourceWritesASecretIntoTheProfile(t *testing.T) {
	_, root := tunnelSecretsRoots(t)
	writes := []string{}
	walked := 0
	for _, dir := range []string{"app/network", "app/widgets"} {
		err := filepath.WalkDir(filepath.Join(root, dir), func(path string, entry fs.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return nil
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return err
			}
			walked += 1
			if rel == "app/network/Shared/TunnelProfileSecrets.swift" {
				return nil
			}
			code := tunnelSecretsCode(tunnelSecretsRead(t, rel))
			for _, match := range tunnelSecretsWrite.FindAllStringIndex(code, -1) {
				line := strings.Count(code[:match[0]], "\n") + 1
				writes = append(writes, fmt.Sprintf("%s:%d: %s", rel, line, strings.TrimSpace(code[match[0]:match[1]])))
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	if walked < 100 {
		t.Fatalf("walked %d app sources: the walk is broken", walked)
	}
	if 0 < len(writes) {
		t.Fatalf("app code writes a secret into a provider configuration, which macOS keeps in a file every local user can read:\n%s",
			strings.Join(writes, "\n"))
	}
}

// Every profile the app saves is a split's profile, its secrets kept first;
// an earlier build's profile loses them at launch, a sign-out clears them,
// and the extension reads them back at a start.
func TestTunnelSecretsKeptBeforeTheProfileIsSaved(t *testing.T) {
	vpnManager := tunnelSecretsCode(tunnelSecretsRead(t, "app/network/Shared/ViewModels/VPNManager.swift"))
	assignment := regexp.MustCompile(`\.providerConfiguration\s*=\s*([^\n]+)`)
	assigned := assignment.FindAllStringSubmatch(vpnManager, -1)
	if len(assigned) == 0 {
		t.Fatal("VPNManager saves no provider configuration: the check is broken")
	}
	for _, match := range assigned {
		value := strings.TrimSpace(match[1])
		if value != "providerConfiguration.profile" && value != "profile" {
			t.Errorf("VPNManager saves a provider configuration that is not a split's profile: %s", strings.TrimSpace(match[0]))
		}
	}
	for _, want := range []string{
		"var profile = TunnelProfileSecrets.profileConfiguration(",
		"TunnelProfileSecretStore.save(secrets)",
		"TunnelProfileSecretStore.saveIfMissing(secrets)",
		"TunnelProfileSecretStore.saveByJwt(",
	} {
		if !strings.Contains(vpnManager, want) {
			t.Errorf("VPNManager lacks %s", want)
		}
	}
	// both saves keep the secrets before the profile
	for _, operation := range []string{`"start.saveToPreferences"`, `"start.reconfigureInPlace.saveToPreferences"`} {
		save := strings.Index(vpnManager, "operation: "+operation)
		if save < 0 {
			t.Fatalf("VPNManager has no %s", operation)
		}
		keep := strings.LastIndex(vpnManager[:save], "self.keepTunnelSecrets(providerConfiguration.secrets)")
		assign := strings.LastIndex(vpnManager[:save], ".providerConfiguration = providerConfiguration.profile")
		if keep < 0 || assign < 0 || keep < assign {
			t.Errorf("the %s save does not keep the secrets after the profile is built and before it is saved", operation)
		}
	}

	deviceManager := tunnelSecretsCode(tunnelSecretsRead(t, "app/network/Shared/ViewModels/DeviceManager.swift"))
	for _, want := range []string{"VPNManager.removeProfileSecrets()", "TunnelProfileSecretStore.clear()"} {
		if !strings.Contains(deviceManager, want) {
			t.Errorf("DeviceManager lacks %s", want)
		}
	}

	provider := tunnelSecretsCode(tunnelSecretsRead(t, "app/extension/PacketTunnelProvider.swift"))
	start := regexp.MustCompile(`(?s)override func startTunnel\(.*?\n    \}\n`).FindString(provider)
	if !strings.Contains(start, "TunnelProfileSecretStore.startConfiguration(") {
		t.Error("the extension's start does not read the secrets the profile no longer carries")
	}
	restart := regexp.MustCompile(`(?s)private func restartSessionInPlace\(.*?\n    \}\n`).FindString(provider)
	if !strings.Contains(restart, "TunnelProfileSecretStore.startConfiguration(") {
		t.Error("the extension's in-place restart does not keep the secrets it is handed")
	}
	for _, want := range []string{"TunnelProfileSecretStore.keepRpcServerPem(", "TunnelProfileSecretStore.clear()", "TunnelProfileSecretStore.keepByJwt("} {
		if !strings.Contains(provider, want) {
			t.Errorf("the extension lacks %s", want)
		}
	}
}

// The stores: the app's and the app extension's item is in the data
// protection keychain, in the access group only the app and its extension
// have, on this device only; the system extension's is in the System
// keychain, named by its path.
func TestTunnelSecretStoresStayPrivate(t *testing.T) {
	app := tunnelSecretsCode(tunnelSecretsRead(t, "app/network/Shared/ViewModels/TunnelProfileSecretStore.swift"))
	extension := tunnelSecretsCode(tunnelSecretsRead(t, "app/extension/TunnelProfileSecretStore.swift"))
	for name, code := range map[string]string{"app": app, "extension": extension} {
		for _, want := range []string{
			"kSecAttrAccessGroup as String: accessGroup",
			"kSecUseDataProtectionKeychain as String] = true",
			"kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly",
			`"URSharedKeychainAccessGroup"`,
		} {
			if name == "app" {
				want = strings.Replace(want, "kSecUseDataProtectionKeychain as String] = true", "kSecUseDataProtectionKeychain as String: true", 1)
				want = strings.Replace(want, `"URSharedKeychainAccessGroup"`, `accessGroupInfoKey = "URSharedKeychainAccessGroup"`, 1)
			} else {
				want = strings.Replace(want, "kSecAttrAccessGroup as String: accessGroup", "kSecAttrAccessGroup as String] = accessGroup", 1)
			}
			if !strings.Contains(code, want) {
				t.Errorf("the %s store lacks %s", name, want)
			}
		}
	}
	for _, want := range []string{
		"#if DIRECT_DOWNLOAD && os(macOS)",
		`SecKeychainOpen("/Library/Keychains/System.keychain"`,
		"kSecUseKeychain as String] = systemKeychain",
		"kSecMatchSearchList as String] = [systemKeychain]",
	} {
		if !strings.Contains(extension, want) {
			t.Errorf("the system extension's store lacks %s", want)
		}
	}
}
