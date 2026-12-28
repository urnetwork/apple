package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"testing"
)

// The light theme review (owner, 2026-12-07: "All of it"), on iOS and macOS:
// the decided value of every role, the review's legibility fixes, the Apple
// list of its consistency pass, its look and feel, and the owner's three
// items (a 1 pt ring of #101010 at 24% around the connected icon's circles,
// the dots of providers still being checked at #A9AEB6, and grey #A9AEB6 "not
// added" dots). Light only, except the focus ring's and the hairline's dark
// values, which the review gives.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-light-review_test.go

func reviewRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func reviewRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(reviewRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone, every run of white space
// one space.
func reviewCode(source string) string {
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

func reviewInOrder(t *testing.T, where, code string, parts ...string) {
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

// The app's Swift sources by path, the tests' left out.
func reviewAppSources(t *testing.T) map[string]string {
	t.Helper()
	root := reviewRoot(t)
	sources := map[string]string{}
	err := filepath.WalkDir(filepath.Join(root, "app"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			switch entry.Name() {
			case "networkTests", "networkUITests", "build", "URnetworkSdk", "URnetworkExtensionSdk":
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
		sources[rel] = reviewCode(string(data))
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	return sources
}

func reviewLuminance(hexColor string) float64 {
	value, _ := strconv.ParseUint(strings.TrimPrefix(hexColor, "#"), 16, 32)
	linear := func(c uint64) float64 {
		v := float64(c) / 255
		if v <= 0.04045 {
			return v / 12.92
		}
		return math.Pow((v+0.055)/1.055, 2.4)
	}
	return 0.2126*linear(value>>16&0xFF) + 0.7152*linear(value>>8&0xFF) + 0.0722*linear(value&0xFF)
}

func reviewContrast(a, b string) float64 {
	la, lb := reviewLuminance(a), reviewLuminance(b)
	return (math.Max(la, lb) + 0.05) / (math.Min(la, lb) + 0.05)
}

// A palette role's light hex: `static let name = Color( dark: …, light:
// Color(hex: 0xRRGGBB) )`.
func reviewPaletteLight(t *testing.T, manager, name string) string {
	t.Helper()
	head := "static let " + name + " = Color( dark: "
	at := strings.Index(manager, head)
	if at < 0 {
		t.Errorf("ThemePalette has no %s", name)
		return "000000"
	}
	rest := manager[at+len(head):]
	if next := strings.Index(rest, "static let "); next >= 0 {
		rest = rest[:next]
	}
	match := regexp.MustCompile(`, light: Color\(hex: 0x([0-9A-F]{6})\) \)`).FindStringSubmatch(rest)
	if match == nil {
		t.Errorf("ThemePalette.%s has no light Color(hex:)", name)
		return "000000"
	}
	return match[1]
}

// A colorset's any (light) value.
func reviewColorsetLight(t *testing.T, name string) string {
	t.Helper()
	var set struct {
		Colors []struct {
			Appearances []struct {
				Value string `json:"value"`
			} `json:"appearances"`
			Color struct {
				Components map[string]string `json:"components"`
			} `json:"color"`
		} `json:"colors"`
	}
	if err := json.Unmarshal([]byte(reviewRead(t, "app/network/Assets.xcassets/"+name+".colorset/Contents.json")), &set); err != nil {
		t.Fatal(err)
	}
	for _, color := range set.Colors {
		if len(color.Appearances) == 0 {
			c := color.Color.Components
			return strings.TrimPrefix(c["red"], "0x") + strings.TrimPrefix(c["green"], "0x") + strings.TrimPrefix(c["blue"], "0x")
		}
	}
	t.Fatalf("%s has no any value", name)
	return ""
}

const (
	reviewPage   = "DCDFE4"
	reviewRaised = "E9EBEF"
)

// The light palette as decided, and the floors: text at 4.5:1 and icons and
// marks at 3:1, on both the page and raised surfaces.
func TestLightReviewPaletteAsDecided(t *testing.T) {
	manager := reviewCode(reviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	color := reviewCode(reviewRead(t, "app/network/Shared/Extensions/Color.swift"))

	decided := map[string]string{
		"textColor":              "101010",
		"textMutedColor":         "4A4D52",
		"textFaintColor":         "5C6066",
		"dangerColor":            "A0221A",
		"accentTextColor":        "0039DE",
		"proGoldTextColor":       "6A5100",
		"proGoldLightTextColor":  "6A5100",
		"referralGoldTextColor":  "6A5100",
		"referralGoldIconColor":  "6A5100",
		"connectingStatusColor":  "9C7000",
		"connectFailedColor":     "E5351D",
		"connectAddedColor":      "1B8308",
		"connectCheckingColor":   "A9AEB6",
		"connectNotAddedColor":   "A9AEB6",
		"connectGlobeLineColor":  "C9CCD1",
		"connectShapeColor":      "E9EBEF",
		"connectShapeHoverColor": "F1F3F7",
		"drawerHandleColor":      "A9AEB6",
		"sheetColor":             "E9EBEF",
		"sheetCardColor":         "DCDFE4",
		"secondaryButtonColor":   "F1F3F7",
		"primaryHoverColor":      "2152E6",
		"primaryPressedColor":    "1A47CC",
		"focusRingColor":         "0039DE",
		"snackbarColor":          "101010",
		"snackbarTextColor":      "E9EBEF",
		"raisedColor":            "E9EBEF",
		"raisedCardColor":        "DCDFE4",
		"chipColor":              "E9EBEF",
		"noticeBoxColor":         "E9EBEF",
	}
	light := map[string]string{}
	for name, want := range decided {
		got := reviewPaletteLight(t, manager, name)
		light[name] = got
		if got != want {
			t.Errorf("ThemePalette.%s is #%s under the light appearance, decided #%s", name, got, want)
		}
	}
	for name, want := range map[string]string{"UrGreen": "185710", "UrLightBlue": "245785", "UrBlack": "DCDFE4", "UrElectricBlue": "2A60FF", "UrPink": "A417B4"} {
		got := reviewColorsetLight(t, name)
		light[name] = got
		if got != want {
			t.Errorf("%s is #%s under the light appearance, decided #%s", name, got, want)
		}
	}
	for name, want := range map[string]string{"urAmber": "734A00", "urMutedCoral": "A04030"} {
		match := regexp.MustCompile(`static let ` + name + ` = Color\(dark: Color\(hex: "[0-9A-F]{6}"\), light: Color\(hex: "([0-9A-F]{6})"\)\)`).FindStringSubmatch(color)
		if match == nil || match[1] != want {
			t.Errorf("Color.%s is not #%s under the light appearance", name, want)
			continue
		}
		light[name] = match[1]
	}
	// the hairline, the cover's ring, the floating shadow
	for _, want := range []string{
		"static let borderBaseColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.12), light: Color(hex: 0x101010, opacity: 0.16) )",
		"static let borderEmphasisColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.35), light: Color(hex: 0x101010, opacity: 0.35) )",
		"static let secondaryButtonBorderColor = Color( dark: Color.clear, light: Color(hex: 0x101010, opacity: 0.16) )",
		"static let connectCoverRingColor = Color( dark: Color.clear, light: Color(hex: 0x101010, opacity: 0.24) )",
		"static let floatingShadowColor = Color(hex: 0x101010, opacity: 0.14)",
		"static let focusRingColor = Color( dark: Color(hex: 0xD6E6F4), light: Color(hex: 0x0039DE) )",
		"static let textOverImageHaloCoreColor = Color( dark: Color.clear, light: Color.black )",
	} {
		if !strings.Contains(manager, want) {
			t.Errorf("ThemePalette is not %s", want)
		}
	}

	text := []string{"textColor", "textMutedColor", "textFaintColor", "dangerColor", "accentTextColor",
		"proGoldTextColor", "referralGoldTextColor", "UrGreen", "UrLightBlue", "urAmber", "UrPink"}
	marks := []string{"UrElectricBlue", "connectingStatusColor", "urMutedCoral", "focusRingColor"}
	for _, ground := range []string{reviewPage, reviewRaised} {
		for _, name := range text {
			if ratio := reviewContrast(light[name], ground); ratio < 4.5 {
				t.Errorf("text %s #%s is %.2f:1 on #%s, under 4.5:1", name, light[name], ratio, ground)
			}
		}
		for _, name := range marks {
			if ratio := reviewContrast(light[name], ground); ratio < 3 {
				t.Errorf("%s #%s is %.2f:1 on #%s, under 3:1", name, light[name], ratio, ground)
			}
		}
	}
	// the dots on the white shape and the status icons under it
	for _, c := range []struct{ name, ground string }{
		{"connectFailedColor", reviewRaised}, {"connectAddedColor", reviewRaised}, {"connectAddedColor", reviewPage},
		{"connectFailedColor", reviewPage},
	} {
		if ratio := reviewContrast(light[c.name], c.ground); ratio < 3 {
			t.Errorf("%s is %.2f:1 on #%s, under 3:1", c.name, ratio, c.ground)
		}
	}
	// text on the filled controls and on the snackbar
	for _, fill := range []string{light["UrElectricBlue"], light["primaryHoverColor"], light["primaryPressedColor"]} {
		if ratio := reviewContrast("FFFFFF", fill); ratio < 4.5 {
			t.Errorf("white on #%s is %.2f:1, under 4.5:1", fill, ratio)
		}
	}
	if ratio := reviewContrast(light["snackbarTextColor"], light["snackbarColor"]); ratio < 4.5 {
		t.Errorf("the snackbar's text is %.2f:1", ratio)
	}
	// text on the secondary button's #F1F3F7
	if ratio := reviewContrast("101010", light["secondaryButtonColor"]); ratio < 4.5 {
		t.Errorf("ink on the secondary button is %.2f:1", ratio)
	}
	// a chip's text on its own 14% tint, over either surface
	tint := func(fg, ground string) string {
		f, _ := strconv.ParseUint(fg, 16, 32)
		g, _ := strconv.ParseUint(ground, 16, 32)
		mix := func(shift uint) uint64 {
			return uint64(math.Round(0.14*float64(f>>shift&0xFF) + 0.86*float64(g>>shift&0xFF)))
		}
		return fmt.Sprintf("%02X%02X%02X", mix(16), mix(8), mix(0))
	}
	for _, name := range []string{"dangerColor", "UrGreen", "urAmber", "accentTextColor"} {
		for _, ground := range []string{reviewPage, reviewRaised} {
			if ratio := reviewContrast(light[name], tint(light[name], ground)); ratio < 4.5 {
				t.Errorf("chip text %s is %.2f:1 on its tint over #%s", name, ratio, ground)
			}
		}
	}
}

// No system colors: the error text takes the theme's danger, the wallet icon
// the success green, the reliability rows the theme's text, the identicon's
// placeholder the hairline, and the iOS drawer's handle its own gray.
func TestLightReviewNoSystemColors(t *testing.T) {
	for rel, code := range reviewAppSources(t) {
		for _, forbidden := range []string{
			".foregroundColor(.red)", ".foregroundColor(.green)", ".foregroundColor(.secondary)",
			".foregroundColor(.primary)", "Color.secondary", "Color.red", "Color.green", ": .primary)",
			".foregroundStyle(.secondary)", ".foregroundStyle(.primary)",
		} {
			if strings.Contains(code, forbidden) {
				t.Errorf("%s draws the system's %s", rel, forbidden)
			}
		}
	}
	for _, rel := range []string{
		"app/network/Shared/Views/UpgradeSubscriptionSheet.swift",
		"app/network/Shared/Views/Introduction/IntroductionView.swift",
		"app/network/Shared/Views/Introduction/IntroductionOfferView.swift",
		"app/network/Main/Account/Settings/AddAuthSheet.swift",
		"app/network/Main/Account/Settings/EmailChangeSheet.swift",
	} {
		if !strings.Contains(reviewCode(reviewRead(t, rel)), ".foregroundColor(themeManager.currentTheme.dangerColor)") {
			t.Errorf("%s's error text is not the theme's danger", rel)
		}
	}
	// the profile's is the shared line
	if !strings.Contains(reviewCode(reviewRead(t, "app/network/Main/Account/Profile/ProfileView.swift")), "UrInlineErrorText(message: viewModel.sendPasswordResetLinkError)") {
		t.Error("the profile's error text is not the shared line")
	}
	_, line, _ := strings.Cut(reviewCode(reviewRead(t, "app/network/Shared/Views/Components/UrButton.swift")), "struct UrInlineErrorText: View {")
	if line, _, _ = strings.Cut(line, "Spacer()"); !strings.Contains(line, ".foregroundColor(themeManager.currentTheme.dangerColor)") {
		t.Error("the shared error line is not the theme's danger")
	}
	if !strings.Contains(reviewCode(reviewRead(t, "app/network/Main/Account/Settings/AddAuthSheet.swift")), `Image(systemName: "wallet.pass.fill") .foregroundColor(.urGreen)`) {
		t.Error("the connected wallet's icon is not the success green")
	}
	if !strings.Contains(reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectView-iOS.swift")), "RoundedRectangle(cornerRadius: 2) .fill(ThemePalette.drawerHandleColor)") {
		t.Error("the iOS drawer's handle is not ThemePalette.drawerHandleColor")
	}
	// the split rules' chips: their text in colors that read on their tint
	split := reviewCode(reviewRead(t, "app/network/Shared/Views/Stats/SplitRulesView.swift"))
	if !strings.Contains(split, "let text = split ? themeManager.currentTheme.dangerColor : ThemePalette.blueTintTextColor") {
		t.Error("the via chip's text is not the danger coral or the text for a blue tint")
	}
}

// The sdk's location colors darken under the light appearance until they
// read at 3:1 on the page and raised surfaces (Android's rule), as text, icons
// and marks; the dark appearance draws them as they are.
func TestLightReviewDataColorsDarken(t *testing.T) {
	utils := reviewCode(reviewRead(t, "app/network/Shared/Utilities/ProviderUtils.swift"))
	if n := strings.Count(utils, "return themedDataColor(hex: SdkGetColorHex("); n != 2 {
		t.Errorf("ProviderUtils draws %d location colors through themedDataColor, expected both getProviderColor", n)
	}
	reviewInOrder(t, "ProviderUtils data colors", utils,
		"let dataColorMinimumContrast = 3.0",
		"let dataColorLightnessStep = 0.02",
		"let dataColorLightSurfaces = [0xDCDFE4, 0xE9EBEF]",
		"func themedDataColor(hex: String) -> Color {",
		"return Color(dark: color(dark), light: color(light))",
		"func dataColorDarkenedForLight(_ rgb: Int) -> Int {",
		"if passes(rgb) { return rgb }",
		"while !passes(candidate) && 0 < l { l = max(0, l - dataColorLightnessStep) candidate = dataColorRGB(h: h, s: s, l: l) }")
	if strings.Contains(utils, "return Color(hex: SdkGetColorHex(") {
		t.Error("a location color is still drawn as the sdk gives it")
	}

	// the rule, ported: the sdk's lightest colors pass after darkening
	darken := func(rgb uint32) uint32 {
		passes := func(c uint32) bool {
			for _, s := range []string{reviewPage, reviewRaised} {
				if reviewContrast(fmt.Sprintf("%06X", c), s) < 3 {
					return false
				}
			}
			return true
		}
		if passes(rgb) {
			return rgb
		}
		r, g, b := float64(rgb>>16&0xFF)/255, float64(rgb>>8&0xFF)/255, float64(rgb&0xFF)/255
		maxC, minC := math.Max(r, math.Max(g, b)), math.Min(r, math.Min(g, b))
		l := (maxC + minC) / 2
		h, s := 0.0, 0.0
		if maxC != minC {
			d := maxC - minC
			switch maxC {
			case r:
				h = math.Mod((g-b)/d, 6)
			case g:
				h = (b-r)/d + 2
			default:
				h = (r-g)/d + 4
			}
			s = d / (1 - math.Abs(2*l-1))
		}
		h = math.Mod(h*60, 360)
		if h < 0 {
			h += 360
		}
		candidate := rgb
		for !passes(candidate) && 0 < l {
			l = math.Max(0, l-0.02)
			c := (1 - math.Abs(2*l-1)) * s
			m := l - 0.5*c
			x := c * (1 - math.Abs(math.Mod(h/60, 2)-1))
			var rr, gg, bb float64
			switch int(h) / 60 {
			case 0:
				rr, gg, bb = c+m, x+m, m
			case 1:
				rr, gg, bb = x+m, c+m, m
			case 2:
				rr, gg, bb = m, c+m, x+m
			case 3:
				rr, gg, bb = m, x+m, c+m
			case 4:
				rr, gg, bb = x+m, m, c+m
			default:
				rr, gg, bb = c+m, m, x+m
			}
			channel := func(v float64) uint32 { return uint32(math.Max(0, math.Min(255, math.Round(255*v)))) }
			candidate = channel(rr)<<16 | channel(gg)<<8 | channel(bb)
		}
		return candidate
	}
	for _, sdkColor := range []uint32{0xBAC5B3, 0xEFF7BB, 0xD6E6F4, 0x87FB67, 0xFFFFFF} {
		got := darken(sdkColor)
		for _, s := range []string{reviewPage, reviewRaised} {
			if ratio := reviewContrast(fmt.Sprintf("%06X", got), s); ratio < 3 {
				t.Errorf("#%06X darkens to #%06X, %.2f:1 on #%s", sdkColor, got, ratio, s)
			}
		}
	}
}

// The connect screen: the cover's circles ringed, the dots of providers still
// being checked and the ones not added gray, a failed one the dim red in one
// role with the failed status icon, the globe's lines light gray, the shape a
// step lighter under the pointer, and the iOS tab bar's other items muted.
func TestLightReviewConnectScreen(t *testing.T) {
	connected := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectedState/ConnectCanvasConnectedStateView.swift"))
	reviewInOrder(t, "the cover", connected,
		"Circle() .fill(self.colors[index])",
		".overlay( Circle() .strokeBorder(ThemePalette.connectCoverRingColor, lineWidth: 1) )",
		".frame(width: 180, height: 180)")
	model := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectingState/ConnectCanvasConnectingStateViewModel.swift"))
	reviewInOrder(t, "colorForState", model,
		"case .inEvaluation: return ThemePalette.connectCheckingColor",
		"case .evaluationFailed: return ThemePalette.connectFailedColor",
		"case .notAdded: return ThemePalette.connectNotAddedColor",
		"case .added: return ThemePalette.connectAddedColor")
	connecting := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectCanvasConnectingState/ConnectCanvasConnectingStateView.swift"))
	if !strings.Contains(connecting, `Image("GlobeConnector") .renderingMode(colorScheme == .dark ? .original : .template) .resizable() .aspectRatio(contentMode: .fit) .frame(width: 256, height: 256) .foregroundColor(ThemePalette.connectGlobeLineColor)`) {
		t.Error("the connecting globe's lines are not the light gray")
	}
	button := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectButtonView.swift"))
	reviewInOrder(t, "the connect shape's hover", button,
		".onHover { hovering in shapeHovered = hovering }",
		".background(shapeHovered ? ThemePalette.connectShapeHoverColor : ThemePalette.connectShapeColor)")

	status := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift"))
	icon := status[strings.Index(status, "var statusMsgIconColor: Color {"):strings.Index(status, "var statusMsg: String {")]
	if strings.Contains(icon, ".urCoral") || strings.Contains(icon, ".urYellow") {
		t.Error("the status icon still draws the catalog's coral or yellow, not the connect roles")
	}
	// the connection's colours are the sdk's dot tones (toneColor; owner,
	// 2026-12-08): the failure colour once for the tone and once for each of
	// this app's own notices, the connecting colour once for the tone
	if n := strings.Count(icon, "ThemePalette.connectFailedColor"); n != 4 {
		t.Errorf("the status icon's failures take connectFailedColor %d times, expected 4", n)
	}
	if n := strings.Count(icon, "ThemePalette.connectingStatusColor"); n != 1 {
		t.Errorf("the status icon's connecting takes connectingStatusColor %d times, expected 1", n)
	}

	tabs := reviewCode(reviewRead(t, "app/network/iOS/Navigation/MainTabView.swift"))
	reviewInOrder(t, "MainTabView.setupTabBar", tabs,
		"light: UIColor(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0, alpha: 0.16)",
		"let unselected = UIColor( dark: UIColor(red: 0x98 / 255.0, green: 0x98 / 255.0, blue: 0x98 / 255.0, alpha: 1), light: UIColor(red: 0x4A / 255.0, green: 0x4D / 255.0, blue: 0x52 / 255.0, alpha: 1) )",
		"for itemAppearance in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {",
		"itemAppearance.normal.iconColor = unselected",
		"itemAppearance.normal.titleTextAttributes = [.foregroundColor: unselected]")
}

// Sheets are the raised #E9EBEF with #DCDFE4 cards: every sheet presents
// through sheetOffTheFold, which hands its content the sheet's theme and
// background, and no sheet's content names the page's theme manager.
func TestLightReviewSheets(t *testing.T) {
	manager := reviewCode(reviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	reviewInOrder(t, "ThemeManager.sheet", manager,
		"static let sheet = ThemeManager(sheetOf: shared)",
		"private init(sheetOf source: ThemeManager) { appearanceSource = source appearance = source.appearance currentTheme = Theme.sheet source.$appearance.assign(to: &$appearance) }")
	for _, forward := range []string{
		"func setAppearance(_ appearance: AppearanceMode) { if let appearanceSource { appearanceSource.setAppearance(appearance) return }",
		"func follow(localState: SdkLocalState?) { if let appearanceSource { appearanceSource.follow(localState: localState) return }",
		"func applyAppearance() { if let appearanceSource { appearanceSource.applyAppearance() return }",
	} {
		if !strings.Contains(manager, forward) {
			t.Errorf("a sheet's theme manager does not hand on: %s", forward)
		}
	}
	reviewInOrder(t, "Theme.sheet", manager,
		"static let sheet: Theme = { var theme = Theme.standard theme.backgroundColor = ThemePalette.sheetColor theme.tintedBackgroundBase = ThemePalette.sheetCardColor theme.panelColor = ThemePalette.sheetPanelColor return theme }()")

	fold := reviewCode(reviewRead(t, "app/network/Shared/Extensions/FoldPresentation.swift"))
	if n := strings.Count(fold, ".modifier(SheetOffTheFold()) .sheetSurface()"); n != 2 {
		t.Errorf("sheetOffTheFold gives %d of its 2 forms the sheet's surface", n)
	}
	reviewInOrder(t, "sheetSurface", fold,
		"func sheetSurface() -> some View { self .environmentObject(ThemeManager.sheet) .presentationBackgroundIfAvailable(ThemePalette.sheetPresentationColor) }")
	signedIn := reviewCode(reviewRead(t, "app/network/Shared/Extensions/SignedInPresentation.swift"))
	if n := strings.Count(signedIn, "handedOn(presented(), theme: ThemeManager.sheet)"); n != 2 {
		t.Errorf("signedInSheet hands its sheets ThemeManager.sheet %d times, expected 2 (iOS, macOS)", n)
	}
	if !strings.Contains(signedIn, "handedOn(presented(), theme: themeManager)") || strings.Contains(signedIn, ".environmentObject(themeManager)") {
		t.Error("signedInSheet's handedOn does not take the theme it is given")
	}

	// no sheet's content names the page's theme manager
	call := regexp.MustCompile(`(sheetOffTheFold|signedInSheet)\(`)
	root := reviewRoot(t)
	err := filepath.WalkDir(filepath.Join(root, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		source := string(data)
		for _, loc := range call.FindAllStringIndex(source, -1) {
			lineStart := strings.LastIndex(source[:loc[0]], "\n") + 1
			if strings.Contains(source[lineStart:loc[0]], "func ") {
				continue
			}
			i, depth := loc[1], 1
			for depth > 0 && i < len(source) {
				switch source[i] {
				case '(':
					depth++
				case ')':
					depth--
				}
				i++
			}
			j := i
			for j < len(source) && strings.ContainsRune(" \t\n", rune(source[j])) {
				j++
			}
			if j >= len(source) || source[j] != '{' {
				continue
			}
			k, depth := j+1, 1
			for depth > 0 && k < len(source) {
				switch source[k] {
				case '{':
					depth++
				case '}':
					depth--
				}
				k++
			}
			if strings.Contains(source[j:k], ".environmentObject(themeManager)") {
				rel, _ := filepath.Rel(root, path)
				t.Errorf("%s:%d: a sheet's content names the page's theme manager", rel, strings.Count(source[:loc[0]], "\n")+1)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// Buttons: the secondary #F1F3F7 with the hairline, white no more; a filled
// button darker under the pointer and pressed; disabled at 38%; and the one
// focus ring. The snackbar and the iOS drawer are floating surfaces: the
// hairline and the floating shadow.
func TestLightReviewControlsAndFloatingSurfaces(t *testing.T) {
	button := reviewCode(reviewRead(t, "app/network/Shared/Views/Components/UrButton.swift"))
	reviewInOrder(t, "UrButton", button,
		".buttonStyle(UrButtonFillStyle( fill: backgroundColor, hoverFill: ThemePalette.primaryHoverColor, pressedFill: ThemePalette.primaryPressedColor, darkens: style == .primary, radius: look?.radius ?? 8, washes: look?.washes ?? false, surface: look?.surface ?? false ))",
		"case .secondary: return ThemePalette.secondaryButtonColor",
		"if enabled || isProcessing { 1 } else { 0.38 }",
		"} else if style == .secondary { ThemePalette.secondaryButtonBorderColor")
	if strings.Contains(button, "case .secondary: return .white") {
		t.Error("the secondary button is still white")
	}
	reviewInOrder(t, "UrButtonFillBody", button,
		"@Environment(\\.isFocused) private var isFocused",
		"if configuration.isPressed { return pressedFill } return isHovered ? hoverFill : fill",
		"RoundedRectangle(cornerRadius: radius + 4) .stroke(ThemePalette.focusRingColor, lineWidth: 2) .padding(-3) .opacity(isFocused ? 1 : 0)",
		".background( RoundedRectangle(cornerRadius: radius) .fill(currentFill) .overlay(RoundedRectangle(cornerRadius: radius).fill(ThemePalette.inkColor).opacity(wash)) )",
		"if #available(iOS 17.0, macOS 14.0, *) { label .focusEffectDisabled() .overlay(ring) }")

	manager := reviewCode(reviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	reviewInOrder(t, "FloatingShadow", manager,
		"private struct FloatingShadow: ViewModifier {",
		"color: isDark ? dark : ThemePalette.floatingShadowColor, radius: isDark ? darkRadius : 8, x: isDark ? darkX : 0, y: isDark ? darkY : 4")
	snackbar := reviewCode(reviewRead(t, "app/network/Shared/Views/Components/UrSnackbar/UrSnackBar.swift"))
	reviewInOrder(t, "UrSnackBar", snackbar,
		".background(ThemePalette.snackbarColor)",
		".foregroundColor(ThemePalette.snackbarTextColor)",
		".stroke(themeManager.currentTheme.borderBaseColor, lineWidth: 1)",
		".floatingShadow(dark: .black.opacity(0.3), radius: 10, y: 5)")
	drawer := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectView-iOS.swift"))
	reviewInOrder(t, "the iOS drawer", drawer,
		".floatingShadow(dark: Color.black.opacity(0.2), radius: 8, y: -2)",
		"RoundedRectangle(cornerRadius: 16).stroke(themeManager.currentTheme.borderBaseColor)")
}

// A slow provider's row says "Slow" in both appearances, and a row waiting
// for its test "Waiting", each from the Advanced table: Localizable's "Waiting"
// is the desktop menu's badge (German "Ausstehend", pending, where the speed
// check waits: "Wartet").
func TestLightReviewSpeedCheckSaysSlow(t *testing.T) {
	editor := reviewCode(reviewRead(t, "app/network/Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift"))
	if !strings.Contains(editor, `if slow { parts.append(String(localized: "Slow", table: "Advanced")) }`) {
		t.Error("a slow provider's row does not say Slow")
	}
	if !strings.Contains(editor, `.accessibilityLabel(Text("Waiting", tableName: "Advanced"))`) {
		t.Error("a queued measurement does not read Waiting from the Advanced table")
	}
	if strings.Contains(editor, `Text("Waiting")`) {
		t.Error("the editor still reads the menu badge's Waiting")
	}
	type catalog struct {
		Strings map[string]struct {
			Localizations map[string]struct {
				StringUnit struct {
					Value string `json:"value"`
				} `json:"stringUnit"`
			} `json:"localizations"`
		} `json:"strings"`
	}
	var advanced, localizable catalog
	if err := json.Unmarshal([]byte(reviewRead(t, "app/network/Shared/Resources/Advanced.xcstrings")), &advanced); err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal([]byte(reviewRead(t, "app/network/Shared/Resources/Localizable.xcstrings")), &localizable); err != nil {
		t.Fatal(err)
	}
	slow, ok := advanced.Strings["Slow"]
	if !ok || len(slow.Localizations) < 29 {
		t.Fatalf("Advanced.xcstrings has no Slow in the app's 29 languages")
	}
	waiting, ok := advanced.Strings["Waiting"]
	if !ok || len(waiting.Localizations) < 29 {
		t.Fatalf("Advanced.xcstrings has no Waiting in the app's 29 languages")
	}
	if got := waiting.Localizations["de"].StringUnit.Value; got != "Wartet" {
		t.Errorf("the speed check's Waiting is %q in German, expected Wartet", got)
	}
	if got := localizable.Strings["Waiting"].Localizations["de"].StringUnit.Value; got != "Ausstehend" {
		t.Errorf("the menu badge's Waiting is %q in German, expected Ausstehend", got)
	}
}

// The sign-in carousel's words, measured (scripts/measure_carousel_halo.swift):
// at least 4.5:1 on every pixel within 1 pt of a letter, over each slide's
// illustration and over the page, with the halo the app draws, the
// illustrations and the fonts the app ships.
func TestLightReviewCarouselHaloMeasured(t *testing.T) {
	var measurement struct {
		Minimum    float64  `json:"minimum"`
		ReachPt    float64  `json:"reach_pt"`
		FontsSHA   []string `json:"fonts_sha256"`
		HaloLayers []struct {
			Radius  float64 `json:"radius"`
			Opacity float64 `json:"opacity"`
		} `json:"halo_layers"`
		Slides []struct {
			Slide               string  `json:"slide"`
			Pixels              int     `json:"pixels"`
			LeastOnIllustration float64 `json:"least_on_illustration"`
			LeastOnPage         float64 `json:"least_on_page"`
			ImageSHA            string  `json:"image_sha256"`
		} `json:"slides"`
	}
	if err := json.Unmarshal([]byte(reviewRead(t, "scripts/carousel-halo-measurement.json")), &measurement); err != nil {
		t.Fatal(err)
	}
	if measurement.Minimum != 4.5 || measurement.ReachPt != 1 {
		t.Errorf("the measurement's floor is %.1f:1 within %.0f pt, expected 4.5:1 within 1 pt", measurement.Minimum, measurement.ReachPt)
	}
	if len(measurement.Slides) != 3 {
		t.Fatalf("the measurement has %d slides, the carousel 3", len(measurement.Slides))
	}
	script := reviewRead(t, "scripts/measure_carousel_halo.swift")
	sha := func(rel string) string {
		sum := sha256.Sum256([]byte(reviewRead(t, rel)))
		return hex.EncodeToString(sum[:])
	}
	images := regexp.MustCompile(`image: "(Assets\.xcassets/Images/LoginCarousel\d\.imageset/[^"]+)"`).FindAllStringSubmatch(script, -1)
	if len(images) != 3 {
		t.Fatalf("the script measures %d illustrations", len(images))
	}
	for i, slide := range measurement.Slides {
		if slide.Pixels < 1000 {
			t.Errorf("%s: only %d pixels measured", slide.Slide, slide.Pixels)
		}
		if slide.LeastOnIllustration < 4.5 || slide.LeastOnPage < 4.5 {
			t.Errorf("%s: the words read at %.2f:1 over the illustration and %.2f:1 over the page, under 4.5:1",
				slide.Slide, slide.LeastOnIllustration, slide.LeastOnPage)
		}
		if got := sha("app/network/" + images[i][1]); got != slide.ImageSHA {
			t.Errorf("%s changed since it was measured: run scripts/measure_carousel_halo.swift", images[i][1])
		}
	}
	for i, font := range []string{"app/network/Shared/Fonts/ABCGravity-Extended.otf", "app/network/Shared/Fonts/ABCGravity-ExtraCondensed.otf"} {
		if i >= len(measurement.FontsSHA) || sha(font) != measurement.FontsSHA[i] {
			t.Errorf("%s changed since the carousel was measured", font)
		}
	}
	// the halo measured is the app's
	manager := reviewCode(reviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	halo := regexp.MustCompile(`\.shadow\(color: ThemePalette\.textOverImageHalo(Core)?Color, radius: ([0-9.]+)\)`).FindAllStringSubmatch(
		manager[strings.Index(manager, "func textOverImageHalo() -> some View {"):], 4)
	if len(halo) != len(measurement.HaloLayers) {
		t.Fatalf("the app's halo has %d shadows, the measurement %d", len(halo), len(measurement.HaloLayers))
	}
	for i, layer := range halo {
		radius, _ := strconv.ParseFloat(layer[2], 64)
		opacity := 0.9
		if layer[1] == "Core" {
			opacity = 1
		}
		if radius != measurement.HaloLayers[i].Radius || opacity != measurement.HaloLayers[i].Opacity {
			t.Errorf("the app's halo shadow %d is radius %.1f at %.1f, measured %.1f at %.1f", i, radius, opacity,
				measurement.HaloLayers[i].Radius, measurement.HaloLayers[i].Opacity)
		}
	}
	// the words measured are the carousel's
	carousel := reviewRead(t, "app/network/Authenticate/LoginInitial/LoginCarousel.swift")
	for _, words := range []string{"See all the \\nworld's content", "Stay\\ncompletely\\nprivate and\\nanonymous", "Build the \\ninternet the \\nright way"} {
		if !strings.Contains(script, `words: "`+words+`"`) {
			t.Errorf("the script does not measure %q", words)
		}
		if !strings.Contains(carousel, strings.ReplaceAll(words, "\\n", "\n        ")) {
			t.Errorf("the carousel no longer says %q", words)
		}
	}
}

// The connect shape's outer edge takes the hairline under the light
// appearance (owner, 2026-12-07: "i thought you were putting a light gray
// outline around the connect shape on the connect screen?"): 1 pt of #101010
// at 16%, the drawer's hairline, which reads as #BBBEC2 on the #DCDFE4 page;
// none under the dark one. It strokes the globe mask's own path, so it
// follows the shape's steps and only its outer edge, never the button's
// circle or ring gap inside.
func TestLightReviewConnectShapeOutline(t *testing.T) {
	manager := reviewCode(reviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	if !strings.Contains(manager, "static let connectShapeOutlineColor = Color( dark: Color.clear, light: Color(hex: 0x101010, opacity: 0.16) )") {
		t.Error("the connect shape's outline is not the light hairline, none under the dark appearance")
	}
	if !strings.Contains(manager, "static let borderBaseColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.12), light: Color(hex: 0x101010, opacity: 0.16) )") {
		t.Error("the outline's light value is no longer the hairline's")
	}
	// #101010 at 16% over the page
	mix := func(shift uint) int {
		ink, page := uint32(0x101010), uint32(0xDCDFE4)
		return int(math.Round(0.16*float64(ink>>shift&0xFF) + 0.84*float64(page>>shift&0xFF)))
	}
	if got := fmt.Sprintf("%02X%02X%02X", mix(16), mix(8), mix(0)); got != "BBBEC2" {
		t.Errorf("the outline reads as #%s on the page, expected #BBBEC2", got)
	}

	button := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectButtonView.swift"))
	reviewInOrder(t, "the connect shape's outline", button,
		`.mask { Image("ur.symbols.globe") .resizable() .aspectRatio(contentMode: .fit) }`,
		".overlay { ConnectShapeOutline() .stroke(ThemePalette.connectShapeOutlineColor, lineWidth: 1 / max(canvasScale, 0.01)) }",
		".scaleEffect(canvasScale)")
	uses := 0
	for rel, code := range reviewAppSources(t) {
		if n := strings.Count(code, "ConnectShapeOutline()"); n > 0 {
			uses += n
			if rel != "app/network/Main/Connect/ConnectButton/ConnectButtonView.swift" {
				t.Errorf("%s strokes the connect shape's outline", rel)
			}
		}
	}
	if uses != 1 {
		t.Errorf("the connect shape's outline is drawn %d times, expected once, around the shape", uses)
	}

	// the outline's path is the mask's, point for point
	svg := reviewRead(t, "app/network/Assets.xcassets/Icons/ur.symbols.globe.imageset/ur.symbols.globe.svg")
	d := regexp.MustCompile(` d="([^"]+)"`).FindStringSubmatch(svg)
	if d == nil {
		t.Fatal("the globe mask has no path")
	}
	var want []string
	tokens := regexp.MustCompile(`[MCHVZ]|-?\d*\.?\d+`).FindAllString(d[1], -1)
	format := func(s string) string {
		v, _ := strconv.ParseFloat(s, 64)
		return strconv.FormatFloat(v, 'f', -1, 64)
	}
	var command string
	var x, y string
	for i := 0; i < len(tokens); {
		token := tokens[i]
		if strings.ContainsAny(token, "MCHVZ") {
			command = token
			i++
			continue
		}
		switch command {
		case "M":
			x, y = format(tokens[i]), format(tokens[i+1])
			want = append(want, x+","+y)
			i += 2
		case "C":
			for j := 0; j < 3; j++ {
				want = append(want, format(tokens[i+2*j])+","+format(tokens[i+2*j+1]))
			}
			x, y = format(tokens[i+4]), format(tokens[i+5])
			i += 6
		case "H":
			x = format(tokens[i])
			want = append(want, x+","+y)
			i++
		case "V":
			y = format(tokens[i])
			want = append(want, x+","+y)
			i++
		default:
			t.Fatalf("the globe mask's path has a %q command", command)
		}
	}
	outline := reviewCode(reviewRead(t, "app/network/Main/Connect/ConnectButton/ConnectShapeOutline.swift"))
	var got []string
	// the curves' end points come first in the Swift calls, their controls
	// after: put each curve back in the path's order
	call := regexp.MustCompile(`path\.(move|addLine|addCurve)\(to: point\(([-0-9.]+), ([-0-9.]+)\)(?:, control1: point\(([-0-9.]+), ([-0-9.]+)\), control2: point\(([-0-9.]+), ([-0-9.]+)\))?\)`)
	for _, m := range call.FindAllStringSubmatch(outline, -1) {
		switch m[1] {
		case "addCurve":
			got = append(got, format(m[4])+","+format(m[5]), format(m[6])+","+format(m[7]), format(m[2])+","+format(m[3]))
		default:
			got = append(got, format(m[2])+","+format(m[3]))
		}
	}
	if !strings.Contains(outline, "path.closeSubpath()") {
		t.Error("the outline's path is not closed")
	}
	if strings.Join(got, " ") != strings.Join(want, " ") {
		t.Errorf("the outline's path is not the globe mask's:\n got %v\nwant %v", got, want)
	}
	reviewInOrder(t, "ConnectShapeOutline", outline,
		"let scale = min(rect.width, rect.height) / 32",
		"let originX = rect.midX - 16 * scale",
		"let originY = rect.midY - 16 * scale")
}
