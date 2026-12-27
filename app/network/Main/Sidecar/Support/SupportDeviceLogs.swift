//
//  SupportDeviceLogs.swift
//  URnetwork
//
//  This device's logs for a message to support (sdk,
//  sidecar_support_device_logs.go): masked there, shown whole before anything of
//  them goes, and what goes is what was shown.
//

import SwiftUI
import URnetworkSdk

/// Has the app's other processes write down what they still hold, before the
/// logs are read. The sdk reads the files itself.
final class SupportDeviceLogs: NSObject, SdkSidecarDeviceLogsHostProtocol {
    /// On an sdk thread, which may wait. The sdk goes on after 5 seconds.
    func prepareDeviceLogs() -> String {
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await TunnelDiagnosticsFlush.requestExtensionFlush()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 4)
        #if os(macOS) && DIRECT_DOWNLOAD
        // the app can't read the system extension's logs where they are
        SystemExtensionLogMirror.sync()
        #endif
        return ""
    }
}

/// The switch, with what goes behind it. Turning it on shows the text first.
struct SupportDeviceLogsRows: View {
    let logs: SupportScreen.DeviceLogs
    let controller: SupportController?

    private var isAdded: Bool { logs.stateId == SdkSidecarSupportDeviceLogsAdded }
    private var hasFailed: Bool { logs.stateId == SdkSidecarSupportDeviceLogsFailed }

    var body: some View {
        KitSection {
            KitGroup {
                KitRow(
                    title: title,
                    supporting: hasFailed
                        ? sidecarText("support_device_logs_failed")
                        : isAdded ? sidecarSize(logs.byteCount) : sidecarText("support_device_logs_hint"),
                    end: logs.stateId == SdkSidecarSupportDeviceLogsReading
                        ? .busy
                        : .toggle(isOn: isAdded) { isOn in
                            isOn ? controller?.readDeviceLogs() : controller?.removeDeviceLogs()
                        },
                    isEnabled: controller != nil, isWhole: true
                )
                if isAdded {
                    KitRow(title: sidecarText("support_preview"), end: .go()) { controller?.readDeviceLogs() }
                }
                if hasFailed {
                    KitRow(title: String(localized: "Retry"), isEnabled: controller != nil) {
                        controller?.readDeviceLogs()
                    }
                }
            }
        }
    }

    private var title: String {
        #if os(iOS)
        return sidecarText("support_attach_device_logs")
        #else
        return sidecarText("support_attach_device_logs_computer")
        #endif
    }
}

/// All of the text, to the letter as it goes.
struct SupportDeviceLogsSheet: View {
    let logs: SupportScreen.DeviceLogs
    let controller: SupportController?

    var body: some View {
        KitSheet(heading: sidecarText("support_device_logs_title")) {
            KitPlainText(text: sidecarText("support_device_logs_warning"))
                .padding(.vertical, KitSpace.gap(.block))
            ForEach(0..<logs.partCount, id: \.self) { index in
                SupportDeviceLogsPart(index: index, controller: controller)
            }
        } foot: {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                if !logs.canAdd {
                    KitNote(text: sidecarText("support_device_logs_files_full"), tone: .caution)
                }
                KitButtonPair(
                    secondary: KitAction(label: String(localized: "Cancel")) { controller?.closeDeviceLogs() },
                    primary: KitAction(
                        label: sidecarText("support_device_logs_add"), isEnabled: logs.canAdd && controller != nil
                    ) { controller?.addDeviceLogs() }
                )
            }
        }
    }
}

/// One part, read once it comes near the screen.
private struct SupportDeviceLogsPart: View {
    @EnvironmentObject private var themeManager: ThemeManager

    let index: Int
    let controller: SupportController?

    @State private var text: String?

    var body: some View {
        Text(verbatim: text ?? "")
            .font(themeManager.currentTheme.kitCodeFont)
            .foregroundColor(themeManager.currentTheme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, minHeight: text == nil ? KitSpace.row * 8 : nil, alignment: .topLeading)
            .environment(\.layoutDirection, .leftToRight)
            .onAppear {
                if text == nil {
                    text = controller?.deviceLogsPart(index)
                }
            }
    }
}
