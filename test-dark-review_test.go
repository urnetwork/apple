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
	"strconv"
	"strings"
	"testing"
)

// The dark theme review (owner, 2026-12-08: "All of it"), on iOS and macOS:
// #0039DE is a fill only under the dark appearance, so blue text, links,
// marks, the switch, ticks and icons are #638BFC, text on a blue tint the info
// blue, a label on the blue fill white, the idle status dot and the used-data
// and P2P series #2A60FF; the drawer and sheets #151515; the drawer's handle
// #C8C8C8 and its rule the hairline; inactive tabs #989898; disabled 38%; one
// danger color, icons included; faint text the secondary #989898 with
// decoration kept at #5A5A5A; control outlines white at 35%; one snackbar;
// location colors lightened for the dark cards; providers not added gray.
// Both palettes are pinned here with their floors: 4.5:1 for text and 3:1 for
// marks, on #DCDFE4 and #E9EBEF in light and on #101010, #151515, #1C1C1C and
// #242424 in dark.
//
// Swift cannot be built here, so this reads the sources.
// Run: GOWORK=off go test -count=1 test-dark-review_test.go

func darkReviewRoot(t *testing.T) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate the Apple source")
	}
	return filepath.Dir(source)
}

func darkReviewRead(t *testing.T, rel string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(darkReviewRoot(t), rel))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

// The code of a Swift source with its comments gone, every run of white space
// one space.
func darkReviewCode(source string) string {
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

func darkReviewInOrder(t *testing.T, where, code string, parts ...string) {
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

func darkReviewLuminance(hexColor string) float64 {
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

func darkReviewContrast(a, b string) float64 {
	la, lb := darkReviewLuminance(a), darkReviewLuminance(b)
	return (math.Max(la, lb) + 0.05) / (math.Min(la, lb) + 0.05)
}

// A palette role's two hex values: `static let name = Color( dark: Color(hex:
// 0x…), light: Color(hex: 0x…) )`, Color.white read as FFFFFF.
func darkReviewPalette(t *testing.T, manager, name string) (string, string) {
	t.Helper()
	head := "static let " + name + " = Color( dark: "
	at := strings.Index(manager, head)
	if at < 0 {
		t.Errorf("ThemePalette has no %s", name)
		return "000000", "000000"
	}
	rest := manager[at+len(head):]
	if next := strings.Index(rest, "static let "); next >= 0 {
		rest = rest[:next]
	}
	value := func(s string) string {
		if strings.HasPrefix(s, "Color.white") {
			return "FFFFFF"
		}
		if m := regexp.MustCompile(`^Color\(hex: 0x([0-9A-F]{6})\)`).FindStringSubmatch(s); m != nil {
			return m[1]
		}
		return ""
	}
	dark := value(rest)
	lightAt := strings.Index(rest, ", light: ")
	light := ""
	if lightAt >= 0 {
		light = value(rest[lightAt+len(", light: "):])
	}
	if dark == "" || light == "" {
		t.Errorf("ThemePalette.%s is not two hex colors", name)
	}
	return dark, light
}

// A colorset's dark and any (light) values.
func darkReviewColorset(t *testing.T, name string) (string, string) {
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
	if err := json.Unmarshal([]byte(darkReviewRead(t, "app/network/Assets.xcassets/"+name+".colorset/Contents.json")), &set); err != nil {
		t.Fatal(err)
	}
	var dark, light string
	for _, color := range set.Colors {
		c := color.Color.Components
		hexColor := strings.TrimPrefix(c["red"], "0x") + strings.TrimPrefix(c["green"], "0x") + strings.TrimPrefix(c["blue"], "0x")
		if len(color.Appearances) == 0 {
			light = hexColor
		} else {
			dark = hexColor
		}
	}
	return dark, light
}

var (
	darkReviewDarkSurfaces  = []string{"101010", "151515", "1C1C1C", "242424"}
	darkReviewLightSurfaces = []string{"DCDFE4", "E9EBEF"}
)

// Both palettes as decided, and their floors.
func TestDarkReviewBothPalettes(t *testing.T) {
	manager := darkReviewCode(darkReviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	color := darkReviewCode(darkReviewRead(t, "app/network/Shared/Extensions/Color.swift"))

	type role struct{ dark, light string }
	decided := map[string]role{
		"textColor":              {"FFFFFF", "101010"},
		"textMutedColor":         {"989898", "4A4D52"},
		"textFaintColor":         {"989898", "5C6066"},
		"faintDecorationColor":   {"5A5A5A", "5C6066"},
		"dangerColor":            {"FF6C58", "A0221A"},
		"accentTextColor":        {"638BFC", "0039DE"},
		"accentMarkColor":        {"638BFC", "2A60FF"},
		"accentDotColor":         {"2A60FF", "2A60FF"},
		"blueTintTextColor":      {"D6E6F4", "0039DE"},
		"drawerColor":            {"151515", "E9EBEF"},
		"sheetColor":             {"151515", "E9EBEF"},
		"sheetPresentationColor": {"151515", "E9EBEF"},
		"drawerHandleColor":      {"C8C8C8", "A9AEB6"},
		"snackbarColor":          {"1C1C1C", "101010"},
		"snackbarTextColor":      {"FFFFFF", "E9EBEF"},
		"connectShapeHoverColor": {"242424", "F1F3F7"},
		"connectNotAddedColor":   {"6B7280", "A9AEB6"},
		"connectFailedColor":     {"FF6C58", "E5351D"},
		"connectAddedColor":      {"87FB67", "1B8308"},
		"connectingStatusColor":  {"E6EA23", "9C7000"},
		"connectCircleColor":     {"0039DE", "2A60FF"},
		"primaryHoverColor":      {"0136CE", "2152E6"},
		"primaryPressedColor":    {"0234C5", "1A47CC"},
		"focusRingColor":         {"D6E6F4", "0039DE"},
	}
	values := map[string]role{}
	for name, want := range decided {
		dark, light := darkReviewPalette(t, manager, name)
		values[name] = role{dark, light}
		if dark != want.dark || light != want.light {
			t.Errorf("ThemePalette.%s is #%s dark and #%s light, decided #%s and #%s", name, dark, light, want.dark, want.light)
		}
	}
	for name, want := range map[string]role{"UrGreen": {"87FB67", "185710"}, "UrLightBlue": {"D6E6F4", "245785"}, "UrPink": {"ED8FFF", "A417B4"}, "UrElectricBlue": {"0039DE", "2A60FF"}} {
		dark, light := darkReviewColorset(t, name)
		values[name] = role{dark, light}
		if dark != want.dark || light != want.light {
			t.Errorf("%s is #%s dark and #%s light, decided #%s and #%s", name, dark, light, want.dark, want.light)
		}
	}
	match := regexp.MustCompile(`static let urAmber = Color\(dark: Color\(hex: "([0-9A-F]{6})"\), light: Color\(hex: "([0-9A-F]{6})"\)\)`).FindStringSubmatch(color)
	if match == nil {
		t.Fatal("Color.urAmber is not two hex colors")
	}
	values["urAmber"] = role{match[1], match[2]}
	// the control outline and the hairline, the review's alphas
	for _, want := range []string{
		"static let borderEmphasisColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.35), light: Color(hex: 0x101010, opacity: 0.35) )",
		"static let borderBaseColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.12), light: Color(hex: 0x101010, opacity: 0.16) )",
		"static let onBlueFillTextColor = Color.white",
		// the off part of a control, and the switch's thumb on and off
		"static let controlOffColor = Color( dark: Color(red: 1, green: 1, blue: 1, opacity: 0.35), light: Color(hex: 0x7A7F87) )",
		"static let switchThumbColor = Color( dark: Color.white, light: Color(hex: 0xF1F3F7) )",
	} {
		if !strings.Contains(manager, want) {
			t.Errorf("ThemePalette is not %s", want)
		}
	}
	if strings.Contains(manager, "drawerMultiplyColor") {
		t.Error("the drawer is still the raised color multiplied")
	}

	text := []string{"textColor", "textMutedColor", "textFaintColor", "dangerColor", "accentTextColor", "UrGreen", "UrLightBlue", "UrPink", "urAmber"}
	marks := []string{"accentMarkColor", "accentDotColor", "connectFailedColor", "connectAddedColor", "connectingStatusColor", "connectNotAddedColor"}
	for _, surface := range darkReviewDarkSurfaces {
		for _, name := range text {
			if ratio := darkReviewContrast(values[name].dark, surface); ratio < 4.5 {
				t.Errorf("dark text %s #%s is %.2f:1 on #%s, under 4.5:1", name, values[name].dark, ratio, surface)
			}
		}
		for _, name := range marks {
			if ratio := darkReviewContrast(values[name].dark, surface); ratio < 3 {
				t.Errorf("dark mark %s #%s is %.2f:1 on #%s, under 3:1", name, values[name].dark, ratio, surface)
			}
		}
	}
	for _, surface := range darkReviewLightSurfaces {
		for _, name := range []string{"textColor", "textMutedColor", "textFaintColor", "dangerColor", "accentTextColor", "UrGreen", "UrLightBlue", "UrPink", "urAmber", "blueTintTextColor"} {
			if ratio := darkReviewContrast(values[name].light, surface); ratio < 4.5 {
				t.Errorf("light text %s #%s is %.2f:1 on #%s, under 4.5:1", name, values[name].light, ratio, surface)
			}
		}
		for _, name := range []string{"accentMarkColor", "accentDotColor", "connectFailedColor", "connectingStatusColor", "focusRingColor"} {
			if ratio := darkReviewContrast(values[name].light, surface); ratio < 3 {
				t.Errorf("light mark %s #%s is %.2f:1 on #%s, under 3:1", name, values[name].light, ratio, surface)
			}
		}
	}
	// labels on fills, and the info blue on a blue tint on a card
	if ratio := darkReviewContrast("FFFFFF", values["UrElectricBlue"].dark); ratio < 4.5 {
		t.Errorf("white on the dark button blue is %.2f:1", ratio)
	}
	for _, fill := range []string{values["primaryHoverColor"].dark, values["primaryPressedColor"].dark} {
		if ratio := darkReviewContrast("FFFFFF", fill); ratio < 4.5 {
			t.Errorf("white on #%s is %.2f:1", fill, ratio)
		}
	}
	if ratio := darkReviewContrast(values["snackbarTextColor"].dark, values["snackbarColor"].dark); ratio < 4.5 {
		t.Errorf("the dark snackbar's text is %.2f:1", ratio)
	}
	tint := func(fg, ground string, alpha float64) string {
		f, _ := strconv.ParseUint(fg, 16, 32)
		g, _ := strconv.ParseUint(ground, 16, 32)
		mix := func(shift uint) uint64 {
			return uint64(math.Round(alpha*float64(f>>shift&0xFF) + (1-alpha)*float64(g>>shift&0xFF)))
		}
		return fmt.Sprintf("%02X%02X%02X", mix(16), mix(8), mix(0))
	}
	if ratio := darkReviewContrast(values["blueTintTextColor"].dark, tint(values["accentTextColor"].dark, "1C1C1C", 0.14)); ratio < 4.5 {
		t.Errorf("text on a blue tint on a dark card is %.2f:1", ratio)
	}
	// the control outline over the page
	if ratio := darkReviewContrast(tint("FFFFFF", "101010", 0.35), "101010"); ratio < 3 {
		t.Errorf("the dark control outline is %.2f:1", ratio)
	}
}

// #0039DE is a fill only under the dark appearance: the marks take
// accentMarkColor, the dots and series accentDotColor, and what is left on the
// action blue is a fill.
func TestDarkReviewBlueIsAFillOnly(t *testing.T) {
	root := darkReviewRoot(t)
	marks := map[string][]string{
		// the switch, the check box and the slider
		"app/network/Main/Sidecar/Kit/KitMarks.swift": {
			".fill(isOn ? ThemePalette.accentMarkColor : ThemePalette.controlOffColor)",
			"box.fill(ThemePalette.accentMarkColor)",
			".fill(ThemePalette.accentMarkColor) .frame(width: thumb, height: thumb)"},
		"app/network/Main/Connect/ProviderListItem/ProviderListItemView.swift": {".foregroundColor(isSelected ? ThemePalette.accentMarkColor : .clear)"},
		"app/network/Main/Connect/NetworkPeersSection.swift":                   {".foregroundColor(isSelected ? ThemePalette.accentMarkColor : .clear)"},
		"app/network/Main/Account/Earnings/EarningsTiles.swift":                {".foregroundColor(ThemePalette.accentMarkColor)"},
		"app/network/Main/Connect/AdvancedSettings/AdvancedSettingsEditor.swift": {
			".stroke(ThemePalette.accentMarkColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))"},
	}
	for rel, wants := range marks {
		code := darkReviewCode(darkReviewRead(t, rel))
		for _, want := range wants {
			if !strings.Contains(code, want) {
				t.Errorf("%s: not a mark in #638BFC: %s", rel, want)
			}
		}
	}
	dots := map[string]string{
		"app/network/Main/Connect/ConnectButton/StatusIndicator/ConnectStatusIndicator.swift": "default: return ThemePalette.accentDotColor",
		"app/network/Shared/Views/UsageBar.swift":                                             `String(localized: "Used"): ThemePalette.accentDotColor,`,
		"app/network/Shared/ViewModels/TransportSettingsStore.swift":                          "case .p2p: return ThemePalette.accentDotColor",
		"app/network/Shared/Views/DataInfoSheet.swift":                                        "color: ThemePalette.accentDotColor,",
	}
	for rel, want := range dots {
		if !strings.Contains(darkReviewCode(darkReviewRead(t, rel)), want) {
			t.Errorf("%s: not a dot or series in #2A60FF: %s", rel, want)
		}
	}
	// a label on the blue fill is white; text on a blue tint the info blue
	for _, rel := range []string{"app/network/Shared/Views/Stats/DnsLookupsSection.swift", "app/network/Shared/Views/Stats/SplitRulesView.swift", "app/network/Shared/Views/Stats/ContractDetailsView.swift"} {
		if !strings.Contains(darkReviewCode(darkReviewRead(t, rel)), ".foregroundColor(ThemePalette.onBlueFillTextColor) .padding(.horizontal, KitSpace.s) .padding(.vertical, KitSpace.s) .background(themeManager.currentTheme.accentColor)") {
			t.Errorf("%s: the chip's label on the blue fill is not white", rel)
		}
	}
	split := darkReviewCode(darkReviewRead(t, "app/network/Shared/Views/Stats/SplitRulesView.swift"))
	for _, want := range []string{
		`StateChip(text: "Pinned", color: .urElectricBlue, highlighted: true, fillLabelColor: ThemePalette.onBlueFillTextColor)`,
		`StateChip(text: "Included", color: .urElectricBlue, highlighted: true, fillLabelColor: ThemePalette.onBlueFillTextColor)`,
		".foregroundColor(highlighted ? (fillLabelColor ?? themeManager.currentTheme.onAccentTextColor) : color)",
		"let text = split ? themeManager.currentTheme.dangerColor : ThemePalette.blueTintTextColor",
	} {
		if !strings.Contains(split, want) {
			t.Errorf("SplitRulesView is not %s", want)
		}
	}

	// whatever still draws the action blue fills with it
	use := regexp.MustCompile(`[^\n]*(currentTheme\.accentColor|\.urElectricBlue)[^\n]*`)
	err := filepath.WalkDir(filepath.Join(root, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") || strings.Contains(path, "/Widgets/") || strings.HasSuffix(path, "ThemeManager.swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		for _, line := range use.FindAllString(string(data), -1) {
			trimmed := strings.TrimSpace(line)
			if strings.HasPrefix(trimmed, "//") {
				continue
			}
			if strings.Contains(trimmed, ".foregroundColor(") || strings.Contains(trimmed, ".stroke(") || strings.Contains(trimmed, ".tint(") || strings.Contains(trimmed, "return .urElectricBlue") {
				rel, _ := filepath.Rel(root, path)
				t.Errorf("%s draws the action blue as a mark: %s", rel, trimmed)
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
}

// The drawer and sheets are #151515: the drawer's own color, no multiply,
// its handle #C8C8C8 and its rule the hairline; the tab bar the page with
// #989898 items; buttons darker under the pointer in both themes and disabled
// at 38%; fields with the control outline and the typed text; the snackbar's
// colors; faint decoration kept apart; location colors lightened for the dark
// cards.
func TestDarkReviewSurfacesAndStates(t *testing.T) {
	for _, rel := range []string{"app/network/Main/Connect/ConnectView-iOS.swift", "app/network/Main/Connect/ConnectActions/ConnectActions.swift"} {
		code := darkReviewCode(darkReviewRead(t, rel))
		if !strings.Contains(code, "Rectangle() .fill(ThemePalette.drawerColor)") || strings.Contains(code, ".colorMultiply(") {
			t.Errorf("%s: the drawer is not #151515 without a multiply", rel)
		}
	}
	drawer := darkReviewCode(darkReviewRead(t, "app/network/Main/Connect/ConnectView-iOS.swift"))
	darkReviewInOrder(t, "the drawer's header", drawer,
		"RoundedRectangle(cornerRadius: 2) .fill(ThemePalette.drawerHandleColor)",
		"Rectangle() .fill(themeManager.currentTheme.borderBaseColor) .frame(height: 1)")
	header := drawer[strings.Index(drawer, "RoundedRectangle(cornerRadius: 2) .fill(ThemePalette.drawerHandleColor)"):]
	header = header[:strings.Index(header, ".background(")]
	if strings.Contains(header, "Divider()") {
		t.Error("the drawer's rule is still the system's Divider")
	}

	tabs := darkReviewCode(darkReviewRead(t, "app/network/iOS/Navigation/MainTabView.swift"))
	for _, want := range []string{
		"dark: UIColor(red: 0x98 / 255.0, green: 0x98 / 255.0, blue: 0x98 / 255.0, alpha: 1),",
		"appearance.backgroundColor = UIColor( dark: UIColor(red: 0x10 / 255.0, green: 0x10 / 255.0, blue: 0x10 / 255.0, alpha: 1),",
	} {
		if !strings.Contains(tabs, want) {
			t.Errorf("MainTabView is not %s", want)
		}
	}
	if strings.Contains(tabs, "UIColor.systemGray") {
		t.Error("the tab bar still draws the system's gray")
	}

	button := darkReviewCode(darkReviewRead(t, "app/network/Shared/Views/Components/UrButton.swift"))
	for _, want := range []string{"darkens: style == .primary, radius: KitRadius.group,", "if enabled || isProcessing { 1 } else { 0.38 }"} {
		if !strings.Contains(button, want) {
			t.Errorf("UrButton is not %s", want)
		}
	}
	if strings.Contains(button, "0.3 :") || strings.Contains(button, "colorScheme != .dark") {
		t.Error("UrButton still keeps its old dark states")
	}

	// the one field: the control outline at rest, the blue mark focused
	field := darkReviewCode(darkReviewRead(t, "app/network/Shared/Views/Components/UrTextField/UrTextField.swift"))
	if !strings.Contains(field, ".kitFieldBox(isFocused: isEnabled && isFocused, isWrong: validationState == .invalid)") || strings.Contains(field, "Divider()") {
		t.Error("the sign-in field is not the kit's box")
	}
	box := darkReviewCode(darkReviewRead(t, "app/network/Main/Sidecar/Kit/KitMarks.swift"))
	if !strings.Contains(box, ": isFocused ? ThemePalette.accentMarkColor : ThemePalette.borderEmphasisColor") {
		t.Error("the field's edge is not the control outline at rest and the blue mark focused")
	}
	if n := strings.Count(field, ".foregroundColor(themeManager.currentTheme.textColor)"); n != 4 {
		t.Errorf("the fields draw typed text in the text color %d of 4 times", n)
	}

	snackbar := darkReviewCode(darkReviewRead(t, "app/network/Shared/Views/Components/UrSnackbar/UrSnackBar.swift"))
	darkReviewInOrder(t, "UrSnackBar", snackbar,
		".background(ThemePalette.snackbarColor)",
		".foregroundColor(ThemePalette.snackbarTextColor)",
		".stroke(themeManager.currentTheme.borderBaseColor, lineWidth: 1)")

	// decoration keeps #5A5A5A, text and meaningful icons take #989898
	decoration := 0
	for _, rel := range []string{
		"app/network/Shared/Views/Components/Skeleton.swift",
		"app/network/Shared/Views/UsageBar.swift",
		"app/network/Shared/Views/Stats/SplitRulesView.swift",
		"app/network/Shared/Views/Stats/SplitTunnelAppsSection.swift",
		"app/network/Shared/Views/CryptoPay/PaymentMethodRowView.swift",
		"app/network/Shared/Views/Introduction/IntroductionTopBar.swift",
	} {
		decoration += strings.Count(darkReviewCode(darkReviewRead(t, rel)), "ThemePalette.faintDecorationColor")
	}
	if decoration < 13 {
		t.Errorf("only %d decorative uses keep the faint gray", decoration)
	}
	for _, rel := range []string{"app/network/Authenticate/CreateNetworkVerify/CreateNetworkVerifyView.swift", "app/network/Main/Account/Settings/AddAuthSheet.swift"} {
		if !strings.Contains(darkReviewCode(darkReviewRead(t, rel)), "isFocused ? ThemePalette.accentMarkColor : themeManager.currentTheme.borderEmphasisColor,") {
			t.Errorf("%s: the field's edge is not the control outline at rest and the blue mark focused", rel)
		}
	}

	// location colors: lightened for the dark cards, Android's rule
	utils := darkReviewCode(darkReviewRead(t, "app/network/Shared/Utilities/ProviderUtils.swift"))
	darkReviewInOrder(t, "ProviderUtils dark data colors", utils,
		"let dataColorDarkSurfaces = [0x1C1C1C, 0x242424]",
		"let dark = DataColorCache.shared.lightenedForDark(rgb)",
		"return Color(dark: color(dark), light: color(light))",
		"func dataColorLightenedForDark(_ rgb: Int) -> Int {",
		"while !passes(candidate) && l < 1 { l = min(1, l + dataColorLightnessStep) candidate = dataColorRGB(h: h, s: s, l: l) }")
	lighten := func(rgb uint32) uint32 {
		passes := func(c uint32) bool {
			for _, s := range []string{"1C1C1C", "242424"} {
				if darkReviewContrast(fmt.Sprintf("%06X", c), s) < 3 {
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
		for !passes(candidate) && l < 1 {
			l = math.Min(1, l+0.02)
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
	// Germany, Spain, Malaysia, Nigeria, black: the review's darkest
	for _, sdkColor := range []uint32{0x663F46, 0xB41F43, 0x0B0B45, 0x10301A, 0x000000} {
		got := lighten(sdkColor)
		for _, s := range []string{"1C1C1C", "242424"} {
			if ratio := darkReviewContrast(fmt.Sprintf("%06X", got), s); ratio < 3 {
				t.Errorf("#%06X lightens to #%06X, %.2f:1 on #%s", sdkColor, got, ratio, s)
			}
		}
	}
}

// Row arrows read (owner, 2026-12-08: "Readable gray on all"): every chevron
// takes a readable role, the faint text or the secondary (#989898 under the
// dark appearance), never the decorative #5A5A5A role.
func TestDarkReviewChevronsReadable(t *testing.T) {
	root := darkReviewRoot(t)
	chevron := regexp.MustCompile(`Image\(systemName: "chevron[^"]*"\)`)
	readable := 0
	err := filepath.WalkDir(filepath.Join(root, "app/network"), func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		code := darkReviewCode(string(data))
		for _, loc := range chevron.FindAllStringIndex(code, -1) {
			// the chevron's modifiers: up to the next view it does not style
			chain := code[loc[1]:]
			for _, next := range []string{"Image(", "Text(", "Spacer(", "VStack", "HStack", "Button("} {
				if at := strings.Index(chain, next); at >= 0 {
					chain = chain[:at]
				}
			}
			rel, _ := filepath.Rel(root, path)
			if strings.Contains(chain, "faintDecorationColor") {
				t.Errorf("%s: a chevron in the decorative gray", rel)
			}
			if strings.Contains(chain, "textFaintColor") || strings.Contains(chain, "textMutedColor") {
				readable++
			}
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if readable < 20 {
		t.Errorf("only %d chevrons take a readable gray", readable)
	}
	// the five in the faint text: readable, #989898 under the dark appearance
	for _, rel := range []string{
		"app/network/Shared/Views/ExtenderProvideRow.swift",
		"app/network/Shared/Views/ProvideModeRow.swift",
		"app/network/Shared/Views/Stats/TransportDistributionBar.swift",
		"app/network/Main/Account/Earnings/ProviderStatsSection.swift",
		"app/network/Main/Connect/ConnectStatsSections.swift",
	} {
		code := darkReviewCode(darkReviewRead(t, rel))
		at := strings.Index(code, `Image(systemName: "chevron.right")`)
		if at < 0 || !strings.Contains(code[at:min(len(code), at+240)], "textFaintColor") {
			t.Errorf("%s: its chevron is not in the faint text", rel)
		}
	}
	manager := darkReviewCode(darkReviewRead(t, "app/network/Shared/Theme/ThemeManager.swift"))
	if dark, _ := darkReviewPalette(t, manager, "textFaintColor"); dark != "989898" {
		t.Errorf("the faint text is #%s under the dark appearance, not the readable #989898", dark)
	}
}
