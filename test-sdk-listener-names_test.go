package main

import (
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

// Swift shortens the name of an Objective-C method as it imports it: a name
// with a preposition between its words is split there, and what follows goes
// to the argument's label. signInMethodsChanged: of the sdk's binding is
// sign(inMethodsChanged:) in Swift. A listener that implements the binding's
// own spelling, or a call that uses it, doesn't compile, which only an Xcode
// build would say.

// The prepositions Swift splits a name at, those a listener's name can hold.
var listenerNamePrepositions = map[string]bool{
	"above": true, "after": true, "along": true, "alongside": true, "as": true, "at": true, "before": true, "below": true,
	"by": true, "following": true, "for": true, "from": true, "given": true, "in": true, "including": true, "inside": true,
	"into": true, "matching": true, "of": true, "on": true, "passing": true, "preceding": true, "since": true, "to": true,
	"until": true, "using": true, "via": true, "when": true, "with": true, "within": true,
}

var listenerNameWord = regexp.MustCompile(`[A-Z]?[a-z0-9]+|[A-Z]+`)

// Whether Swift splits the name of a method with one unlabeled argument.
func splitsInSwift(name string) bool {
	words := listenerNameWord.FindAllString(name, -1)
	for i := 1; i < len(words)-1; i++ {
		if listenerNamePrepositions[strings.ToLower(words[i])] {
			return true
		}
	}
	return false
}

var sdkListenerType = regexp.MustCompile(`\b(?:class|actor|struct|extension)\s+(\w+)[^{\n]*\bSdk\w+Protocol\b[^{]*\{`)

// A static one, or a class's own, is Swift's own helper: an sdk protocol asks for none.
var unlabeledMethod = regexp.MustCompile(`(\b(?:static|class)\s+)?\bfunc\s+(\w+)\(\s*_\s`)

// The methods of a source's sdk listeners that don't have Swift's name, and
// how many methods were read. A type's own method is none that a protocol of
// the sdk asks for.
func splitListenerMethods(source string) (split []string, readCount int) {
	for _, match := range sdkListenerType.FindAllStringSubmatchIndex(source, -1) {
		depth, end := 1, match[1]
		for ; 0 < depth && end < len(source); end++ {
			switch source[end] {
			case '{':
				depth++
			case '}':
				depth--
			}
		}
		for _, method := range unlabeledMethod.FindAllStringSubmatch(source[match[1]:end], -1) {
			if method[1] != "" {
				continue
			}
			readCount++
			if splitsInSwift(method[2]) {
				split = append(split, source[match[2]:match[3]]+"."+method[2])
			}
		}
	}
	return
}

// A call that opens one of the sdk's controllers or adds a listener to one.
var sdkControllerCall = regexp.MustCompile(`\.(open\w+ViewController|add\w+Listener)\(`)

// The controller calls of a source that don't have Swift's name, and how many
// calls were read.
func splitControllerCalls(source string) (split []string, readCount int) {
	for _, match := range sdkControllerCall.FindAllStringSubmatch(source, -1) {
		readCount++
		if splitsInSwift(match[1]) {
			split = append(split, match[1])
		}
	}
	return
}

func TestSdkListenersHaveSwiftsNames(t *testing.T) {
	readCount, callCount := 0, 0
	err := filepath.WalkDir("app", func(path string, entry fs.DirEntry, err error) error {
		if err != nil || entry.IsDir() || !strings.HasSuffix(path, ".swift") {
			return err
		}
		source, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		split, count := splitListenerMethods(string(source))
		readCount += count
		for _, method := range split {
			t.Errorf("%s: %s is split at its preposition in Swift, so the sdk's protocol asks for the split name", path, method)
		}
		calls, count := splitControllerCalls(string(source))
		callCount += count
		for _, call := range calls {
			t.Errorf("%s: %s is split at its preposition in Swift, so the sdk has it by the split name only", path, call)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if readCount < 50 {
		t.Fatalf("only %d listener methods read, the search no longer finds them", readCount)
	}
	if callCount < 20 {
		t.Fatalf("only %d controller calls read, the search no longer finds them", callCount)
	}
}

func TestSplitListenerNameIsFound(t *testing.T) {
	listener := "final class Listener: NSObject, SdkSignInMethodsListenerProtocol {\n    func %(_ snapshot: SdkSignInMethodsSnapshot?) {\n    }\n}\n"
	for name, want := range map[string]int{"signInMethodsChanged": 1, "connectionStatusChanged": 0, "optimizeChanged": 0} {
		if split, count := splitListenerMethods(strings.Replace(listener, "%", name, 1)); len(split) != want || count != 1 {
			t.Errorf("%s: found %v in %d methods, want %d", name, split, count, want)
		}
	}
	if split, _ := splitListenerMethods(strings.Replace(listener, "%(_ snapshot", "sign(inMethodsChanged snapshot", 1)); len(split) != 0 {
		t.Errorf("Swift's own name is reported: %v", split)
	}
	if split, count := splitListenerMethods(strings.Replace(strings.Replace(listener, "func %", "static func %", 1), "%", "nameInCloud", 1)); len(split) != 0 || count != 0 {
		t.Errorf("a type's own method is read as the listener's: %v in %d", split, count)
	}
	helper := "    static func nameInCloud(_ name: String) -> String {\n    }\n}\n"
	if split, count := splitListenerMethods(strings.Replace(strings.Replace(listener, "%", "signInMethodsChanged", 1), "}\n}\n", "}\n"+helper, 1)); len(split) != 1 || count != 1 {
		t.Errorf("beside a static helper: found %v in %d methods", split, count)
	}
	calls, count := splitControllerCalls("space?.openSignInMethodsViewController(list)\nspace?.openWalletViewController()\ncontroller.addSignInMethodsListener(it)\nspace?.openSign(inMethodsViewController: list)\n")
	if strings.Join(calls, " ") != "openSignInMethodsViewController addSignInMethodsListener" || count != 3 {
		t.Errorf("found the calls %v in %d", calls, count)
	}
}
