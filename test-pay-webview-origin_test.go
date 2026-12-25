package main

import (
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
)

// The direct-download build's checkout web view (StripeCheckoutView.swift)
// takes the payment's word only from the pay pages' own top document, and
// loads only what the sdk's pay web view rules allow (sdk pay_web_view.go).
//
// The `urpay` script message handler is reachable from every frame on the
// page, and the coordinator took any message the checkout web view got,
// whichever frame posted it (Stripe's, a bank's 3D Secure frame) and whatever
// page was showing; a urnetwork:// navigation from any document handed back;
// every other navigation loaded; and a new window on any scheme went to
// NSWorkspace. Read from the source, since the view needs WebKit and the
// SDK: no root test can run them, and no Xcode runs here.
// Run: GOWORK=off go test -count=1 test-pay-webview-origin_test.go

const (
	payWebViewOriginView  = "app/network/Shared/Billing/StripeCheckoutView.swift"
	payWebViewOriginLinks = "app/network/Shared/Billing/StripeCheckoutLinks.swift"
)

// Swift source without its comments, every run of white space one space.
func payWebViewOriginSource(t *testing.T, relative string) string {
	t.Helper()
	_, source, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("cannot locate Apple source")
	}
	data, err := os.ReadFile(filepath.Join(filepath.Dir(source), relative))
	if err != nil {
		t.Fatal(err)
	}
	code := regexp.MustCompile(`(?s)/\*.*?\*/`).ReplaceAllString(string(data), " ")
	lines := strings.Split(code, "\n")
	for i, line := range lines {
		if at := strings.Index(line, "//"); 0 <= at && !strings.Contains(line[:at], `"`) {
			lines[i] = line[:at]
		}
	}
	return strings.Join(strings.Fields(strings.Join(lines, "\n")), " ")
}

// The text from `start` through the end of the declaration's braces.
func payWebViewOriginBody(t *testing.T, code string, start string) string {
	t.Helper()
	at := strings.Index(code, start)
	if at < 0 {
		t.Fatalf("missing %s", start)
	}
	open := strings.Index(code[at:], "{")
	if open < 0 {
		t.Fatalf("no body after %s", start)
	}
	depth := 0
	for i := at + open; i < len(code); i++ {
		switch code[i] {
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				return code[at : i+1]
			}
		}
	}
	t.Fatalf("unbalanced body after %s", start)
	return ""
}

func payWebViewOriginInOrder(t *testing.T, where string, code string, wants ...string) {
	t.Helper()
	at := 0
	for _, want := range wants {
		next := strings.Index(code[at:], want)
		if next < 0 {
			if strings.Contains(code, want) {
				t.Errorf("%s: out of order: %s", where, want)
			} else {
				t.Errorf("%s: missing: %s", where, want)
			}
			return
		}
		at += next + len(want)
	}
}

func TestCheckoutWebViewTakesThePayMessageOnlyFromThePayPagesTopDocument(t *testing.T) {
	view := payWebViewOriginSource(t, payWebViewOriginView)
	handler := payWebViewOriginBody(t, view, "func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) { guard message.name == StripeCheckoutLinks.payMessageHandler")
	payWebViewOriginInOrder(t, "the coordinator's message handler", handler,
		"guard let checkoutWebView, message.webView === checkoutWebView else { return }",
		"let frame = message.frameInfo",
		"let origin = StripeCheckoutLinks.origin( protocol: frame.securityOrigin.protocol, host: frame.securityOrigin.host, port: frame.securityOrigin.port )",
		"guard StripeCheckoutLinks.payMessageCounts(isMainFrame: frame.isMainFrame, origin: origin) else { return }",
		"parent.onPayMessage(message.body)")

	links := payWebViewOriginSource(t, payWebViewOriginLinks)
	counts := payWebViewOriginBody(t, links, "static func payMessageCounts(isMainFrame: Bool, origin: String) -> Bool")
	if !strings.Contains(counts, "isMainFrame && SdkIsPayWebViewMessageSource(origin)") {
		t.Errorf("%s: payMessageCounts no longer asks the sdk for the top document's origin", payWebViewOriginLinks)
	}
	origin := payWebViewOriginBody(t, links, "static func origin(protocol scheme: String, host: String, port: Int) -> String")
	payWebViewOriginInOrder(t, "origin(protocol:host:port:)", origin,
		"guard !scheme.isEmpty, !host.isEmpty else { return \"\" }",
		`return port == 0 ? "\(scheme)://\(host)" : "\(scheme)://\(host):\(port)"`)
}

func TestCheckoutWebViewNavigationsFollowTheSdkRules(t *testing.T) {
	links := payWebViewOriginSource(t, payWebViewOriginLinks)
	navigation := payWebViewOriginBody(t, links, "static func navigation(for url: URL, targetsNewWindow: Bool,")
	payWebViewOriginInOrder(t, "StripeCheckoutLinks.navigation", navigation,
		"targetsMainFrame: Bool = true, document: String = \"\") -> StripeCheckoutNavigation",
		"if isReturnURL(url) {",
		"guard SdkPayWebViewNavigationFor(url.absoluteString, document, false) == SdkPayWebViewNavigationHandBack else { return .refuse }",
		"return .handBack(parseReturn(url) ?? .checkoutFailed(code: nil, message: nil))",
		"if targetsNewWindow {",
		"case .nothing: return .refuse",
		"switch SdkPayWebViewNavigationFor(url.absoluteString, document, linkActivated && targetsMainFrame) {",
		"case SdkPayWebViewNavigationLoad: return .load",
		"case SdkPayWebViewNavigationSystemBrowser: return .openInBrowser",
		"default: return .refuse")
	if strings.Contains(navigation, "return .openInBrowser } return .load }") {
		t.Errorf("%s: navigation still loads whatever is not a return or a window", payWebViewOriginLinks)
	}

	view := payWebViewOriginSource(t, payWebViewOriginView)
	policy := payWebViewOriginBody(t, view, "func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { guard let url = navigationAction.request.url else { decisionHandler(.allow)")
	payWebViewOriginInOrder(t, "the coordinator's navigation policy", policy,
		"let source = navigationAction.sourceFrame",
		"let document = source.isMainFrame ? StripeCheckoutLinks.origin( protocol: source.securityOrigin.protocol, host: source.securityOrigin.host, port: source.securityOrigin.port ) : \"\"",
		"fromSubframe: !source.isMainFrame, targetsMainFrame: navigationAction.targetFrame?.isMainFrame ?? false, document: document",
		"case .handBack(let link): decisionHandler(.cancel) parent.onReturn(link)",
		"case .openInBrowser: decisionHandler(.cancel) if StripeCheckoutLinks.browserTakes(url) { parent.openInBrowser(url) }",
		"case .load: decisionHandler(.allow)",
		"case .refuse: decisionHandler(.cancel)")
	if !strings.Contains(links, "static func browserTakes(_ url: URL) -> Bool { SdkIsPayWebViewSystemBrowserUri(url.absoluteString) }") {
		t.Errorf("%s: browserTakes no longer asks the sdk", payWebViewOriginLinks)
	}
}
