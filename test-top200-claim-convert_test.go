package main

import (
	"context"
	"encoding/json"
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

// The one-tap Top 200 claim and Convert to TAO in the Apple app: what the app
// does around the sdk, which decides every step (SnFleetClaimViewController,
// BittensorConvertViewController). The production sources run natively against a
// synthetic URnetworkSdk (tests/native/top200-claim, with the payout key's of
// tests/native/bittensor-seam), an in-memory keychain and an in-memory
// notification center, one scenario per process: nothing reaches securityd or
// the user's notifications, and the keys are generated. No Xcode runs here, so
// the screens and the app's wiring are read from the source.
// Run: GOWORK=off go test -count=1 test-top200-claim-convert_test.go

const (
	oneTapSpotClaimDir   = "app/network/Main/Account/Earnings/Top200Claim"
	oneTapSpotConvertDir = "app/network/Main/Account/Earnings/BittensorConvert"
)

func oneTapSpotRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

// A Swift source with its comments gone and every run of white space one space.
func oneTapSpotCode(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(oneTapSpotRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	lines := []string{}
	for _, line := range strings.Split(string(data), "\n") {
		if strings.HasPrefix(strings.TrimSpace(line), "//") {
			continue
		}
		if i := strings.Index(line, " // "); i >= 0 {
			line = line[:i]
		}
		lines = append(lines, line)
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// Every Swift source under `dirs`, by its path from the repository.
func oneTapSpotSources(t *testing.T, dirs ...string) map[string]string {
	t.Helper()
	root := oneTapSpotRoot(t)
	sources := map[string]string{}
	for _, dir := range dirs {
		err := filepath.WalkDir(filepath.Join(root, dir), func(path string, entry fs.DirEntry, err error) error {
			if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
				return err
			}
			rel, err := filepath.Rel(root, path)
			if err != nil {
				return err
			}
			sources[filepath.ToSlash(rel)] = oneTapSpotCode(t, rel)
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	if len(sources) == 0 {
		t.Fatalf("no Swift source under %v", dirs)
	}
	return sources
}

// Runs `name` in its own bounded process group, with a home of its own so the
// notes stay in the test's directory.
func oneTapSpotRun(t *testing.T, temporary string, name string, args ...string) (string, error) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	home := filepath.Join(temporary, "home")
	if err := os.MkdirAll(home, 0o700); err != nil {
		t.Fatal(err)
	}
	command := exec.CommandContext(ctx, name, args...)
	command.Env = append(os.Environ(), "HOME="+home, "CFFIXED_USER_HOME="+home)
	command.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	command.Cancel = func() error { return syscall.Kill(-command.Process.Pid, syscall.SIGTERM) }
	command.WaitDelay = 5 * time.Second
	output, err := command.CombinedOutput()
	return string(output), err
}

// The driver: the production sources, and the synthetic sdk as the module they
// import.
func oneTapSpotDriver(t *testing.T, temporary string) string {
	t.Helper()
	if runtime.GOOS != "darwin" {
		t.Fatal("the claim's native checks need the Apple toolchain")
	}
	root := oneTapSpotRoot(t)
	compile := func(args ...string) {
		t.Helper()
		args = append([]string{"-swift-version", "5", "-j", "2", "-num-threads", "2",
			"-module-cache-path", filepath.Join(temporary, "module-cache")}, args...)
		if output, err := oneTapSpotRun(t, temporary, "/usr/bin/swiftc", args...); err != nil {
			t.Fatalf("swiftc failed: %v\n%s", err, output)
		}
	}
	fixtures := filepath.Join(root, "tests/native/top200-claim")
	compile("-emit-library", "-emit-module", "-module-name", "URnetworkSdk",
		"-emit-module-path", filepath.Join(temporary, "URnetworkSdk.swiftmodule"),
		filepath.Join(root, "tests/native/bittensor-seam/URnetworkSdk.swift"),
		filepath.Join(fixtures, "URnetworkSdkClaim.swift"),
		"-o", filepath.Join(temporary, "libURnetworkSdk.dylib"))
	binary := filepath.Join(temporary, "top200-claim")
	args := []string{"-I", temporary}
	for _, rel := range []string{
		"app/network/Main/Account/Earnings/BittensorKey/BittensorLocalKeyStore.swift",
		oneTapSpotClaimDir + "/SnFleetSpotKeyStore.swift",
		oneTapSpotClaimDir + "/Top200ClaimSeam.swift",
		oneTapSpotClaimDir + "/Top200ClaimText.swift",
		oneTapSpotClaimDir + "/Top200ClaimNotice.swift",
		oneTapSpotClaimDir + "/Top200ClaimStore.swift",
		oneTapSpotConvertDir + "/BittensorConvertSeam.swift",
		oneTapSpotConvertDir + "/BittensorConvertModel.swift",
		oneTapSpotConvertDir + "/BittensorConvertText.swift",
	} {
		args = append(args, filepath.Join(root, rel))
	}
	args = append(args, filepath.Join(fixtures, "main.swift"),
		"-L", temporary, "-lURnetworkSdk", "-Xlinker", "-rpath", "-Xlinker", temporary,
		"-o", binary)
	compile(args...)
	return binary
}

// Each scenario of the driver passes all of its checks: the spot key's store,
// a keychain that can't be read, the one notification, the app's one claim, and
// the conversion's amount field.
func TestTop200ClaimNativeScenarios(t *testing.T) {
	temporary := t.TempDir()
	binary := oneTapSpotDriver(t, temporary)
	for _, scenario := range []string{"store", "unreadable", "notice", "claim", "convert"} {
		t.Run(scenario, func(t *testing.T) {
			output, err := oneTapSpotRun(t, temporary, binary, scenario)
			passed := regexp.MustCompile(`top200 claim, ` + scenario + `: [1-9][0-9]* checks passed`)
			if err != nil || !passed.MatchString(output) {
				t.Fatalf("%v\n%s", err, output)
			}
		})
	}
}

// What an id the sdk names says: the localizations repo's English source, as
// the catalog has it, and the arguments the driver's snapshot fills in, in
// order.
var oneTapSpotTexts = []struct {
	id     string
	source string
	args   []string
}{
	{"claim:top200", "Top 200", nil},
	{"claim:earnings_top200_claiming_soon", "Claiming opens soon", nil},
	{"claim:earnings_top200_claiming_soon_body", "We'll let you know when you can claim your spot. A claimed fleet that ranks 201 or lower earns nothing.", nil},
	{"claim:top200_claim_owner_title", "Ask the network owner", nil},
	{"claim:top200_claim_owner_body", "Only the network owner can claim a spot. If that's you, sign in as the owner.", nil},
	{"claim:top200_claim_no_payout_title", "Set up payouts first", nil},
	{"claim:top200_claim_no_payout_body", "A spot needs a payout key, and your network doesn't have one yet.", nil},
	{"claim:top200_claim_not_yet_title", "Not ready to claim", nil},
	{"claim:top200_claim_not_yet_body", "You can claim while your network is measured and projected in the top 200. The leaderboard shows where it stands.", nil},
	{"claim:claim_your_spot", "Claim your spot", nil},
	{"claim:top200_claim_ready_body", "One tap claims a spot for your whole network. URnetwork picks the devices that add score. They leave the pool when the spot starts, and the rest stay in it. Open the app again a day or more later to finish.", nil},
	{"claim:top200_claim_ready_cost", "Registering costs a little TAO and isn't refunded. If your key has too little TAO, the app converts some of its SN25α, or URnetwork may cover the cost once. The app asks before it converts all your SN25α.", nil},
	{"claim:top200_claim_ready_cost_wallet", "Registering costs a little TAO and isn't refunded. You'll sign one message in your wallet, then run one btcli command on a computer.", nil},
	{"claim:leaderboard_protocol_claim_warning", "A claimed fleet that ranks 201 or lower earns nothing.", nil},
	{"claim:top200_claim_again_title", "You lost your spot", nil},
	{"claim:top200_claim_again_body", "Another miner's registration replaced yours. Claiming again pays the registration cost again, and it isn't refunded.", nil},
	{"claim:top200_claim_new_key_title", "Approve new payout key", nil},
	{"claim:top200_claim_new_key_body", "Your network's payout key changed. One tap lets the new key keep this spot going. Anything the spot earns still goes to the earlier key.", nil},
	{"claim:top200_claim_wallet_sign_title", "Approve in your wallet", nil},
	{"claim:top200_claim_wallet_sign_body", "Sign one message with the wallet that holds your payout key. It approves this device's key for the spot and moves no funds.", nil},
	{"claim:top200_claim_wallet_register_title", "Register from a computer", nil},
	{"claim:top200_claim_wallet_register_body", "Run this btcli command on the computer that holds your payout key. It costs about %@ TAO, which isn't refunded. The app goes on by itself once it's registered.", []string{"AMOUNT"}},
	{"claim:top200_claim_window_title", "Registering opens later", nil},
	{"claim:top200_claim_window_body", "Open the app after %@ and it goes on by itself. Registering earlier could lose the spot before it starts. The registration cost isn't paid yet.", []string{"@111"}},
	{"claim:top200_claim_cost_title", "Waiting for lower cost", nil},
	{"claim:top200_claim_cost_body", "Registering costs more than usual right now. It usually drops within hours, and the app goes on by itself while it's open.", nil},
	{"claim:top200_claim_top_up_title", "Waiting for the TAO", nil},
	{"claim:top200_claim_top_up_body", "URnetwork is covering the registration cost. This can take up to an hour.", nil},
	{"claim:top200_claim_convert_all_title", "Convert all your SN25α?", nil},
	{"claim:top200_claim_convert_all_body", "Registering needs TAO, and your SN25α balance is too small to convert only part of it. The app would convert all %@ into about %@. Registering uses part of that, and the rest stays on your key. Or send about %@ TAO to the address below, then open this screen again.", []string{"SOLD", "RECEIVED", "AMOUNT"}},
	{"claim:top200_claim_needs_device_title", "No device ready yet", nil},
	{"claim:top200_claim_needs_device_update", "None of your devices can join the spot yet. Update URnetwork on a device that provides, and keep it online. The registration cost isn't paid until one is ready.", nil},
	{"claim:top200_claim_needs_device_online", "None of your devices can join the spot yet. Turn on providing on a device with the latest URnetwork, and keep it online. The registration cost isn't paid until one is ready.", nil},
	{"claim:top200_claim_needs_device_stopped", "Your payout key or spot key changed, so your devices stopped signing. If you changed it, let each device join again, in the app on that device. The registration cost isn't paid until one is ready.", nil},
	{"claim:top200_claim_converting_title", "Converting SN25α to TAO", nil},
	{"claim:top200_claim_converting_body", "This pays the registration cost. Any TAO left over stays on your key.", nil},
	{"claim:top200_claim_funds_title", "Not enough TAO", nil},
	{"claim:top200_claim_funds_body", "Your payout key needs about %@ TAO more to register. Send it to the address below, then try again.", []string{"AMOUNT"}},
	{"claim:top200_claim_registering_title", "Registering your spot", nil},
	{"claim:top200_claim_registering_body", "Bittensor is confirming it. This usually takes about a minute.", nil},
	{"claim:top200_claim_choosing_title", "Choosing your devices", nil},
	{"claim:top200_claim_choosing_body", "This takes about 12 hours after you claim. Your devices check in, then URnetwork picks one for each IP prefix. Open the app again after that to finish.", nil},
	{"claim:top200_claim_publishing_title", "Publishing your devices", nil},
	{"claim:top200_claim_publishing_body", "The list of picked devices is being recorded on Bittensor. This goes on by itself.", nil},
	{"claim:top200_claim_devices_title", "Your devices are signing", nil},
	{"claim:top200_claim_devices_body", "Signed: %lld of %lld. Each device signs by itself while it's online.", []string{"30", "40"}},
	{"claim:top200_claim_done_title", "Your spot is claimed", nil},
	{"claim:top200_claim_done_body", "%lld devices are in it.", []string{"20"}},
	{"claim:top200_claim_done_renew", "It renews by itself if you open the app on this device at least once a week.", nil},
	{"claim:top200_claim_elsewhere_title", "Claimed on another device", nil},
	{"claim:top200_claim_elsewhere_body", "The key for this spot is on another device in your network. Open the app there at least once a week to keep the spot renewed.", nil},
	{"claim:top200_claim_failed_title", "Something went wrong", nil},
	{"claim:bittensor_key_failure_keychain", "Couldn't read this device's secure storage. Unlock your device and try again.", nil},
	{"claim:top200_claim_error_no_store", "This device has no secure storage for the spot's key. Claim on another device in your network.", nil},
	{"claim:top200_claim_error_server", "Couldn't finish this step with URnetwork. The app tries again by itself.", nil},
	{"claim:top200_claim_error_chain", "Couldn't finish this step on Bittensor. The app tries again by itself.", nil},
	{"claim:top200_claim_error_refused", "URnetwork didn't accept this key's approval. Try again.", nil},
	{"claim:bittensor_error_message_mismatch", "The wallet signed a different request. Start again.", nil},
	{"claim:top200_claim_error_list", "The device list didn't pass this device's checks, so nothing was signed. The app tries again by itself.", nil},
	{"claim:top200_claim_error_top_up", "URnetwork can't cover the registration cost right now. Try again later.", nil},
	{"claim:top200_claim_error_closed", "Bittensor isn't taking registrations right now, so the registration cost wasn't paid. Try again later.", nil},
	{"claim:top200_claim_error_old_key", "This spot belongs to your earlier payout key, so the new one can't register it. The registration cost wasn't paid.", nil},
	{"claim:top200_claim_still_to_update", "%lld devices can't be picked yet. They may need an update.", []string{"10"}},
	{"claim:bittensor_key_set_up", "Set up payouts", nil},
	{"claim:earnings_top200_see_board", "See the Protocol leaderboard", nil},
	{"claim:continue_txt", "Continue", nil},
	{"claim:top200_claim_convert_all_confirm", "Convert all and claim", nil},
	{"claim:bittensor_choose_wallet", "Choose your Bittensor wallet", nil},
	{"claim:bittensor_manual_copy_command", "Copy btcli command", nil},
	{"claim:try_again", "Try again", nil},
	{"claim:top200_claim_device_joining", "This device joins the spot on %@. Until then it stays in the pool.", []string{"@222"}},
	{"claim:top200_claim_device_in", "This device is in the spot, so it isn't in the pool.", nil},
	{"claim:top200_claim_device_left", "This device left the spot. It's back in the pool from %@.", []string{"@222"}},
	{"claim:top200_claim_device_left_now", "This device left the spot. It's in the pool.", nil},
	{"claim:top200_claim_device_stopped", "Your network's payout key or spot key changed, so this device stopped signing. If you changed it, let it join again.", nil},
	{"claim:top200_claim_leave_failed", "Couldn't take this device out yet. It won't sign anything new. Try again.", nil},
	{"claim:top200_claim_leave", "Take this device out", nil},
	{"claim:top200_claim_rejoin", "Let it join again", nil},
	{"claim:top200_claim_leave_title", "Take this device out?", nil},
	{"claim:top200_claim_leave_body", "When the next epoch starts, on %@, it's out of the spot and in the pool. Your other devices stay in the spot.", []string{"@222"}},
	{"claim:top200_claim_leave_confirm", "Take it out", nil},
	{"claim:top200_claim_reminder_title", "Continue your Top 200 claim", nil},
	{"claim:top200_claim_reminder_body", "Open URnetwork on this device for the next step.", nil},
	{"claim:top200_claim_open", "See your spot", nil},
	{"convert:bittensor_convert_title", "Convert SN25α to TAO", nil},
	{"convert:bittensor_convert_body", "The TAO lands on this same key. To send it, use a Bittensor wallet with your recovery phrase.", nil},
	{"convert:bittensor_key_no_longer_here", "This app no longer has the key", nil},
	{"convert:bittensor_key_deleted_body", "Claims keep working. To transfer or convert your SN25α, or to claim a Top 200 spot, use a Bittensor wallet holding your recovery phrase.", nil},
	{"convert:bittensor_convert_sending_title", "Sending your conversion", nil},
	{"convert:bittensor_convert_sending_body", "This usually takes a few seconds.", nil},
	{"convert:bittensor_convert_waiting_title", "Waiting for Bittensor", nil},
	{"convert:bittensor_convert_waiting_body", "Your conversion was sent. It usually takes about a minute. You can close the app and look again later.", nil},
	{"convert:bittensor_convert_done_title", "Converted", nil},
	{"convert:bittensor_convert_done_body", "%@ became %@.", []string{"SOLD", "RECEIVED"}},
	{"convert:bittensor_convert_failed_title", "Nothing was converted", nil},
	{"convert:bittensor_convert_unknown_title", "Check your balance", nil},
	{"convert:bittensor_convert_unknown_body", "We couldn't confirm what this conversion did. Check your balance before you convert again.", nil},
	{"convert:bittensor_convert_fee_in_alpha", "This key has too little TAO for the fee, so it pays about %@ instead.", []string{"FEE"}},
	{"convert:bittensor_convert_remainder", "The other %@ converts too, because Bittensor doesn't keep a balance that small.", []string{"REMAINDER"}},
	{"convert:bittensor_convert_error_update", "Bittensor changed how converting works. The app needs an update before it can convert.", nil},
	{"convert:bittensor_convert_error_nothing", "There's no SN25α on this key yet.", nil},
	{"convert:bittensor_convert_error_too_little", "This key holds too little SN25α to convert. It has to cover the fee and Bittensor's smallest conversion.", nil},
	{"convert:bittensor_convert_error_amount_low", "The smallest conversion is about %@.", []string{"LIMIT"}},
	{"convert:bittensor_convert_error_amount_high", "You can convert up to %@.", []string{"LIMIT"}},
	{"convert:bittensor_convert_error_amount", "Enter an amount, like 1.5.", nil},
	{"convert:bittensor_convert_error_impact", "That much at once would move the price too far. Convert less at a time.", nil},
	{"convert:bittensor_convert_error_price", "The price moved, so nothing was sent. Check the new numbers and try again.", nil},
	{"convert:bittensor_convert_error_pending", "Another transaction from this key is still on its way. Try again in a few minutes.", nil},
	{"convert:bittensor_convert_error_refused", "Bittensor refused this conversion. Nothing was charged.", nil},
	{"convert:bittensor_convert_error_expired", "This conversion didn't go through in time, and now it can't. Nothing was charged.", nil},
	{"convert:bittensor_convert_error_failed", "Bittensor couldn't complete this conversion, so nothing was sold. The network fee was still charged.", nil},
	{"convert:bittensor_key_failure_keychain", "Couldn't read this device's secure storage. Unlock your device and try again.", nil},
	{"convert:bittensor_convert_error_chain", "Couldn't reach Bittensor. Try again in a minute.", nil},
	{"convert:bittensor_convert_confirm", "Convert", nil},
	{"convert:try_again", "Try again", nil},
	{"convert:done", "Done", nil},
	{"convert:continue_txt", "Continue", nil},
}

// Every id shows its own words, with its arguments in their places.
func TestTop200ClaimAndConvertTexts(t *testing.T) {
	temporary := t.TempDir()
	binary := oneTapSpotDriver(t, temporary)
	args := []string{"text"}
	for _, text := range oneTapSpotTexts {
		args = append(args, text.id)
	}
	output, err := oneTapSpotRun(t, temporary, binary, args...)
	if err != nil {
		t.Fatalf("%v\n%s", err, output)
	}
	shown := map[string]string{}
	for _, line := range strings.Split(output, "\n") {
		if id, text, ok := strings.Cut(line, "\t"); ok {
			shown[id] = text
		}
	}
	placeholder := regexp.MustCompile(`%(?:lld|@)`)
	for _, text := range oneTapSpotTexts {
		args := text.args
		want := placeholder.ReplaceAllStringFunc(text.source, func(string) string {
			if len(args) == 0 {
				t.Fatalf("%s: more placeholders than arguments", text.id)
			}
			arg := args[0]
			args = args[1:]
			return arg
		})
		if shown[text.id] != want {
			t.Errorf("%s shows %q, want %q", text.id, shown[text.id], want)
		}
	}
}

// Every word on the two screens is in the catalog, in every locale it ships:
// the ids' words, and the literals the views draw themselves.
func TestTop200ClaimAndConvertTextsAreInTheCatalog(t *testing.T) {
	data, err := os.ReadFile(filepath.Join(oneTapSpotRoot(t), "app/network/Shared/Resources/Localizable.xcstrings"))
	if err != nil {
		t.Fatal(err)
	}
	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatal(err)
	}
	locales := len(catalog.Strings["Cancel"].Localizations)
	if locales < 20 {
		t.Fatalf("premise changed: Cancel has %d locales", locales)
	}
	sources := []string{
		"Top 200", "Convert to TAO", "This device", "Learn more", "Copy address", "Copied!", "Cancel", "Close", "Amount",
		"Max", "On this key", "You get about", "Sells for at least", "Network fee", "Price of 1 SN25α",
	}
	for _, text := range oneTapSpotTexts {
		sources = append(sources, text.source)
	}
	for _, source := range sources {
		entry, ok := catalog.Strings[source]
		if !ok {
			t.Errorf("not in the catalog: %q", source)
			continue
		}
		if n := len(entry.Localizations); n < locales {
			t.Errorf("%q is in %d of %d locales", source, n, locales)
		}
	}
}

// The spot's key stays between the keychain and the sdk: nothing here can log
// or write it elsewhere, no other part of the app reads it, and neither the
// tunnel extension nor a widget names it.
func TestTop200SpotKeyStaysInTheStore(t *testing.T) {
	leak := regexp.MustCompile(`\b(?:print|debugPrint|NSLog|os_log|dump|FileManager|UserDefaults|Logger|UIPasteboard|NSPasteboard)\b`)
	for rel, code := range oneTapSpotSources(t, oneTapSpotClaimDir, oneTapSpotConvertDir) {
		if found := leak.FindString(code); found != "" {
			t.Errorf("%s uses %s", rel, found)
		}
	}
	reads := regexp.MustCompile(`(?:load|save)SnFleet(?:HotkeySeed|ColdkeyPhrase)\(`)
	for rel, code := range oneTapSpotSources(t, "app/network") {
		if rel != oneTapSpotClaimDir+"/SnFleetSpotKeyStore.swift" && reads.MatchString(code) {
			t.Errorf("%s reads the spot's key", rel)
		}
	}
	for rel, code := range oneTapSpotSources(t, "app/extension", "app/widgets") {
		for _, name := range []string{"SnFleet", "sn-fleet-hotkey", "Top200Claim"} {
			if strings.Contains(code, name) {
				t.Errorf("%s names %s", rel, name)
			}
		}
	}

	// it goes with the account, on the payout key store's queue, before the
	// sign out; a sign out alone leaves it
	const forget = "SnFleetSpotKeyStore.shared.forgetNetwork("
	callers := 0
	for _, code := range oneTapSpotSources(t, "app/network") {
		callers += strings.Count(code, forget)
	}
	if callers != 1 {
		t.Errorf("the spot's key is deleted in %d places, want the account's deletion alone", callers)
	}
	// an account's and a Team's end go one way (TestBittensorKeySignOutAndAccountDeletion)
	left := oneTapSpotCode(t, "app/network/Shared/Extensions/DeletedNetwork.swift")
	deletion := regexp.MustCompile(`if signIn\.isOf\(id\) \{ BittensorLocalKeyStore\.queue\.async \{[^{}]*` + regexp.QuoteMeta(forget) + `networkId: id\) \}.*?self\.logout\(\)`)
	if !deletion.MatchString(left) {
		t.Error("the account's deletion does not delete the spot's key on the store's queue before its sign out")
	}
}

// The app opens one claim for the signed-in device, whatever window is up, and
// its views only draw it.
func TestTop200ClaimIsTheAppsOwn(t *testing.T) {
	app := oneTapSpotCode(t, "app/network/NetworkApp.swift")
	for _, want := range []string{
		"_top200ClaimStore = StateObject(wrappedValue: top200ClaimStore)",
		"top200ClaimStore.follow(deviceManager.$device)",
		"top200ClaimStore?.signedOut()",
		"top200ClaimStore.setPresentationActive(true)",
		"top200ClaimStore.setPresentationActive(false)",
	} {
		if strings.Count(app, want) != 1 {
			t.Errorf("NetworkApp: not once: %s", want)
		}
	}
	if n := strings.Count(app, ".environmentObject(top200ClaimStore)"); n != 2 {
		t.Errorf("%d window contents get the claim, want 2 (iOS and macOS)", n)
	}
	for rel, code := range oneTapSpotSources(t, "app/network") {
		if rel != oneTapSpotClaimDir+"/Top200ClaimSeam.swift" && strings.Contains(code, "SdkNewSnFleetClaimViewController(") {
			t.Errorf("%s opens a claim of its own", rel)
		}
	}

	// the tile claims only while the sdk says its button may, and always opens
	// the screen
	tiles := oneTapSpotCode(t, "app/network/Main/Account/Earnings/EarningsTiles.swift")
	if !strings.Contains(tiles, "if claim.tileTaps { tapClaim() } openClaim()") {
		t.Error("the tile's button does not follow TileTaps")
	}
	texts, button := strings.Index(tiles, "Top200ClaimParagraphs(claim: claim)"), strings.Index(tiles, "if claim.tileTaps { tapClaim() }")
	if texts < 0 || button < texts {
		t.Error("what the tap does and costs is not above the tile's button")
	}

	// the notification's tap, taken by both platforms' tab views
	delegate := oneTapSpotCode(t, "app/network/AppDelegate.swift")
	if !strings.Contains(delegate, "response.notification.request.identifier == Top200ClaimNotice.identifier { Task { @MainActor in Top200ClaimReminderTaps.shared.tapped() } }") {
		t.Error("the claim's notification opens nothing")
	}
	for _, rel := range []string{"app/network/iOS/Navigation/MainTabView.swift", "app/network/mac0S/Navigation/MainNavigationSplitView.swift"} {
		if !strings.Contains(oneTapSpotCode(t, rel), "Top200ClaimReminderTaps.shared.consume() else { return }") {
			t.Errorf("%s does not take the notification's tap", rel)
		}
	}
}

// A conversion is confirmed in one place, its field follows the model, and the
// controller opens and closes with the screen.
func TestConvertScreenConfirmsOnce(t *testing.T) {
	screen := oneTapSpotCode(t, oneTapSpotConvertDir+"/BittensorConvertScreen.swift")
	if n := strings.Count(screen, "model.confirm()"); n != 1 {
		t.Errorf("the screen confirms in %d places", n)
	}
	for _, want := range []string{
		"case SdkBittensorConvertActionConfirm: amountFocused = false model.confirm()",
		"get: { model.amount }, set: { model.edit($0) }",
		".onDisappear { model.close() }",
	} {
		if !strings.Contains(screen, want) {
			t.Errorf("the screen: missing %s", want)
		}
	}
	// each screen shows the funds disclaimer once, the one the sdk names
	for rel, want := range map[string]int{
		oneTapSpotConvertDir + "/BittensorConvertScreen.swift": 1,
		// the screen, and its wallet sheet
		oneTapSpotClaimDir + "/Top200ClaimView.swift": 2,
	} {
		if n := strings.Count(oneTapSpotCode(t, rel), "BittensorFundsDisclaimerText(disclaimer:"); n != want {
			t.Errorf("%s shows the funds disclaimer %d times, want %d", rel, n, want)
		}
	}
}
