//
//  SessionsView.swift
//  URnetwork
//
//  Account > Sessions (server/session/REVOKE-UI-FINAL.md): every signed-in
//  session of the account, each signed out after a confirmation. The device
//  sign-ins come first, this app's at the top, a page at a time with Show
//  more; then one collapsible group per kind of client (hosted proxies, API
//  clients, paired devices, other clients) with its count, whose rows open a
//  page at a time too. iOS swipes a row left to reveal Sign out and pulls to
//  refresh; macOS has a trailing Sign out button, a context menu and a
//  toolbar refresh. The session ID is copied from the row's context menu
//  (a long press on iOS). SessionsStore drives the SDK controller, which
//  holds the whole list; the list here makes only the rows it shows, so a
//  long list stays cheap.
//

import SwiftUI
import URnetworkSdk

struct SessionsView: View {

    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject private var sidecarHost: SidecarHost
    @Environment(\.presentationActive) private var presentationActive
    @Environment(\.signOutHere) private var signOutHere

    @StateObject private var store: SessionsStore
    // whether the payout key on this device isn't saved, for this app's own
    // sign out's warning: read on the store's queue, off the main actor, as
    // the screen shows and again as a confirmation opens (readKeyNeedsBackup)
    @State private var keyNeedsBackup = false

    init(api: SdkApi) {
        _store = StateObject(wrappedValue: SessionsStore(owner: api))
    }

    var body: some View {
        // relative times move on while the screen shows; the controller's
        // own polls refresh the data
        TimelineView(.periodic(from: .now, by: 30)) { context in
            sessionsList(now: context.date)
        }
        .onAppear {
            store.setPresentationActive(presentationActive)
            store.setOnScreen(true)
            readKeyNeedsBackup()
        }
        .onDisappear {
            store.setOnScreen(false)
        }
        .onChange(of: presentationActive) { active in
            store.setPresentationActive(active)
        }
        #if os(macOS)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                HStack(spacing: KitSpace.s) {
                    if store.snapshot.refreshing {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Button(action: {
                        store.refresh()
                    }) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(store.snapshot.refreshing || store.snapshot.loading)
                    .help("Refresh")
                    .accessibilityLabel("Refresh")
                }
            }
        }
        #endif
        .confirmationDialog(
            store.confirmation?.title ?? "",
            isPresented: Binding(
                get: { store.confirmation != nil },
                set: { presented in
                    if !presented {
                        store.cancelConfirmation()
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: store.confirmation
        ) { confirmation in
            Button(role: .destructive) {
                // the dialog warned of the payout key already. This app's own
                // session leaves by the one way out, which asks a guest that
                // has paid first
                store.confirm(confirmation) { signOutHere?(isKeyWarned: keyNeedsBackup) }
            } label: {
                Text("Sign out")
            }
            // Cancel is the default: Return and Escape both cancel on macOS
            Button(role: .cancel) {
                store.cancelConfirmation()
            } label: {
                Text("Cancel")
            }
            #if os(macOS)
            .keyboardShortcut(.defaultAction)
            #endif
        } message: { confirmation in
            // this app's own sign out warns while the payout key isn't saved
            Text(verbatim: confirmation.message(keyNeedsBackup: keyNeedsBackup))
        }
        .onChange(of: store.confirmation) { confirmation in
            if confirmation != nil {
                readKeyNeedsBackup()
            }
        }
    }

    /// Reads whether the payout key on this device isn't saved, on the
    /// store's queue, off the main actor (a keychain read waits on
    /// securityd); the answer lands on the main actor.
    private func readKeyNeedsBackup() {
        let networkId = deviceManager.parsedJwt?.networkId?.idStr
        readOnDeviceWorkQueue(BittensorLocalKeyStore.queue, {
            BittensorLocalKeyStore.shared.needsBackup(networkId: networkId)
        }) { needsBackup in
            keyNeedsBackup = needsBackup
        }
    }

    private func sessionsList(now: Date) -> some View {
        let snapshot = store.snapshot
        let format = SessionTimeFormat()
        return List {
            switch snapshot.content {
            case .loading:
                stateRow {
                    ProgressView()
                }
            case .loadFailed:
                stateRow {
                    VStack(spacing: KitSpace.m) {
                        Text("Couldn't load sessions.")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .multilineTextAlignment(.center)
                        Button(action: {
                            store.refresh()
                        }) {
                            Text("Try again")
                        }
                    }
                }
            case .signInRequired:
                // no Try again: only a new sign-in, through the app's own
                // sign-in flow, helps
                stateRow {
                    VStack(spacing: KitSpace.m) {
                        Text(verbatim: snapshot.signInRequiredMessage)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .multilineTextAlignment(.center)
                        AccountSignInButton { store.refresh() }
                    }
                }
            case .unsupported:
                stateRow {
                    Text("Sessions aren't available yet.")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .multilineTextAlignment(.center)
                }
            case .empty:
                refreshFailedNotice(snapshot)
                stateRow {
                    Text("No active sessions")
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                notes(snapshot)
            case .list:
                refreshFailedNotice(snapshot)
                if !snapshot.sessions.isEmpty {
                    Section {
                        // each row is made as the list shows it
                        ForEach(snapshot.sessions) { session in
                            sessionRow(SessionRowPresentation(session, snapshot: snapshot, now: now, format: format))
                        }
                        if snapshot.sessionsHasMore {
                            showMoreButton {
                                store.showMoreSignIns()
                            }
                        }
                    }
                }
                ForEach(snapshot.groups) { group in
                    groupSection(group, snapshot: snapshot, now: now, format: format)
                }
                if snapshot.showsSignOutOthers {
                    Section {
                        signOutOthersButton(
                            signingOut: snapshot.signingOutOthers,
                            failedMessage: snapshot.signOutOthersFailedMessage
                        )
                    }
                }
                notes(snapshot)
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .refreshable {
            await store.refreshAndWait()
        }
        #elseif os(macOS)
        .listStyle(.inset)
        #endif
        .scrollContentBackground(.hidden)
        .background(themeManager.currentTheme.backgroundColor)
    }

    /// A state shown in place of the rows, inside the list so a pull still
    /// refreshes.
    private func stateRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack {
            Spacer(minLength: 0)
            content()
            Spacer(minLength: 0)
        }
        .padding(.vertical, KitSpace.xl)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func refreshFailedNotice(_ snapshot: SessionsSnapshot) -> some View {
        if snapshot.refreshFailed {
            Section {
                Label {
                    Text("Couldn't refresh. Showing the last list.")
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
            }
        }
    }

    private func notes(_ snapshot: SessionsSnapshot) -> some View {
        Section {
            VStack(alignment: .leading, spacing: KitSpace.s) {
                Text("Last used is the most recent sign-in activity the server saw. It can lag a few minutes, and the location is approximate.")
                if snapshot.legacyCoveragePartial {
                    Text("Sign-ins from older app versions appear here once they renew. To end every sign-in, change your sign-in details.")
                }
            }
            .font(themeManager.currentTheme.secondaryBodyFont)
            .foregroundColor(themeManager.currentTheme.textMutedColor)
            .listRowBackground(Color.clear)
        }
    }

    /// The bulk sign-out, with the failure under it after one; the button
    /// stays enabled, so another try asks again and goes to the controller.
    private func signOutOthersButton(signingOut: Bool, failedMessage: String?) -> some View {
        VStack(alignment: .leading, spacing: KitSpace.xs) {
            Button(action: {
                store.requestSignOutOthers()
            }) {
                HStack(spacing: KitSpace.s) {
                    if signingOut {
                        ProgressView()
                            .controlSize(.small)
                        Text("Signing out…")
                    } else {
                        Text("Sign out all other sessions")
                    }
                    Spacer(minLength: 0)
                }
                .font(themeManager.currentTheme.bodyFont)
                .foregroundColor(signingOut ? themeManager.currentTheme.textMutedColor : themeManager.currentTheme.dangerColor)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(signingOut)

            if let failedMessage {
                Text(verbatim: failedMessage)
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.dangerColor)
            }
        }
    }

    /**
     * A group of client sessions: its header with the group's count is a
     * disclosure, the platform's chevron and expanded or collapsed state,
     * which opens and closes the group through the controller. While open,
     * its rows read as the group's (Hosted proxy, ...) and sign out like any
     * row, then Show more while the group has more.
     */
    private func groupSection(_ group: SessionGroupItem, snapshot: SessionsSnapshot, now: Date, format: SessionTimeFormat) -> some View {
        let kind = SessionGroupKind(group.kind)
        return Section {
            DisclosureGroup(isExpanded: Binding(
                get: { group.expanded },
                set: { expanded in
                    store.setGroupExpanded(group.kind, expanded: expanded)
                }
            )) {
                // each row is made as the list shows it
                ForEach(group.sessions) { session in
                    sessionRow(SessionRowPresentation(session, group: kind, snapshot: snapshot, now: now, format: format))
                }
                if group.hasMore {
                    showMoreButton {
                        store.showMoreSessions(group.kind)
                    }
                }
            } label: {
                Text(verbatim: snapshot.title(of: group))
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
            }
            .listRowBackground(themeManager.currentTheme.tintedBackgroundBase)
        }
    }

    /// The controller's next page of a section's rows.
    private func showMoreButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text("Show more")
                Spacer(minLength: 0)
            }
            .font(themeManager.currentTheme.bodyFont)
            .foregroundColor(themeManager.currentTheme.accentTextColor)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(themeManager.currentTheme.tintedBackgroundBase)
    }

    private func sessionRow(_ row: SessionRowPresentation) -> some View {
        SessionRowView(
            row: row,
            signOut: {
                if row.isCurrent, sidecarHost.asksAtSignOut {
                    // Account's Sign out, whose own question says more
                    signOutHere?(isKeyWarned: false)
                } else {
                    store.requestSignOut(sessionId: row.id)
                }
            },
            copySessionId: {
                copySessionId(row.id)
            }
        )
        .contextMenu {
            Button(action: {
                copySessionId(row.id)
            }) {
                Label("Copy session ID", systemImage: "doc.on.doc")
            }
            #if os(macOS)
            if !row.signingOut {
                Button(role: .destructive, action: {
                    store.requestSignOut(sessionId: row.id)
                }) {
                    Text("Sign out")
                }
            }
            #endif
        }
        #if os(iOS)
        // not role: .destructive, which has the list delete the row before
        // the sign-out is confirmed; while it signs out there is no control.
        // VoiceOver lists it as the row's "Sign out <device>" action
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !row.signingOut {
                Button(action: {
                    store.requestSignOut(sessionId: row.id)
                }) {
                    Text("Sign out")
                }
                .tint(themeManager.currentTheme.dangerColor)
                .accessibilityLabel(Text(verbatim: row.signOutActionName))
            }
        }
        #endif
        .listRowBackground(themeManager.currentTheme.tintedBackgroundBase)
    }

    /// The full ID, though the row shows 8 characters.
    private func copySessionId(_ sessionId: String) {
        #if os(iOS)
        UIPasteboard.general.string = sessionId
        #elseif os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(sessionId, forType: .string)
        #endif
        snackbarManager.showSnackbar(message: String(localized: "Copied!"))
    }
}

/// One session: the country circle with the device logo, then the device and
/// version (with This session on this app's row), the place and last use, and
/// the sign-in date, method and short ID. Every relative time and date reads
/// as the full date and time to a screen reader.
private struct SessionRowView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let row: SessionRowPresentation
    let signOut: () -> Void
    let copySessionId: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: KitSpace.l) {
            HStack(alignment: .center, spacing: KitSpace.l) {
                SessionDeviceCircle(colorHex: row.colorHex, icon: row.icon)

                VStack(alignment: .leading, spacing: KitSpace.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: KitSpace.s) {
                        Text(verbatim: row.title)
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textColor)
                        if row.isCurrent {
                            Text("This session")
                                .font(themeManager.currentTheme.secondaryBodyFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                                .padding(.horizontal, KitSpace.s)
                                .padding(.vertical, KitSpace.xs)
                                .overlay(
                                    Capsule()
                                        .stroke(themeManager.currentTheme.borderEmphasisColor, lineWidth: 1)
                                )
                                .fixedSize()
                        }
                    }

                    Text(verbatim: row.lastUse)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .accessibilityLabel(Text(verbatim: row.lastUseAccessibilityLabel))

                    Text(verbatim: row.signIn)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .accessibilityLabel(Text(verbatim: row.signInAccessibilityLabel))

                    if row.signingOut {
                        HStack(spacing: KitSpace.s) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Signing out…")
                        }
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                    } else if row.signOutFailed {
                        Text("Couldn't sign out this session. Try again.")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.dangerColor)
                    }
                }

                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: Text("Copy session ID"), copySessionId)
            #if os(macOS)
            // iOS has it from the swipe action
            .accessibilityAction(named: Text(verbatim: row.signOutActionName)) {
                if !row.signingOut {
                    signOut()
                }
            }
            #endif

            #if os(macOS)
            Button(action: signOut) {
                Text("Sign out")
            }
            .disabled(row.signingOut)
            .accessibilityLabel(Text(verbatim: row.signOutActionName))
            #endif
        }
        .padding(.vertical, KitSpace.s)
    }
}

/// The session's country color with its device logo in white, at about half
/// the circle (40 pt on iOS, 30 pt on macOS, as ProviderColorCircle).
private struct SessionDeviceCircle: View {

    let colorHex: String
    let icon: SessionDeviceIcon

    var body: some View {
        ProviderColorCircle(color: Color(hex: colorHex))
            .overlay(
                Image(icon.assetName)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundColor(.white)
                    .scaleEffect(0.5)
            )
            .accessibilityHidden(true)
    }
}
