//
//  ComputePlansKept.swift
//  URnetwork
//
//  What the plan sheets were left with, on this device alone and apart for
//  each person: a payment on its way, what was typed for an enclave, and the
//  suggestion that comes next (T68). It holds no secret, and stays out of
//  every backup.
//

import CryptoKit
import Foundation

final class ComputePlansKept: @unchecked Sendable {
    struct Value: Codable, Equatable {
        /// the sdk's own text, which nothing here reads
        var state = ""
        var suggestionId = ""
    }

    static let shared = ComputePlansKept(
        folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("compute-plans", isDirectory: true)
    )

    /// nil keeps nothing
    private let folder: URL?
    /// one write after the other, and a read after each
    private let queue = DispatchQueue(label: "network.ur.compute.kept")

    init(folder: URL?) {
        self.folder = folder
    }

    /// Any thread.
    func value(of person: String) -> Value {
        queue.sync {
            guard let file = file(of: person), let data = try? Data(contentsOf: file) else { return Value() }
            return (try? JSONDecoder().decode(Value.self, from: data)) ?? Value()
        }
    }

    /// Any thread. It is on disk when this returns: the app may end next.
    func set(_ value: Value, of person: String) {
        queue.sync {
            guard var folder, let file = file(of: person), let data = try? JSONEncoder().encode(value) else { return }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            #if os(iOS)
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try? data.write(to: file, options: .atomic)
            #endif
        }
    }

    /// The file's name is a digest, which names no one.
    private func file(of person: String) -> URL? {
        guard !person.isEmpty else { return nil }
        let name = SHA256.hash(data: Data(person.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent(name + ".json")
    }
}
