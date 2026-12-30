import Foundation

// What TeamSignInKeys.swift reads of the sdk, by the names that the binding has.
public final class SdkSidecarTeamSignInKey: NSObject {
    public var id_ = ""
    public var stateId = ""
    public var madeMillis: Int64 = 0
    public var endMillis: Int64 = 0
    public var pem = ""
    public var canUse = false
}

public final class SdkSidecarTeamSignInKeyList: NSObject {
    public var values: [SdkSidecarTeamSignInKey] = []
    public func len() -> Int { values.count }
    public func get(_ index: Int) -> SdkSidecarTeamSignInKey? { values[index] }
}

public final class SdkSidecarTeamSignInKeys: NSObject {
    public var shown = false
    public var url = ""
    public var keys: SdkSidecarTeamSignInKeyList?
    public var canMake = false
    public var making = false
    public var canNew = false
    public var reasonId = ""
}
