import Foundation
import URnetworkSdk

// the app's own two, of SidecarScreenReads.swift and SidecarSdkValues.swift
func sidecarValues<Element, Value>(_ count: Int?, _ get: (Int) -> Element?, _ value: (Element) -> Value) -> [Value] {
    (0..<(count ?? 0)).compactMap(get).map(value)
}

func sidecarDate(millis: Int64) -> Date? {
    millis == 0 ? nil : Date(timeIntervalSince1970: Double(millis) / 1000)
}

guard TeamSignInKeys(nil) == TeamSignInKeys(), !TeamSignInKeys(nil).isShown, TeamSignInKeys(nil).keys.isEmpty else {
    print("WRONG: a Team without keys: \(TeamSignInKeys(nil))")
    exit(1)
}
let key = SdkSidecarTeamSignInKey()
key.id_ = "k1"
key.madeMillis = 1000
let list = SdkSidecarTeamSignInKeyList()
list.values = [key]
let keys = SdkSidecarTeamSignInKeys()
keys.shown = true
keys.url = "https://ur.io/keys"
keys.keys = list
let shown = TeamSignInKeys(keys)
guard shown.isShown, shown.url == "https://ur.io/keys", shown.keys.map(\.id) == ["k1"], shown.keys[0].endsAt == nil else {
    print("WRONG: a Team with a key: \(shown)")
    exit(1)
}
print("sign-in keys: all right")
