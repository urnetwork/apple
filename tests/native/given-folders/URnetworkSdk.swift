import Foundation

// What GivenFolderFiles.swift uses of the sdk, by the names that the binding has.
public let SdkSidecarGivenFolderErrorNoFile = "no_file"
public let SdkSidecarGivenFolderErrorExists = "exists"
public let SdkSidecarGivenFolderErrorRight = "right"
public let SdkSidecarGivenFolderErrorGone = "gone"
public let SdkSidecarGivenFolderErrorAway = "away"
public let SdkSidecarGivenFolderErrorFailed = "failed"

public final class SdkSidecarGivenFolderCheck: NSObject {
    public var errorId = ""
    public var bookmark: Data?
    public var name = ""
}

public final class SdkSidecarGivenFolderFiles: NSObject {
    public var errorId = ""
    public var names: [String] = []
    public func addFolder(_ name: String?) { names.append((name ?? "") + "/") }
    public func addFile(_ name: String?, byteCount: Int64, modifiedMillis: Int64) { names.append(name ?? "") }
}

public final class SdkSidecarGivenFolderFile: NSObject {
    public var errorId = ""
    public var descriptor: Int32 = -1
}

public func SdkNewSidecarGivenFolderCheck() -> SdkSidecarGivenFolderCheck? { .init() }
public func SdkNewSidecarGivenFolderFiles() -> SdkSidecarGivenFolderFiles? { .init() }
public func SdkNewSidecarGivenFolderFile() -> SdkSidecarGivenFolderFile? { .init() }

public protocol SdkSidecarGivenFolderHostProtocol: NSObjectProtocol {
    func checkFolder(_ bookmark: Data?) -> SdkSidecarGivenFolderCheck?
    func listFolder(_ bookmark: Data?, directory: String?) -> SdkSidecarGivenFolderFiles?
    func openFile(_ bookmark: Data?, path: String?) -> SdkSidecarGivenFolderFile?
    func writeFile(_ bookmark: Data?, path: String?, data: Data?, replaces: Bool) -> String
    func removeFile(_ bookmark: Data?, path: String?) -> String
    func dropFolder(_ bookmark: Data?)
}
