package main

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"testing"
)

// The light theme and the Appearance setting (owner, 2026-12-07: "All the
// mocks look good. Go ahead and fully implement on all apps").
//
// The app drew dark only: the root views forced the dark color scheme, and
// every asset catalog color had one value for both appearances. Now each app
// color has its dark value, unchanged, and a light value from the dim column
// of the dark to light color map (factury design1207 Palette): page #DCDFE4,
// raised surfaces #E9EBEF, cards on them #DCDFE4, primary text #101010,
// secondary #4A4D52, button blue #2A60FF, pink link #A417B4, coral #E5351D.
// Colors the map does not cover are derived to read at 4.5:1 for text and
// 3:1 for icons on the light page. Only colors change: no layout, shape or
// size.
//
// The Appearance setting, Dark | Light | Auto with Auto the default, lives in
// the sdk's local state (LocalState.GetAppearance, SetAppearance,
// AddAppearanceChangeListener, sdk aefae2ed); the app applies it to every
// window (iOS) or the application (macOS).
//
// Swift and the asset catalog cannot be built here, so this reads them.
// Run: GOWORK=off go test -count=1 test-light-theme_test.go

func lightThemeRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func lightThemeRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(lightThemeRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone, every run of white space
// one space: a word in a comment is not code.
func lightThemeCode(source string) string {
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

// Each part occurs after the one before it.
func lightThemeInOrder(t *testing.T, where, code string, parts ...string) {
	t.Helper()
	from := 0
	for _, part := range parts {
		at := strings.Index(code[from:], part)
		if at < 0 {
			t.Errorf("%s: missing %q, or out of order", where, part)
			return
		}
		from += at + len(part)
	}
}

// The app's own Swift by path from the repo root, comments gone: the app,
// not the test targets.
func lightThemeAppSources(t *testing.T) map[string]string {
	t.Helper()
	root := lightThemeRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			switch entry.Name() {
			case "networkTests", "networkUITests", "build":
				return filepath.SkipDir
			}
			return nil
		}
		if !strings.HasSuffix(path, ".swift") {
			return nil
		}
		rel, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		sources[filepath.ToSlash(rel)] = lightThemeCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(sources) < 100 {
		t.Fatalf("read %d Swift sources under app/, expected the whole app", len(sources))
	}
	return sources
}

// One color of a colorset: its color space and RGB as six hex digits.
type lightThemeColor struct {
	space string
	hex   string
}

// A colorset's universal (any appearance, which the light appearance draws)
// and dark entries.
func lightThemeColorset(t *testing.T, name string) (any lightThemeColor, dark lightThemeColor) {
	t.Helper()
	var set struct {
		Colors []struct {
			Appearances []struct {
				Appearance string `json:"appearance"`
				Value      string `json:"value"`
			} `json:"appearances"`
			Color struct {
				ColorSpace string            `json:"color-space"`
				Components map[string]string `json:"components"`
			} `json:"color"`
		} `json:"colors"`
	}
	rel := fmt.Sprintf("app/network/Assets.xcassets/%s.colorset/Contents.json", name)
	if err := json.Unmarshal([]byte(lightThemeRead(t, rel)), &set); err != nil {
		t.Fatalf("%s: %v", rel, err)
	}
	hexByte := func(component string) string {
		value := strings.TrimPrefix(strings.ToUpper(component), "0X")
		if len(value) == 2 {
			return value
		}
		f, err := strconv.ParseFloat(component, 64)
		if err != nil {
			t.Fatalf("%s: component %q", rel, component)
		}
		return fmt.Sprintf("%02X", int(math.Round(f*255)))
	}
	anyCount, darkCount := 0, 0
	for _, entry := range set.Colors {
		c := entry.Color
		if c.Components["alpha"] != "1.000" {
			t.Errorf("%s: alpha %q, expected opaque", rel, c.Components["alpha"])
		}
		color := lightThemeColor{
			space: c.ColorSpace,
			hex:   hexByte(c.Components["red"]) + hexByte(c.Components["green"]) + hexByte(c.Components["blue"]),
		}
		switch {
		case len(entry.Appearances) == 0:
			any = color
			anyCount++
		case len(entry.Appearances) == 1 && entry.Appearances[0].Appearance == "luminosity" && entry.Appearances[0].Value == "dark":
			dark = color
			darkCount++
		default:
			t.Errorf("%s: an entry for appearances %v", rel, entry.Appearances)
		}
	}
	if anyCount != 1 || darkCount != 1 {
		t.Fatalf("%s: %d any and %d dark entries, expected one of each", rel, anyCount, darkCount)
	}
	return any, dark
}

// WCAG relative luminance of six hex digits.
func lightThemeLuminance(hex string) float64 {
	v, err := strconv.ParseUint(hex, 16, 32)
	if err != nil {
		panic(hex)
	}
	channel := func(c float64) float64 {
		if c <= 0.04045 {
			return c / 12.92
		}
		return math.Pow((c+0.055)/1.055, 2.4)
	}
	r := channel(float64((v>>16)&0xFF) / 255)
	g := channel(float64((v>>8)&0xFF) / 255)
	b := channel(float64(v&0xFF) / 255)
	return 0.2126*r + 0.7152*g + 0.0722*b
}

func lightThemeContrast(a, b string) float64 {
	la, lb := lightThemeLuminance(a), lightThemeLuminance(b)
	if la < lb {
		la, lb = lb, la
	}
	return (la + 0.05) / (lb + 0.05)
}

// Each brand color keeps its dark value and takes its light one: the map's
// where it has one, derived otherwise. UrNavyBlue (the snackbar under its
// white text) and UrMaroon stay one color.
func TestLightThemeColorsetsKeepDarkAndTakeLight(t *testing.T) {
	cases := []struct {
		name  string
		dark  string
		light string
	}{
		{name: "UrBlack", dark: "101010", light: "DCDFE4"},        // the page
		{name: "UrWhite", dark: "FFFFFF", light: "101010"},        // primary text
		{name: "UrElectricBlue", dark: "0039DE", light: "2A60FF"}, // the button blue
		{name: "UrPink", dark: "ED8FFF", light: "A417B4"},         // the pink link
		{name: "UrCoral", dark: "FF6C58", light: "E5351D"},        // the coral
		{name: "UrGreen", dark: "87FB67", light: "185710"},        // success text
		{name: "UrLightBlue", dark: "D6E6F4", light: "245785"},    // info blue
		{name: "UrLightYellow", dark: "EFF7BB", light: "4F5C00"},
		{name: "UrYellow", dark: "E6EA23", light: "4F5C00"},
		{name: "UrNavyBlue", dark: "1A1460", light: "1A1460"},
		{name: "UrMaroon", dark: "421006", light: "421006"},
	}
	for _, c := range cases {
		any, dark := lightThemeColorset(t, c.name)
		if dark != (lightThemeColor{space: "srgb", hex: c.dark}) {
			t.Errorf("%s dark is %s %s, expected the dark-only app's srgb %s", c.name, dark.space, dark.hex, c.dark)
		}
		if any != (lightThemeColor{space: "srgb", hex: c.light}) {
			t.Errorf("%s light (any) is %s %s, expected srgb %s", c.name, any.space, any.hex, c.light)
		}
	}

	// the system tint: links, the selected tab; its dark value is the
	// dark-only app's display P3 pink
	any, dark := lightThemeColorset(t, "AccentColor")
	if dark != (lightThemeColor{space: "display-p3", hex: "ED8FFF"}) {
		t.Errorf("AccentColor dark is %s %s, expected display-p3 ED8FFF", dark.space, dark.hex)
	}
	if any != (lightThemeColor{space: "srgb", hex: "A417B4"}) {
		t.Errorf("AccentColor light is %s %s, expected the pink link, srgb A417B4", any.space, any.hex)
	}

	// every colorset the catalog has is in the table: a new one needs its
	// light value decided
	entries, err := os.ReadDir(filepath.Join(lightThemeRoot(t), "app/network/Assets.xcassets"))
	if err != nil {
		t.Fatal(err)
	}
	known := map[string]bool{"AccentColor": true}
	for _, c := range cases {
		known[c.name] = true
	}
	for _, entry := range entries {
		name, ok := strings.CutSuffix(entry.Name(), ".colorset")
		if ok && !known[name] {
			t.Errorf("colorset %s has no decided light value here", name)
		}
	}
}

// The theme's colors and the palette: the dark value as the dark-only app had
// it, the light one from the map or derived.
func TestLightThemePaletteKeepsDarkAndTakesLight(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))

	cases := []struct {
		name  string
		dark  string
		light string
	}{
		{name: "raisedColor", dark: "Color(red: 0.11, green: 0.11, blue: 0.11)", light: "Color(hex: 0xE9EBEF)"},
		{name: "raisedCardColor", dark: "Color(red: 0.11, green: 0.11, blue: 0.11)", light: "Color(hex: 0xDCDFE4)"},
		{name: "connectShapeColor", dark: "Color(red: 0.11, green: 0.11, blue: 0.11)", light: "Color(hex: 0xE9EBEF)"},
		{name: "connectCheckingColor", dark: "Color(hex: 0xEFF7BB)", light: "Color(hex: 0xA9AEB6)"},
		{name: "connectCircleColor", dark: "Color(hex: 0x0039DE)", light: "Color(hex: 0x2A60FF)"},
		{name: "connectAddedColor", dark: "Color(hex: 0x87FB67)", light: "Color(hex: 0x1B8308)"},
		{name: "connectFailedColor", dark: "Color(hex: 0xFF6C58)", light: "Color(hex: 0xE5351D)"},
		{name: "drawerColor", dark: "Color(hex: 0x151515)", light: "Color(hex: 0xE9EBEF)"},
		{name: "controlOffColor", dark: "Color(red: 1, green: 1, blue: 1, opacity: 0.35)", light: "Color(hex: 0x7A7F87)"},
		{name: "switchThumbColor", dark: "Color.white", light: "Color(hex: 0xF1F3F7)"},
		{name: "textColor", dark: "Color.white", light: "Color(hex: 0x101010)"},
		{name: "textMutedColor", dark: "Color(hex: 0x989898)", light: "Color(hex: 0x4A4D52)"},
		{name: "textFaintColor", dark: "Color(hex: 0x989898)", light: "Color(hex: 0x5C6066)"},
		{name: "accentTextColor", dark: "Color(hex: 0x638BFC)", light: "Color(hex: 0x0039DE)"},
		{name: "dangerColor", dark: "Color(hex: 0xFF6C58)", light: "Color(hex: 0xA0221A)"},
		{name: "onAccentTextColor", dark: "Color(hex: 0x101010)", light: "Color.white"},
		{name: "noticeBoxColor", dark: "Color.black", light: "Color(hex: 0xE9EBEF)"},
		{name: "proGoldTextColor", dark: "introProGold", light: "Color(hex: 0x6A5100)"},
		{name: "proGoldLightTextColor", dark: "introProGoldLight", light: "Color(hex: 0x6A5100)"},
		{name: "referralGoldTextColor", dark: "Color.urReferralGoldLight", light: "Color(hex: 0x6A5100)"},
		{name: "referralGoldIconColor", dark: "Color.urReferralGold", light: "Color(hex: 0x6A5100)"},
		{name: "borderBaseColor", dark: "Color(red: 1, green: 1, blue: 1, opacity: 0.12)", light: "Color(hex: 0x101010, opacity: 0.16)"},
		{name: "borderStrongColor", dark: "Color(red: 1, green: 1, blue: 1, opacity: 0.8)", light: "Color(hex: 0x101010, opacity: 0.8)"},
		{name: "borderEmphasisColor", dark: "Color(red: 1, green: 1, blue: 1, opacity: 0.35)", light: "Color(hex: 0x101010, opacity: 0.35)"},
	}
	for _, c := range cases {
		want := fmt.Sprintf("static let %s = Color( dark: %s, light: %s )", c.name, c.dark, c.light)
		if !strings.Contains(manager, want) {
			t.Errorf("ThemePalette.%s is not %s", c.name, want)
		}
	}
	// colors that stay one value: the ink on bright fills, and the fills and
	// surfaces that keep their dark-only look
	for _, fixed := range []string{
		"static let inkColor = Color(hex: 0x101010)",
		"static let paleYellowCardColor = Color(hex: 0xEFF7BB)",
		"static let logoTileColor = Color(hex: 0xF8F8F8)",
		"static let lightBlueOnDarkColor = Color(hex: 0xD6E6F4)",
		"static let greenOnDarkColor = Color(hex: 0x87FB67)",
	} {
		if !strings.Contains(manager, fixed) {
			t.Errorf("ThemePalette no longer has %s", fixed)
		}
	}

	// the theme: the page and the button blue from the catalog, the rest from
	// the palette, on both platforms
	themes := strings.Count(manager, "static let standard = Theme(")
	if themes != 2 {
		t.Fatalf("%d Theme.standard, expected the iOS and the macOS one", themes)
	}
	for i := 0; i < themes; i++ {
		at := strings.Index(manager, "static let standard = Theme(")
		theme := manager[at:]
		manager = theme[len("static let standard = Theme("):]
		lightThemeInOrder(t, "Theme.standard", theme,
			`backgroundColor: Color("UrBlack"),`,
			"tintedBackgroundBase: ThemePalette.raisedColor,",
			`accentColor: Color("UrElectricBlue"),`,
			"accentTextColor: ThemePalette.accentTextColor,",
			"dangerColor: ThemePalette.dangerColor,",
			"textColor: ThemePalette.textColor,",
			"inverseTextColor: ThemePalette.inkColor,",
			"onAccentTextColor: ThemePalette.onAccentTextColor,",
			"textMutedColor: ThemePalette.textMutedColor,",
			"textFaintColor: ThemePalette.textFaintColor,",
			"borderBaseColor: ThemePalette.borderBaseColor,",
			"borderStrongColor: ThemePalette.borderStrongColor,",
			"borderEmphasisColor: ThemePalette.borderEmphasisColor,")
	}

	// the brand's code-made colors that are text and chart lines
	color := lightThemeCode(lightThemeRead(t, "app/network/Shared/Extensions/Color.swift"))
	for _, want := range []string{
		`static let urAmber = Color(dark: Color(hex: "F5C242"), light: Color(hex: "734A00"))`,
	} {
		if !strings.Contains(color, want) {
			t.Errorf("Color.swift is not %s", want)
		}
	}

	// the adaptive color picks by the appearance it is drawn in
	adaptive := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/AdaptiveColor.swift"))
	lightThemeInOrder(t, "AdaptiveColor", adaptive,
		"init(dark: Color, light: Color) {",
		"self.init(uiColor: UIColor(dark: UIColor(dark), light: UIColor(light)))",
		"self.init(nsColor: NSColor(dark: NSColor(dark), light: NSColor(light)))",
		"convenience init(dark: UIColor, light: UIColor) {",
		"traits.userInterfaceStyle == .dark ? dark : light",
		"convenience init(dark: NSColor, light: NSColor) {",
		"appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light")
}

// The light values read on the light page: text at 4.5:1, icons and chart
// lines at 3:1, and the button's white text at 4.5:1 on the button blue.
func TestLightThemeColorsReadOnTheLightPage(t *testing.T) {
	const page = "DCDFE4"
	const raised = "E9EBEF"
	text := []string{
		"101010", // primary text
		"4A4D52", // secondary
		"5C6066", // faint
		"A417B4", // pink link
		"0039DE", // blue text, links
		"A0221A", // danger
		"185710", // success green
		"245785", // info blue
		"5B6400", // light yellow
		"626200", // yellow
		"734A00", // amber
		"6A5100", // gold text
	}
	for _, hex := range text {
		for _, ground := range []string{page, raised} {
			if ratio := lightThemeContrast(hex, ground); ratio < 4.5 {
				t.Errorf("text #%s is %.2f:1 on #%s, under 4.5:1", hex, ratio, ground)
			}
		}
	}
	icons := []string{
		"2A60FF", // the button blue, the status dot
		"1B8308", // the connected green, the status dot and the added dots
		"E5351D", // the coral, the location globe
		"A04030", // the blocked-packets series
		"9C7000", // the connecting status dot
	}
	for _, hex := range icons {
		if ratio := lightThemeContrast(hex, page); ratio < 3 {
			t.Errorf("icon #%s is %.2f:1 on the page, under 3:1", hex, ratio)
		}
	}
	for _, fill := range []string{"2A60FF", "A0221A", "185710", "A417B4", "2152E6", "1A47CC"} {
		if ratio := lightThemeContrast("FFFFFF", fill); ratio < 4.5 {
			t.Errorf("white on #%s is %.2f:1, under 4.5:1", fill, ratio)
		}
	}
}

// Nothing forces the dark appearance any more: the window roots follow the
// setting, the Mac applies it before its first window, and no plist pins a
// style.
func TestLightThemeNothingForcesDark(t *testing.T) {
	sources := lightThemeAppSources(t)
	var forced []string
	for rel, code := range sources {
		for _, forbidden := range []string{
			".preferredColorScheme(.dark)",
			".environment(\\.colorScheme, .dark)",
			"overrideUserInterfaceStyle = .dark",
			"NSAppearance(named: .darkAqua)!",
		} {
			if strings.Contains(code, forbidden) {
				forced = append(forced, rel+": "+forbidden)
			}
		}
	}
	sort.Strings(forced)
	for _, f := range forced {
		t.Errorf("forces the dark appearance: %s", f)
	}

	app := sources["app/network/NetworkApp.swift"]
	if n := strings.Count(app, ".followsAppearance(themeManager)"); n != 2 {
		t.Errorf("NetworkApp has %d .followsAppearance(themeManager), expected the iOS and the macOS root", n)
	}
	if n := strings.Count(app, ".onReceive(deviceManager.$networkSpace) { networkSpace in let localState = networkSpace?.getAsyncLocalState()?.getLocalState() themeManager.follow(localState: localState)"); n != 2 {
		t.Errorf("NetworkApp follows the network space's local state %d times, expected both roots", n)
	}

	delegate := sources["app/network/AppDelegate.swift"]
	lightThemeInOrder(t, "macOS AppDelegate", delegate,
		"class AppDelegate: NSObject, NSApplicationDelegate {",
		"func applicationWillFinishLaunching(_ notification: Notification) {",
		"ThemeManager.shared.applyAppearance()",
		"func applicationDidFinishLaunching(")

	for _, rel := range []string{"app/URnetwork-Info.plist", "app/app.xcodeproj/project.pbxproj"} {
		data := lightThemeRead(t, rel)
		for _, key := range []string{"UIUserInterfaceStyle", "NSRequiresAquaSystemAppearance"} {
			if strings.Contains(data, key) {
				t.Errorf("%s sets %s", rel, key)
			}
		}
	}
}

// The setting: Dark, Light or Auto, Dark until the local state says
// otherwise; the sdk's local state keeps it, read and written off the main
// actor; every window (iOS) or the application (macOS) takes it.
func TestLightThemeAppearanceSettingLivesInTheSdk(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))

	if !strings.Contains(manager, "@Published private(set) var appearance: AppearanceMode ") || strings.Contains(manager, "var appearance: AppearanceMode = .dark") || strings.Contains(manager, "var appearance: AppearanceMode = .light") {
		t.Error("ThemeManager.appearance no longer starts from the mirror, Dark without one")
	}
	lightThemeInOrder(t, "AppearanceMode", manager,
		"enum AppearanceMode: String, CaseIterable, Identifiable {",
		"case dark", "case light", "case auto",
		"switch sdkAppearance ?? SdkAppearanceDark {",
		"case SdkAppearanceLight: self = .light",
		"case SdkAppearanceAuto: self = .auto",
		"default: self = .dark",
		"case .dark: return SdkAppearanceDark",
		"case .light: return SdkAppearanceLight",
		"case .auto: return SdkAppearanceAuto",
		"case .dark: return .dark",
		"case .light: return .light",
		"case .auto: return nil")

	// a pick shows at once and is written on the store queue
	lightThemeInOrder(t, "ThemeManager.setAppearance", manager,
		"func setAppearance(_ appearance: AppearanceMode) {",
		"self.appearance = appearance",
		"applyAppearance()",
		"guard let localState else {",
		"pendingWriteCount += 1",
		"storeQueue.async {",
		"try localState.setAppearance(value)",
		"DispatchQueue.main.async {",
		"self?.pendingWriteCount -= 1")
	// the followed local state is read on the store queue, and its listener
	// followed; what they read lands on the main actor
	lightThemeInOrder(t, "ThemeManager.follow", manager,
		"func follow(localState: SdkLocalState?) {",
		"appearanceSub?.close()",
		"appearanceSub = localState.add(AppearanceChangeListener {",
		"DispatchQueue.main.async {",
		"storeQueue.async {",
		"AppearanceMode(sdkAppearance: localState.getAppearance())",
		"DispatchQueue.main.async {",
		"self?.showStored(value, from: localState, revision: revision)")
	lightThemeInOrder(t, "ThemeManager.showStored", manager,
		"private func showStored(",
		"guard localState === self.localState, pendingWriteCount == 0 else {",
		"if let revision, revision != appearanceRevision {",
		"self.appearance = appearance",
		"applyAppearance()")
	// no local state call on the main actor: the reads and writes are in the
	// store queue's closures only
	for _, call := range []string{"localState.getAppearance()", "localState.setAppearance("} {
		if n := strings.Count(manager, call); n != 1 {
			t.Errorf("ThemeManager calls %s %d times, expected once, on the store queue", call, n)
		}
	}
	for rel, code := range lightThemeAppSources(t) {
		if rel == "app/network/Shared/Theme/ThemeManager.swift" {
			continue
		}
		if strings.Contains(code, "getAppearance()") || strings.Contains(code, "setAppearance(SdkAppearance") || strings.Contains(code, ".setAppearance(appearance.sdkAppearance") {
			t.Errorf("%s reads or writes the sdk's appearance itself: ThemeManager owns it", rel)
		}
	}

	// applied app wide
	lightThemeInOrder(t, "ThemeManager.applyAppearance", manager,
		"func applyAppearance() {",
		"case .dark: style = .dark",
		"case .light: style = .light",
		"case .auto: style = .unspecified",
		"for scene in UIApplication.shared.connectedScenes {",
		"window.overrideUserInterfaceStyle = style",
		"case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)",
		"case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)",
		"case .auto: NSApplication.shared.appearance = nil")
	lightThemeInOrder(t, "FollowsAppearance", manager,
		"private struct FollowsAppearance: ViewModifier {",
		"#if os(iOS)",
		".preferredColorScheme(themeManager.appearance.colorScheme)",
		"#endif",
		".onAppear { themeManager.applyAppearance() }",
		".onChange(of: themeManager.appearance) { _ in themeManager.applyAppearance() }")
}

// The local state is ready only once the network space is up, after the
// first frame, so the setting the sdk last held is mirrored in the app's
// defaults and read synchronously at start: the first frame draws with it
// (iOS: the window's preferredColorScheme; macOS: the application's
// appearance before the first window), with no flash of the system's
// appearance. The sdk stays the source of truth: each pick writes the mirror
// with the sdk, and each read of the sdk fixes a mirror that differs.
func TestLightThemeAppearanceMirrorsTheSdkForTheFirstFrame(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))

	if !strings.Contains(manager, `static let appearanceMirrorKey = "appearanceMirror"`) {
		t.Error("ThemeManager has no appearance mirror key")
	}
	// read at start, synchronously, in the sdk's form; none reads Dark
	lightThemeInOrder(t, "ThemeManager.init", manager,
		"private init() {",
		"appearance = AppearanceMode( sdkAppearance: UserDefaults.standard.string(forKey: Self.appearanceMirrorKey) )",
		"}")
	lightThemeInOrder(t, "ThemeManager.mirror", manager,
		"private func mirror(_ appearance: AppearanceMode) {",
		"UserDefaults.standard.set(appearance.sdkAppearance, forKey: Self.appearanceMirrorKey)")
	// a pick writes the mirror with the sdk
	lightThemeInOrder(t, "ThemeManager.setAppearance", manager,
		"func setAppearance(_ appearance: AppearanceMode) {",
		"self.appearance = appearance",
		"mirror(appearance)",
		"try localState.setAppearance(value)")
	// a read of the sdk reconciles: the mirror takes the sdk's value even
	// when what shows already matches, and what shows follows it
	lightThemeInOrder(t, "ThemeManager.showStored", manager,
		"private func showStored(",
		"guard localState === self.localState, pendingWriteCount == 0 else {",
		"if let revision, revision != appearanceRevision {",
		"mirror(appearance)",
		"guard self.appearance != appearance else { return }",
		"self.appearance = appearance",
		"applyAppearance()")
	// the mirror is read nowhere else, and nothing else writes it
	for rel, code := range lightThemeAppSources(t) {
		if rel == "app/network/Shared/Theme/ThemeManager.swift" {
			continue
		}
		if strings.Contains(code, "appearanceMirrorKey") || strings.Contains(code, `"appearanceMirror"`) {
			t.Errorf("%s touches the appearance mirror: ThemeManager owns it", rel)
		}
	}
	if n := strings.Count(manager, "forKey: Self.appearanceMirrorKey"); n != 2 {
		t.Errorf("ThemeManager uses the mirror key %d times, expected the start's read and mirror's write", n)
	}

	// the first frame: iOS's window from the setting the mirror gave, the
	// Mac's application before its first window
	lightThemeInOrder(t, "FollowsAppearance", manager,
		".preferredColorScheme(themeManager.appearance.colorScheme)")
	delegate := lightThemeCode(lightThemeRead(t, "app/network/AppDelegate.swift"))
	lightThemeInOrder(t, "macOS AppDelegate", delegate,
		"func applicationWillFinishLaunching(_ notification: Notification) {",
		"ThemeManager.shared.applyAppearance()")
}

// The app is dark by default (owner, 2026-12-07: "The default app should be
// dark mode"): with no setting saved the sdk reads dark (GetAppearance), and
// so does the first frame's mirror when there is none, so a fresh install
// draws dark from its first frame and follows the system only once the user
// picks Auto. The iOS launch screen, which the system draws before any of the
// app's code runs, is dark whatever the system's appearance: in the page's
// named colors it drew the light page on a light device, a flash of light
// before the dark first frame.
func TestDarkIsTheDefaultAppearance(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	lightThemeInOrder(t, "AppearanceMode.init(sdkAppearance:)", manager,
		"init(sdkAppearance: String?) {",
		"switch sdkAppearance ?? SdkAppearanceDark {",
		"case SdkAppearanceLight: self = .light",
		"case SdkAppearanceAuto: self = .auto",
		"default: self = .dark")
	if strings.Contains(manager, "?? SdkAppearanceAuto") || strings.Contains(manager, "default: self = .auto") {
		t.Error("a missing or unknown appearance still reads Auto")
	}
	// the first frame reads the mirror through it
	lightThemeInOrder(t, "ThemeManager.init", manager,
		"private init() {",
		"appearance = AppearanceMode( sdkAppearance: UserDefaults.standard.string(forKey: Self.appearanceMirrorKey) )")

	launch := lightThemeRead(t, "app/LaunchScreen.storyboard")
	for _, want := range []string{
		// #101010
		`<color key="backgroundColor" red="0.062745098039215685" green="0.062745098039215685" blue="0.062745098039215685" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>`,
		// #F8F8F8
		`<color key="textColor" red="0.97254901960784312" green="0.97254901960784312" blue="0.97254901960784312" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>`,
	} {
		if !strings.Contains(launch, want) {
			t.Errorf("the launch screen does not draw %s", want)
		}
	}
	for _, named := range []string{`name="UrBlack"`, `name="UrWhite"`} {
		if strings.Contains(launch, named) {
			t.Errorf("the launch screen draws the named color %s, which is light on a light device", named)
		}
	}
}

// The Appearance setting under the profile (owner, 2026-12-07: "We need an
// easy light mode/dark mode/auto toggle under the profile in the account
// screen. it should be a simple toggle under profile image pull out menu"):
// the account screen's profile image opens its menu on iPhone, iPad and Mac,
// and right under the profile the menu holds Dark, Light and Auto, in
// Settings' order, the setting Settings' Appearance shows, written through
// ThemeManager and applied at once. A menu holds no segmented control of the app's own: from
// iOS 17 and macOS 14 the menu's palette, before them the choices inline.
func TestAppearanceToggleUnderTheProfile(t *testing.T) {
	menu := lightThemeCode(lightThemeRead(t, "app/network/Shared/Views/AccountMenu.swift"))
	lightThemeInOrder(t, "AccountMenu", menu,
		"struct AccountMenu: View {",
		"@EnvironmentObject var themeManager: ThemeManager",
		"Menu {",
		`Text(networkName ?? "Guest")`,
		"appearancePicker",
		"if isGuest {",
		`Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")`,
		`Image("AccountMenuLabelImage")`)
	lightThemeInOrder(t, "AccountMenu.appearancePicker", menu,
		"private var appearancePicker: some View {",
		"let selection = Binding( get: { themeManager.appearance }, set: { themeManager.setAppearance($0) } )",
		"if #available(iOS 17.0, macOS 14.0, *) {",
		`Picker("Appearance", selection: selection) { appearanceChoices } .pickerStyle(.palette)`,
		"} else {",
		`Picker("Appearance", selection: selection) { appearanceChoices } .pickerStyle(.inline)`)
	lightThemeInOrder(t, "AccountMenu.appearanceChoices", menu,
		"private var appearanceChoices: some View {",
		`Label("Dark", systemImage: "moon").tag(AppearanceMode.dark)`,
		`Label("Light", systemImage: "sun.max").tag(AppearanceMode.light)`,
		`Label("Auto", systemImage: "circle.lefthalf.filled").tag(AppearanceMode.auto)`)

	// the account screen shows the menu on both platforms
	root := lightThemeCode(lightThemeRead(t, "app/network/Main/Account/AccountRootView.swift"))
	if n := strings.Count(root, "AccountMenu( isGuest: isGuest,"); n != 2 {
		t.Errorf("AccountRootView shows the profile menu %d times, expected the iOS and the macOS toolbar", n)
	}
}

// The setting in Settings on iPhone, iPad and Mac: the app's segmented
// control with Dark, Light and Auto, and the line saying what Auto does, in
// the string catalog in every language.
func TestLightThemeAppearanceRowInSettings(t *testing.T) {
	row := lightThemeCode(lightThemeRead(t, "app/network/Main/Account/Settings/AppearanceSettingRow.swift"))
	lightThemeInOrder(t, "AppearanceSettingRow", row,
		`Text("Appearance")`,
		`KitSegmented( label: String(localized: "Appearance"),`,
		`KitOption(id: AppearanceMode.dark, label: String(localized: "Dark")),`,
		`KitOption(id: AppearanceMode.light, label: String(localized: "Light")),`,
		`KitOption(id: AppearanceMode.auto, label: String(localized: "Auto")),`,
		`selection: Binding( get: { themeManager.appearance }, set: { themeManager.setAppearance($0) } )`,
		`Text("Auto follows your device's light or dark setting.")`)

	ios := lightThemeCode(lightThemeRead(t, "app/network/Main/Account/Settings/SettingsForm-iOS.swift"))
	lightThemeInOrder(t, "SettingsForm-iOS", ios, `Section("General") {`, "AppearanceSettingRow()", "versionRow")
	mac := lightThemeCode(lightThemeRead(t, "app/network/Main/Account/Settings/SettingsForm-macOS.swift"))
	lightThemeInOrder(t, "SettingsForm-macOS", mac,
		`UrLabel(text: "System")`, "StartAtSignInSetting()", "AppearanceSettingRow()", `UrLabel(text: "Account")`)
	lightThemeInOrder(t, "StartAtSignInSetting", lightThemeCode(lightThemeRead(t, "app/network/Main/Account/Settings/StartAtSignInSetting.swift")),
		`static var title: String { String(localized: "Launch URnetwork on system startup") }`, "Text(verbatim: StartAtSignInWords.title)")

	var catalog struct {
		Strings map[string]struct {
			Localizations map[string]json.RawMessage `json:"localizations"`
		} `json:"strings"`
	}
	if err := json.Unmarshal([]byte(lightThemeRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &catalog); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"Appearance", "Dark", "Light", "Auto", "Auto follows your device's light or dark setting."} {
		entry, ok := catalog.Strings[key]
		if !ok {
			t.Errorf("%q is not in the string catalog", key)
			continue
		}
		if len(entry.Localizations) < 29 {
			t.Errorf("%q has %d languages, expected the app's 29", key, len(entry.Localizations))
		}
	}
}

// UrBlack is the page now, light under the light appearance: ink on a bright
// fill takes the fixed ink, and only the masks drawn in the page color take
// UrBlack as a foreground.
func TestLightThemeInkOnBrightFillsStaysDark(t *testing.T) {
	sources := lightThemeAppSources(t)
	masks := regexp.MustCompile(`Image\("(GlobeMask|GlobeConnector)"\) \.renderingMode\([^)]*\) .{0,160}?\.foregroundColor\(\.urBlack\)`)
	for rel, code := range sources {
		for _, ink := range []string{".foregroundColor(.urBlack)", ".foregroundColor(Color.urBlack)", ".foregroundStyle(.urBlack)", ".tint(.urBlack)", "? .urBlack :", "? Color.urBlack :", "return .urBlack "} {
			count := strings.Count(code, ink)
			if ink == ".foregroundColor(.urBlack)" {
				count -= len(masks.FindAllString(code, -1))
			}
			if count > 0 {
				t.Errorf("%s draws ink in UrBlack (%s), the light page under the light appearance", rel, ink)
			}
		}
	}

	button := lightThemeCode(lightThemeRead(t, "app/network/Shared/Views/Components/UrButton.swift"))
	// white on the blue, the text color in the outline
	lightThemeInOrder(t, "UrButton", button,
		"case .secondary, .outlineDanger: return Color.clear",
		"case .primary: return ThemePalette.onBlueFillTextColor",
		"case .secondary: return themeManager.currentTheme.textColor")
}

// The connect drawer is the raised #E9EBEF under the light appearance with
// its cards set in at #DCDFE4, as the mock draws it; under the dark one it is
// #151515, a step under its #1C1C1C cards (the dark theme review).
func TestLightThemeDrawerAndItsCards(t *testing.T) {
	for _, rel := range []string{
		"app/network/Main/Connect/ConnectView-iOS.swift",
		"app/network/Main/Connect/ConnectActions/ConnectActions.swift",
	} {
		code := lightThemeCode(lightThemeRead(t, rel))
		lightThemeInOrder(t, rel, code, ".fill(ThemePalette.drawerColor)")
		if strings.Contains(code, ".colorMultiply(") {
			t.Errorf("%s still multiplies the drawer's color", rel)
		}
	}
	actions := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectActions/ConnectActions.swift"))
	if n := strings.Count(actions, ".background( ThemePalette.raisedCardColor, )"); n != 3 {
		t.Errorf("ConnectActions has %d drawer cards in raisedCardColor, expected 3", n)
	}
	stats := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectStatsSections.swift"))
	if n := strings.Count(stats, ".background(ThemePalette.raisedCardColor)"); n != 2 {
		t.Errorf("ConnectStatsSections has %d drawer cards in raisedCardColor, expected 2", n)
	}

	// the iOS tab bar: the page #101010, light the raised #E9EBEF
	tabs := lightThemeCode(lightThemeRead(t, "app/network/iOS/Navigation/MainTabView.swift"))
	lightThemeInOrder(t, "MainTabView.setupTabBar", tabs,
		"appearance.shadowColor = UIColor( dark: UIColor(white: 1.0, alpha: 0.12),",
		"appearance.backgroundColor = UIColor( dark: UIColor(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0, alpha: 1), light: UIColor(red: 0xE9 / 255.0, green: 0xEB / 255.0, blue: 0xEF / 255.0, alpha: 1) )")
}

// The light connect screen as the owner approved it (2026-12-07, revised:
// "actually use a white connector shape, and use the dimmer dot colors. below
// it use the green dot next to "connected to N providers" should match the dot
// color in the connector shape, dim green. only the cover colors should remain
// the undimmed brand colors"). Under the light appearance the connect shape is
// the raised #E9EBEF, white on the #DCDFE4 page, with the button's ring gap in
// it; the disconnected button's pulse, ring and circle are the light connect
// circle #2A60FF; the connecting grid's added dots the dim green #1B8308,
// which the status icon beside "Connected to N providers" takes from the same
// role, and its failed and not-added dots the dim red #E5351D; the grid of
// providers still being evaluated stays the light gray #C9CCD1. Only the
// cover, the connected globe's circles, keeps the brand's own colors. Under
// the dark appearance all of it is as before.
func TestLightThemeConnectShapeAsApproved(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	if !strings.Contains(manager, "static let connectCoverColors: [Color] = [ Color(hex: 0xFF6C58), Color(hex: 0x87FB67), Color(hex: 0xD6E6F4), Color(hex: 0xEFF7BB), Color(.displayP3, red: 0xED / 255.0, green: 0x8F / 255.0, blue: 1), ]") {
		t.Error("the cover is not the brand's own coral, green, light blue, light yellow and pink")
	}
	// the brand's own colors are the cover's alone
	for _, gone := range []string{"connectShapeBlue", "connectShapeCoral", "connectShapeGreen", "connectShapeLightBlue", "connectShapeLightYellow", "connectShapePink"} {
		if strings.Contains(manager, gone) {
			t.Errorf("ThemePalette still has %s, an undimmed color for inside the shape", gone)
		}
	}

	button := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectButtonView.swift"))
	lightThemeInOrder(t, "ConnectButtonView", button,
		".background(shapeHovered ? ThemePalette.connectShapeHoverColor : ThemePalette.connectShapeColor)",
		`.mask { Image("ur.symbols.globe")`)

	// the disconnected button: its pulse, ring and circle in the connect
	// circle's blue, its ring gap in the shape's color
	disconnected := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasDisconnectedState/ConnectCanvasDisconnectedStateView.swift"))
	lightThemeInOrder(t, "ConnectCanvasDisconnectedStateView", disconnected,
		"Circle() .fill(ThemePalette.connectCircleColor) .frame(width: 56, height: 56)",
		"Circle() .stroke(ThemePalette.connectCircleColor, lineWidth: 4) .frame(width: 52, height: 52)",
		"Circle() .stroke(ThemePalette.connectShapeColor, lineWidth: 2) .frame(width: 50, height: 50)",
		"Circle() .fill(ThemePalette.connectCircleColor) .frame(width: 48, height: 48)")

	// the connecting grid's dots, the connected status icon from the added
	// dots' role, and the cover
	model := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectingState/ConnectCanvasConnectingStateViewModel.swift"))
	lightThemeInOrder(t, "colorForState", model,
		"case .inEvaluation: return ThemePalette.connectCheckingColor",
		"case .evaluationFailed: return ThemePalette.connectFailedColor",
		"case .notAdded: return ThemePalette.connectNotAddedColor",
		"case .added: return ThemePalette.connectAddedColor")
	// (the sdk's connected tone, owner 2026-12-08; a lost tunnel keeps the
	// failure colour over it)
	status := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift"))
	if !strings.Contains(status, "case SdkConnectDotToneConnected: return ThemePalette.connectAddedColor") ||
		!strings.Contains(status, "} else if displayState == .connected && displayReconnectTunnel { return ThemePalette.connectFailedColor") {
		t.Error(`the status icon beside "Connected to N providers" is not the added dots' green`)
	}
	connected := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectedState/ConnectCanvasConnectedStateView.swift"))
	if !strings.Contains(connected, "@State private var colors: [Color] = ThemePalette.connectCoverColors") {
		t.Error("the connected globe's circles are not the cover's colors")
	}
	// inside the shape every color is a palette role, its values pinned above
	for rel, code := range map[string]string{"ConnectButtonView": button, "ConnectCanvasDisconnectedStateView": disconnected, "ConnectCanvasConnectingStateViewModel": model, "ConnectCanvasConnectedStateView": connected} {
		for _, catalog := range []string{".urElectricBlue", ".urCoral", ".urGreen", ".urLightBlue", ".urLightYellow", ".accent]", "tintedBackgroundBase"} {
			if strings.Contains(code, catalog) {
				t.Errorf("%s draws %s inside the connect shape, not a connect role", rel, catalog)
			}
		}
	}

	const shape = "E9EBEF"
	const page = "DCDFE4"
	if ratio := lightThemeContrast("101010", shape); ratio < 4.5 {
		t.Errorf("text on the shape is %.2f:1", ratio)
	}
	for _, c := range []struct{ name, hex, ground string }{
		{"the connect circle", "2A60FF", shape},
		{"an added dot", "1B8308", shape},
		{"the connected status icon", "1B8308", page},
		{"a failed dot", "E5351D", shape},
	} {
		if ratio := lightThemeContrast(c.hex, c.ground); ratio < 3 {
			t.Errorf("%s #%s is %.2f:1 on #%s, under 3:1", c.name, c.hex, ratio, c.ground)
		}
	}
	// the grid: a light gray, lighter than the drawer handle's, that still
	// reads as dots on the white shape
	if lightThemeLuminance("C9CCD1") < lightThemeLuminance("A9AEB6") {
		t.Error("the grid's light gray is darker than the drawer handle's")
	}
	if ratio := lightThemeContrast("C9CCD1", shape); ratio < 1.2 {
		t.Errorf("the grid on the shape is %.2f:1, too faint to read as a grid", ratio)
	}
}

// The connecting grid blends its dots' colors from their components: they
// are read for the appearance the canvas draws in, not the screen's.
func TestLightThemeGridBlendResolvesTheAppearance(t *testing.T) {
	model := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectingState/ConnectCanvasConnectingStateViewModel.swift"))
	lightThemeInOrder(t, "ConnectCanvasConnectingStateView.ViewModel", model,
		"func getStateColor(_ id: String, colorScheme: ColorScheme) -> Color {",
		"progress: point.stateAnimationProgress, colorScheme: colorScheme)",
		"func getColorComponents(from color: Color, colorScheme: ColorScheme) -> [CGFloat] {",
		"UIColor(color).resolvedColor( with: UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light) )",
		"NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)",
		"appearance?.performAsCurrentDrawingAppearance {")
	view := lightThemeCode(lightThemeRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectingState/ConnectCanvasConnectingStateView.swift"))
	if !strings.Contains(view, "viewModel.getStateColor(id, colorScheme: colorScheme)") {
		t.Error("the connecting canvas does not blend for its own color scheme")
	}
}

// Text over a dark image or illustration stays light under the light
// appearance (owner, 2026-12-07: "first screen, the text over the image needs
// to be pink not black. if there was white text and it is over a dark image,
// use pink not black"): white under the dark appearance, pink #ED8FFF under
// the light one, never the theme's dark text. The sign-in carousel's text is
// the app's one text over an image (the welcome and purchase screens put
// theirs on the pale yellow card). Pink alone reads at 2.0 to 4.4:1 over the
// carousel's illustrations, so under the light appearance it takes a dark
// halo, black at 90%, which darkens what lies under it: over even a white
// pixel the halo's core leaves pink at 8.3:1.
func TestLightThemeTextOverImagesIsPinkWithAHalo(t *testing.T) {
	manager := lightThemeCode(lightThemeRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	for _, want := range []string{
		"static let textOverImageColor = Color( dark: Color.white, light: Color(hex: 0xED8FFF) )",
		"static let textOverImageHaloColor = Color( dark: Color.clear, light: Color.black.opacity(0.9) )",
	} {
		if !strings.Contains(manager, want) {
			t.Errorf("ThemePalette is not %s", want)
		}
	}
	lightThemeInOrder(t, "textOverImageHalo", manager,
		"func textOverImageHalo() -> some View {",
		".shadow(color: ThemePalette.textOverImageHaloCoreColor, radius: 0.5)",
		".shadow(color: ThemePalette.textOverImageHaloCoreColor, radius: 1)",
		".shadow(color: ThemePalette.textOverImageHaloColor, radius: 2)",
		".shadow(color: ThemePalette.textOverImageHaloColor, radius: 4)")

	carousel := lightThemeCode(lightThemeRead(t, "app/network/Authenticate/LoginInitial/LoginCarousel.swift"))
	lightThemeInOrder(t, "LoginCarousel", carousel,
		"Text(currentSlideText)",
		".foregroundColor(ThemePalette.textOverImageColor)",
		".textOverImageHalo()",
		"Text(LoginCarousel.slideBottomText)",
		".foregroundColor(ThemePalette.textOverImageColor)",
		".textOverImageHalo()")
	if strings.Contains(carousel, "currentTheme.textColor") {
		t.Error("the sign-in carousel draws text over its illustration in the theme's text color, black under the light appearance")
	}

	// the other illustrations carry their text on the pale yellow card
	for rel, code := range lightThemeAppSources(t) {
		for _, image := range []string{`Image("OnboardingBackground")`, `Image("UpgradeSuccessBackground")`, `Image("ReferBackground")`} {
			if strings.Contains(code, image) && !strings.Contains(code, "ThemePalette.paleYellowCardColor") && !strings.Contains(code, "ThemePalette.textOverImageColor") {
				t.Errorf("%s draws %s with text neither on the pale yellow card nor in the text over image color", rel, image)
			}
		}
	}

	// the halo's core over the brightest pixel: white darkened by black at
	// 90% in sRGB, as the layer composites
	srgb := func(v float64) float64 {
		if v <= 0.04045 {
			return v / 12.92
		}
		return math.Pow((v+0.055)/1.055, 2.4)
	}
	underHalo := srgb(1 - 0.9)
	pink := lightThemeLuminance("ED8FFF")
	if ratio := (pink + 0.05) / (underHalo + 0.05); ratio < 4.5 {
		t.Errorf("pink over the halo's core is %.2f:1, under 4.5:1", ratio)
	}
}
