import Foundation
import URnetworkSdk

// The phone's own code for a folder that the person gave, on the Mac's file system and its file coordination.
var failures = 0
func check(_ right: Bool, _ what: String) {
    if !right {
        failures += 1
        print("WRONG: \(what)")
    }
}

let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
let folder = root.appendingPathComponent("given")
try FileManager.default.createDirectory(at: folder.appendingPathComponent("notes"), withIntermediateDirectories: true)
try Data("theirs".utf8).write(to: folder.appendingPathComponent("notes/a.txt"))
try Data("secret".utf8).write(to: root.appendingPathComponent("beside.txt"))
try FileManager.default.createSymbolicLink(
    at: folder.appendingPathComponent("link.txt"), withDestinationURL: root.appendingPathComponent("beside.txt")
)

let bookmark = Data(folder.path.utf8)
let files = GivenFolderFiles(grants: .init(
    make: { Data($0.path.utf8) },
    open: { (URL(fileURLWithPath: String(decoding: $0, as: UTF8.self)), false) },
    start: { _ in true },
    stop: { _ in }
))
func text(_ path: String) -> String? {
    guard let file = files.openFile(bookmark, path: path), file.errorId.isEmpty else { return nil }
    let handle = FileHandle(fileDescriptor: file.descriptor, closeOnDealloc: true)
    return String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self)
}

check(files.checkFolder(bookmark)?.name == "given", "the folder has its name")
check(text("notes/a.txt") == "theirs", "a file of the folder is read")
check(files.listFolder(bookmark, directory: "")?.names == ["notes/"], "the list has the folder and not the link")
check(files.writeFile(bookmark, path: "new/b.txt", data: Data("one".utf8), replaces: false) == "", "a file is made")
check(files.writeFile(bookmark, path: "new/b.txt", data: Data("two".utf8), replaces: false) == SdkSidecarGivenFolderErrorExists,
      "one that is there isn't made again")
check(text("new/b.txt") == "one", "and keeps its bytes")
check(files.writeFile(bookmark, path: "new/b.txt", data: Data("two".utf8), replaces: true) == "", "it is replaced")
check(text("new/b.txt") == "two", "and has the new bytes")
check(files.removeFile(bookmark, path: "new/b.txt") == "", "it is deleted")
check(text("new/b.txt") == nil, "and gone")
for path in ["../beside.txt", "link.txt", "notes/../../beside.txt"] {
    check(text(path) == nil, "\(path) isn't read")
    check(files.writeFile(bookmark, path: path, data: Data("changed".utf8), replaces: true) != "", "\(path) isn't written")
}
check(try String(contentsOf: root.appendingPathComponent("beside.txt"), encoding: .utf8) == "secret", "the file beside it is as it was")
try? FileManager.default.removeItem(at: root)
if failures == 0 {
    print("given folders: all right")
}
exit(failures == 0 ? 0 : 1)
