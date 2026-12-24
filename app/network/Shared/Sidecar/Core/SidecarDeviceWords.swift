//
//  SidecarDeviceWords.swift
//  URnetwork
//
//  The sidecar's texts that name the device they are shown on: a phone, or a
//  computer. The Mac's app holds its models, storage and logs itself, as the
//  iPhone's does.
//

import Foundation

enum SidecarDeviceWords {
    #if os(macOS)
    static var modelDownloaded: String { sidecarText("models_downloaded_computer") }
    static var modelNoSpace: String { sidecarText("models_pull_no_space_computer") }
    static var modelRefused: String { sidecarText("models_pull_refused_computer") }
    static var modelRemove: String { sidecarText("models_remove_line_computer") }
    static var storageKeysMissing: String { sidecarText("storage_keys_missing_computer") }
    static var logs: String { sidecarText("support_attach_device_logs_computer") }
    #else
    static var modelDownloaded: String { sidecarText("models_downloaded") }
    static var modelNoSpace: String { sidecarText("models_pull_no_space") }
    static var modelRefused: String { sidecarText("models_pull_refused") }
    static var modelRemove: String { sidecarText("models_remove_line") }
    static var storageKeysMissing: String { sidecarText("storage_keys_missing") }
    static var logs: String { sidecarText("support_attach_device_logs") }
    #endif
}
