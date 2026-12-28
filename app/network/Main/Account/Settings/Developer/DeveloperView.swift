//
//  DeveloperView.swift
//  URnetwork
//
//  Created by Claude on 8/4/26.
//

import SwiftUI
import URnetworkSdk

/**
 * Developer tools for diagnosing connection problems: the logs, how much is
 * written to them, the address family of the control connections, and a
 * read-only view of what the live connection measured and which exits it holds.
 *
 * Nothing here changes how the connection picks or drops providers. Such
 * values belong in the code with their tests, not on a screen where one left
 * behind weakens somebody's connection.
 */
struct DeveloperView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var reliabilityStore: ReliabilityStore
    @EnvironmentObject var deviceManager: DeviceManager
    @Environment(\.presentationActive) private var presentationActive

    // the export outlives this screen, so its in-flight guard and its result
    // are held outside the view -- see DiagnosticExportState
    @ObservedObject private var exportState = DiagnosticExportState.shared
    // likewise held outside the view: the level is a property of the device,
    // not of this screen, and a write is an rpc that must not be abandoned
    // half-way by navigating back
    @ObservedObject private var verbosityState = LogVerbosityState.shared
    // held outside the view for the same reason, and for one more: the write
    // may be an rpc into the extension, and the row it drives is the one a
    // user reaches for when the api is unreachable
    @ObservedObject private var ipFamilyState = IpFamilyState.shared
    @State private var showLogPicker = false
    @State private var selectedLogNames: Set<String> = []

    // read what was recorded at startup; do NOT call configure() here, which
    // would re-point glog every time this view is constructed
    private var sharedRootUnavailableReason: String? {
        DiagnosticsLogLocation.sharedRootUnavailableReason
    }

    var body: some View {
        Form {

            introSection
            SidecarDeveloperSection()
            diagnosticsSection

            if reliabilityStore.connected {
                measurementsSection
                exitsSection
            }

        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
        // the 5s poll is an rpc into the packet tunnel extension: it runs only
        // while this screen is both on screen AND the app is presenting
        // (backgrounded app / hidden macOS window stops it), the same
        // three-part lifecycle the rest of the app uses
        .onAppear {
            reliabilityStore.setActive(presentationActive)
        }
        .task {
            // FIRST, ahead of the inventory's disk enumeration: restored by
            // the sdk across a relaunch and settable from three different
            // places, so what the row shows has to be re-read here rather than
            // carried over from the last appearance -- and until it resolves
            // the row renders its initial Automatic, which a tap in that
            // window would advance from as if it were the value in force, so
            // it goes first to close that window as early as possible.
            //
            // NOT free, unlike the rest of this screen's reads. The learned
            // demotion belongs to whichever process dialed, so with a device
            // the status half is an rpc into the extension rather than a cgo
            // call. Over the live loopback connection the app already holds
            // that is a sub-millisecond round trip, but a wedged extension
            // makes it the head of this chain -- bounded by the rpc keepalive
            // reaping the connection, after which the read falls back to this
            // process's own ledger.
            await ipFamilyState.refresh(device: deviceManager.device)
            // the inventory (and with it the total size and any unavailable
            // source) has to be on screen BEFORE the user commits to an
            // export, so it is read here rather than when the picker opens
            await exportState.refreshInventory(
                sharedRootUnavailableReason: sharedRootUnavailableReason)
            // the level survives a relaunch (the sdk persists and restores
            // it), so what the control shows has to come from the device on
            // every appearance rather than defaulting to 0
            await verbosityState.refresh(device: deviceManager.device)
        }
        .onChange(of: presentationActive) { active in
            reliabilityStore.setActive(active)
        }
        .onDisappear {
            reliabilityStore.setActive(false)
        }
    }

    // MARK: - Sections

    private var introSection: some View {
        Section {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                Text("Tools for diagnosing connection freezes.")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)

                if !reliabilityStore.connected {
                    // the diagnostics section below works while disconnected
                    // -- exporting the logs of a connection that will not come
                    // up is exactly when it is wanted -- so this must not tell
                    // the user the whole screen is dead
                    Text("Connect to use the live connection tools. Diagnostics below work either way.")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            .padding(.vertical, KitSpace.xs)
        }
    }

    /** Diagnostics: everything the client knows, as one file the user can send. */
    private var diagnosticsSection: some View {
        Section {
            // above the export actions, in the order the task is actually
            // performed: the level is chosen, the problem is reproduced, and
            // only then is a bundle exported. Raising it afterwards captures
            // nothing of what already happened
            verbosityRow
            if LogVerbosity.revealsDestinations(verbosityState.level) {
                destinationWarning
            }
            ipFamilyRow
            if let inventoryLabel = exportState.inventoryLabel {
                Text(inventoryLabel)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            ForEach(exportState.unavailableSources, id: \.self) { note in
                Text(note)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            actionRow("Export all logs (raw)", isEnabled: !exportState.isExporting) {
                exportBundle(redacted: false)
            }
            actionRow("Export redacted logs", isEnabled: !exportState.isExporting) {
                exportBundle(redacted: true)
            }
            // disabled while an export runs like the other three rows: its
            // handler re-reads the on-disk inventory, and that read is exactly
            // the work the running export is already doing
            actionRow("Choose logs…", isEnabled: !exportState.isExporting) {
                showLogPicker.toggle()
                Task {
                    await exportState.refreshInventory(
                        sharedRootUnavailableReason: sharedRootUnavailableReason)
                    // a checked file that has since rotated away would be
                    // dropped by the SDK filter without a word, so the picker
                    // would promise files the bundle does not contain
                    selectedLogNames.formIntersection(
                        Set(exportState.inventory.map { $0.name }))
                }
            }
            if showLogPicker {
                // identified by source+name, not name alone: glog names embed
                // the program and pid so a collision across processes is
                // unlikely, but nothing enforces it, and a duplicate id is a
                // SwiftUI diffing hazard
                ForEach(exportState.inventory, id: \.pickerRowId) { info in
                    Button {
                        if selectedLogNames.contains(info.name) {
                            selectedLogNames.remove(info.name)
                        } else {
                            selectedLogNames.insert(info.name)
                        }
                    } label: {
                        HStack {
                            Text(DiagnosticExportService.rowLabel(
                                source: info.source,
                                severity: info.severity,
                                byteCount: info.byteCount,
                                modifiedMillis: info.modifiedMillis))
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(
                                    selectedLogNames.contains(info.name)
                                        ? themeManager.currentTheme.accentTextColor
                                        : themeManager.currentTheme.textMutedColor)
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(DiagnosticExportService.selectionLabel(
                    fileCount: selectedLogNames.count,
                    byteCount: DiagnosticExportService.totalByteCount(
                        of: exportState.inventory.filter { selectedLogNames.contains($0.name) })))
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                // Disabled (and a no-op even if somehow tapped) with nothing
                // checked, or while an export is already running: an empty
                // selection means "no filter" to the SDK, which would
                // otherwise export every log file unredacted -- the opposite
                // of what this row's label promises.
                actionRow(
                    "Export selected",
                    isEnabled: !exportState.isExporting
                        && DiagnosticExportService.canExportSelection(selectedLogNames)
                ) {
                    guard DiagnosticExportService.canExportSelection(selectedLogNames) else { return }
                    exportBundle(redacted: false, selected: Array(selectedLogNames))
                }
            }
            if exportState.isExporting {
                Text("Exporting…")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            if let exportedBundle = exportState.bundle {
                ShareLink(item: exportedBundle) {
                    Text("Share \(exportedBundle.lastPathComponent)")
                        .font(themeManager.currentTheme.bodyFont)
                }
            }
            if let exportSummary = exportState.summary {
                Text(exportSummary)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
            if let exportError = exportState.errorMessage {
                Text(exportError)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        } header: {
            sectionHeader("Diagnostics")
        }
    }

    /**
     * How much the SDK writes to the log, as a stepper over the three levels
     * the `connect` package actually distinguishes.
     *
     * The value shown is what the DEVICE reports, not what was last tapped:
     * the binding's setter sends a level and the state republishes whatever
     * comes back from the device afterwards, so a level that was clamped or
     * never applied is visible here rather than silently assumed. Believing
     * you are capturing at 2 while the extension logs at 0 is the failure
     * this screen exists to prevent, not one it should introduce.
     *
     * With no device the row reads "Unavailable" and is inert. That is not
     * level 0: the logs come from the packet tunnel extension, so with
     * nothing read back the level in force there is unknown, and printing
     * "0 · Default" would be the guess the read-back exists to avoid.
     */
    private var verbosityRow: some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Stepper(
                value: Binding(
                    // clamped for the control only -- an out-of-range level
                    // an embedder set is still REPORTED as what it is, in the
                    // value label below. The stepper needs a number even when
                    // there is none to show; it is disabled in that state, so
                    // this fallback is never a value the user can act on or
                    // see.
                    get: { LogVerbosity.clamp(verbosityState.level ?? LogVerbosity.minimum) },
                    set: { newLevel in setLogVerbosity(newLevel) }
                ),
                in: LogVerbosity.range
            ) {
                HStack {
                    Text("Log detail")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    Spacer()
                    Text(LogVerbosity.valueLabel(verbosityState.level))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        // an unavailable row is not a setting value: it reads
                        // as muted text, not as a level in force
                        .foregroundColor(
                            verbosityState.level == nil
                                ? themeManager.currentTheme.textMutedColor
                                : themeManager.currentTheme.accentTextColor)
                }
            }
            // inert with no level read back (there is nothing to step from),
            // and held across a write, which is an rpc into the extension
            .disabled(
                deviceManager.device == nil
                    || verbosityState.level == nil
                    || verbosityState.isApplying)

            Text(LogVerbosity.detail(verbosityState.level))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, KitSpace.xs)
    }

    /**
     * Which address family the control plane dials over, as a row that cycles
     * Automatic -> Force IPv4 -> Force IPv6 on tap.
     *
     * ENABLED WITH NO DEVICE, unlike the verbosity row above it -- and that is
     * the point of the row, not an oversight. A user reaches for this when the
     * api is unreachable: signed out at the login screen, or with the tunnel
     * down and no device constructed. Gating it on a device would make it
     * inert in exactly the state it exists to rescue. `IpFamilyState.cycle`
     * falls back from the device to the network space to the process-global
     * setter so that there is always somewhere for the write to land.
     *
     * Held only while a write is in flight: with a device that write is an rpc
     * into the packet tunnel extension, so a second tap is refused rather than
     * queued behind it.
     */
    private var ipFamilyRow: some View {
        // `.disabled` alone is invisible here: `.plain` dims nothing of its
        // own and does not override an explicit `foregroundColor`, so the row
        // would look fully tappable while every tap is dropped by cycle's
        // in-flight guard. Muted the same way `actionRow` mutes a disabled
        // action -- one demoted-to-textMutedColor idiom for the whole screen.
        let isEnabled = !ipFamilyState.isApplying
        return VStack(alignment: .leading, spacing: KitSpace.xs) {
            Button(action: cycleIpFamily) {
                HStack {
                    // same words as android's dev_ip_family, the way "Log
                    // detail" is shared with dev_log_verbosity -- one name for
                    // one setting across the two support threads
                    Text("Control connections")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(
                            isEnabled
                                ? themeManager.currentTheme.textColor
                                : themeManager.currentTheme.textMutedColor)
                    Spacer()
                    Text(IpFamily.valueLabel(ipFamilyState.policy))
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(
                            isEnabled
                                ? themeManager.currentTheme.accentTextColor
                                : themeManager.currentTheme.textMutedColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)

            Text(IpFamily.detail(ipFamilyState.policy, status: ipFamilyState.status))
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, KitSpace.xs)
    }

    /**
     * Advances the policy. Both the device AND the network space are read
     * here, on the main actor, before the hop -- `DeviceManager` is main-actor
     * isolated, and the space is an independent published property rather than
     * something the state could re-derive from the device off the main actor.
     */
    private func cycleIpFamily() {
        let device = deviceManager.device
        let networkSpace = deviceManager.networkSpace
        Task {
            await ipFamilyState.cycle(device: device, networkSpace: networkSpace)
        }
    }

    /**
     * Shown for as long as the level is raised, and deliberately loud.
     *
     * At V(1) and above the logs name the destinations of real traffic, so
     * this is the difference between a bundle that is safe to send and one
     * that should not leave the device -- not a detail to discover after it
     * has been mailed to support.
     */
    private var destinationWarning: some View {
        HStack(alignment: .top, spacing: KitSpace.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(themeManager.currentTheme.dangerColor)
            Text(LogVerbosity.destinationWarning)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(KitSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: KitRadius.small)
                .fill(themeManager.currentTheme.dangerColor.opacity(0.15))
        )
        .overlay(
            RoundedRectangle(cornerRadius: KitRadius.small)
                .stroke(themeManager.currentTheme.dangerColor, lineWidth: 1)
        )
    }

    /**
     * Drives the level through the DEVICE, never the process-local
     * `SdkSetLogVerbosity`: the contract and transport logging happens in the
     * packet tunnel extension, and the app process is not where it is
     * produced. `deviceManager.device` is read here, on the main actor,
     * before the hop -- as with the export.
     */
    private func setLogVerbosity(_ level: Int) {
        let device = deviceManager.device
        Task {
            await verbosityState.setLevel(level, device: device)
        }
    }

    /**
     * The work itself, its in-flight guard and its result all live in
     * DiagnosticExportState, which outlives this view. Everything the export
     * needs from the environment is read here, on the main actor, before the
     * hop -- reading `deviceManager.device` off the main actor would itself be
     * unsafe.
     */
    private func exportBundle(redacted: Bool, selected: [String] = []) {
        let device = deviceManager.device
        let reason = sharedRootUnavailableReason

        Task {
            await exportState.export(
                redacted: redacted,
                selected: selected,
                device: device,
                sharedRootUnavailableReason: reason
            )
        }
    }

    /**
     * Measurements come first because they are what the rest of this screen
     * is for: how long a freeze felt says little, how many connections a
     * failure cost and how long they took to come back says it.
     */
    private var measurementsSection: some View {
        Section {
            let metrics = reliabilityStore.metrics ?? ReliabilityMetrics()

            Group {
                metricRow(
                    "Flows opened",
                    "Total since reset, so runs of different lengths compare",
                    value: "\(metrics.flowsOpened)"
                )
                // dial failures are independent of exit-loss events -- a
                // re-raced flow is one that did NOT cost an exit removal -- so
                // these stay always-shown beside flows opened rather than
                // behind the exit-loss guard below
                metricRow(
                    "Provider connect failures",
                    "Times a provider reported it could not open the upstream connection",
                    value: "\(metrics.dialFailuresIntercepted)"
                )
                metricRow(
                    "Moved to another exit",
                    "How many of those failures were quietly moved instead of hanging",
                    value: "\(metrics.flowsReraced)"
                )
                // provider-qualification proof-of-life: sent climbs within
                // seconds of connecting when the sweep is working. Always
                // shown -- a zero is itself the measurement when comparing
                // probe on vs off
                metricRow(
                    "Probes",
                    "Qualification probes this session",
                    value: "\(metrics.probesSent) sent / \(metrics.probesAnswered) answered"
                )
                metricRow(
                    "Busy probes",
                    "Liveness pings fired at stalled exits; acquitted ones answered and were kept, the removals the probe prevented",
                    value: "\(metrics.busyProbesSent) sent / \(metrics.busyProbesAcquitted) acquitted"
                )
                metricRow(
                    "Verdicts held",
                    "Convictions withheld because the phone's own uplink, not the provider, was silent (uplink / transport)",
                    value: "\(metrics.verdictsHeldUplinkStale) / \(metrics.verdictsHeldTransportDown)"
                )
                if 0 < metrics.removalsDeferred {
                    metricRow(
                        "Removals deferred",
                        "Removals the storm breaker held back after a correlated burst",
                        value: "\(metrics.removalsDeferred)"
                    )
                }
                // host suspends the pause detector caught -- rare and
                // device-specific, so shown only once it has fired
                if 0 < metrics.schedulerPausesDetected {
                    metricRow(
                        "Suspends caught",
                        "Host suspends the detector caught, each one a batch of verdicts held instead of executed on a just-resumed phone",
                        value: "\(metrics.schedulerPausesDetected)"
                    )
                }
                if 0 < metrics.flowsRebound {
                    metricRow(
                        "QUIC flows rebound",
                        "Flows moved to a warm exit inside a removal; accepted means the server took the path change without a re-dial",
                        value: "\(metrics.flowsRebound) (\(metrics.rebindsAccepted) accepted / \(metrics.rebindsRedialed) re-dialed)"
                    )
                }
            }

            // the loss numbers are meaningless until something has actually
            // failed, and showing zeros reads as "nothing is wrong" rather
            // than "nothing has been measured yet"
            Group {
                if metrics.exitLossEvents == 0 {
                    Text("No provider failures yet.")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                } else {
                    metricRow(
                        "Blast radius",
                        "Connections lost per provider failure. Lower is better",
                        value: "\(formatBlastRadius(metrics.meanFlowsLostPerExitLoss)) per failure"
                    )
                    metricRow(
                        "Worst single failure",
                        "The one the user actually feels",
                        value: "\(metrics.maxFlowsLostInOneEvent) connections"
                    )
                    metricRow(
                        "Recovery time",
                        "From an exit dying to that site answering again",
                        value: "avg \(formatDurationMillis(metrics.recoveryMeanMillis)), worst \(formatDurationMillis(metrics.recoveryMaxMillis))"
                    )
                    // read together with recovery time: a change that abandons
                    // flows instead of recovering them makes the average look
                    // better while this climbs
                    metricRow(
                        "Never came back",
                        "Sites abandoned rather than recovered",
                        value: "\(metrics.recoveryMissed) of \(metrics.flowsLostToExit)"
                    )
                }
            }

            actionRow("Reset measurements") {
                reliabilityStore.resetMetrics()
            }
        } header: {
            sectionHeader("Measurements")
        } footer: {
            footerText("What a provider failure costs. Reset, run a test, read back.")
        }
    }

    /**
     * Exit readout. A site split across exits shows up as flows spread over
     * several rows instead of collected on one.
     */
    private var exitsSection: some View {
        Section {
            if reliabilityStore.exits.isEmpty {
                Text("No exits. Connect first.")
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            } else {
                ForEach(reliabilityStore.exits) { exit in
                    exitRow(exit)
                }
            }
            actionRow("Refresh") {
                reliabilityStore.refresh()
            }
        } header: {
            sectionHeader("Exits")
        }
    }

    // MARK: - Rows

    private func rowLabel(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Text(title)
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(themeManager.currentTheme.textColor)
            Text(detail)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
    }

    private func sectionHeader(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .textCase(nil)
    }

    private func footerText(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textFaintColor)
    }

    /**
     * A tappable action, rendered as accent-colored text like the android
     * screen's actions rather than a bordered button.
     */
    private func actionRow(
        _ title: LocalizedStringKey, isEnabled: Bool = true, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(
                        isEnabled
                            ? themeManager.currentTheme.accentTextColor
                            : themeManager.currentTheme.textMutedColor)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }

    /** A read-only counter row: label and detail with a value in place of a control. */
    private func metricRow(
        _ title: LocalizedStringKey,
        _ detail: LocalizedStringKey,
        value: String
    ) -> some View {
        HStack(alignment: .top) {
            rowLabel(title, detail)
            Spacer()
            Text(value)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
        }
    }

    private func exitRow(_ exit: ReliabilityExit) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            HStack {
                Text(exit.label)
                    .font(themeManager.currentTheme.kitCodeFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                Spacer()
                Text("\(exit.flowCount) flows")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            Text(exit.stateLine)
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)

            // shown only when the exit has reported upstream dials it could
            // not open in the recent window -- the out-of-capacity signal the
            // re-race acts on
            if 0 < exit.dialFailureCount {
                Text("\(exit.dialFailureCount) failed dials")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }

            // the provider's security rules generation, once its first
            // diagnostics arrive. An exit with a lower number than the others
            // runs older rules
            if let policyGenerationLine = exit.policyGenerationLine {
                Text(verbatim: policyGenerationLine)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
            }
        }
        .padding(.vertical, KitSpace.xs)
    }
}

/** Sub-second as ms; otherwise seconds or minutes. */
private func formatDurationMillis(_ millis: Int64) -> String {
    if millis < 1000 {
        return "\(millis)ms"
    }
    if millis < 60_000 {
        let seconds = Double(millis) / 1000.0
        if seconds == seconds.rounded(.down) {
            return "\(Int64(seconds))s"
        }
        return "\(seconds)s"
    }
    return "\(millis / 60_000)m"
}

/**
 * Blast radius is a ratio, not a count -- 4.0 connections per failure is a
 * different claim from 4 -- so it keeps one decimal rather than rounding to
 * an integer that would hide a change between, say, 4.0 and 4.4.
 */
private func formatBlastRadius(_ value: Double) -> String {
    String(format: "%.1f", value)
}
