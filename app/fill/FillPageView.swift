//
//  FillPageView.swift
//  URnetworkFill
//
//  The extension's pages (DESIGN-UI B8), in the system's own controls: the
//  person is in another app, and the system gives an extension little memory.
//  One of them shows at a time, with Cancel always at the top and at most one
//  filled button at the end.
//

import SwiftUI
import URnetworkFillSdk

struct FillPageView: View {
    @ObservedObject var page: FillPage

    private var shown: FillShown { page.shown }

    var body: some View {
        VStack(spacing: 0) {
            bar
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            foot
        }
        .tint(FillTheme.accentColor)
        .privacySensitive()
    }

    // MARK: the bar

    private var bar: some View {
        HStack(spacing: 8) {
            if shown.stateId == FillkitStateSignUp {
                Button(fillText("fill_back")) { page.back() }
            } else {
                Button(isOver ? fillText("fill_done") : fillText("fill_cancel"), action: page.cancel)
                    .keyboardShortcut(.cancelAction)
            }
            Spacer(minLength: 0)
            Text(verbatim: "Burner")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            // as wide as the button, so that the name stands in the middle
            Text(isOver ? fillText("fill_done") : fillText("fill_cancel"))
                .hidden()
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }

    /// The page that ends the system's own switch-on: there is nothing to cancel.
    private var isOver: Bool { page.kindId == FillkitRequestSetup }

    // MARK: the page

    @ViewBuilder
    private var content: some View {
        switch shown.stateId {
        case FillkitStateList:
            FillList(page: page)
        case FillkitStateSignUp:
            FillSignUp(page: page)
        case FillkitStatePasskey:
            FillPasskey(page: page)
        case FillkitStateSave:
            FillSave(page: page)
        default:
            message
        }
    }

    private var message: some View {
        VStack(spacing: 12) {
            let title = FillWords.title(shown)
            if !title.isEmpty {
                Text(verbatim: title).font(.title3.weight(.semibold))
            }
            if let text = FillWords.message(shown) {
                Text(verbatim: text).foregroundColor(FillTheme.textMutedColor)
            } else if shown.stateId != FillkitStateDone {
                ProgressView()
            }
            if shown.isWaitingForCode {
                Text(verbatim: fillText("fill_code_waiting")).foregroundColor(FillTheme.textMutedColor)
            }
            FillProblem(problemId: shown.problemId)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: 480)
    }

    // MARK: its one button

    @ViewBuilder
    private var foot: some View {
        switch shown.stateId {
        case FillkitStateLocked where !shown.isUnlocking:
            filled(fillText("fill_unlock"), action: page.unlock)
        case FillkitStateSignUp:
            filled(fillText("fill_save_and_fill"), isEnabled: shown.canConfirm, action: page.confirm)
        case FillkitStatePasskey:
            filled(fillText("fill_passkey_create"), isEnabled: shown.canConfirm, action: page.confirm)
        case FillkitStateSave:
            filled(fillText("fill_save"), isEnabled: shown.canConfirm, action: page.confirm)
        default:
            EmptyView()
        }
    }

    private func filled(_ label: String, isEnabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: label)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(FillTheme.buttonColor)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(!isEnabled)
        .padding(16)
        .frame(maxWidth: 480)
    }
}

private struct FillProblem: View {
    let problemId: String

    var body: some View {
        if let text = FillWords.problem(problemId) {
            Text(verbatim: text)
                .font(.callout)
                .foregroundColor(FillTheme.dangerColor)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct FillRowLabel: View {
    let row: FillShown.Row
    /// it is one of a choice, and doesn't fill at once
    var isChoice = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: FillWords.icon(row.kindId))
                .foregroundColor(FillTheme.accentColor)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if row.kindId == FillkitRowNewLogin {
                    Text(verbatim: fillText("fill_new_login"))
                } else {
                    Text(verbatim: row.title).lineLimit(1)
                }
                let line = [row.kindId == FillkitRowNewLogin ? nil : FillWords.kind(row.kindId), row.detail]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !line.isEmpty {
                    Text(verbatim: line)
                        .font(.subheadline)
                        .foregroundColor(FillTheme.textMutedColor)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if isChoice, row.isSelected {
                Image(systemName: "checkmark")
                    .foregroundColor(FillTheme.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChoice && row.isSelected ? [.isSelected] : [])
    }
}

/// The logins, codes or addresses: a tap fills.
private struct FillList: View {
    @ObservedObject var page: FillPage
    @State private var query = ""

    var body: some View {
        let shown = page.shown
        List {
            Section {
                if shown.emptyId != FillkitEmptyNothing {
                    TextField(fillText("fill_search"), text: $query)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .onChange(of: query) { page.search($0) }
                }
                ForEach(shown.rows) { row in
                    Button { page.choose(row) } label: { FillRowLabel(row: row) }
                        .buttonStyle(.plain)
                }
                if let empty = FillWords.empty(shown) {
                    Text(verbatim: empty).foregroundColor(FillTheme.textMutedColor)
                }
            } header: {
                Text(verbatim: FillWords.title(shown)).textCase(nil)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if shown.hasMore {
                        Text(verbatim: fillText("fill_more"))
                    }
                    if shown.isOutOfAddresses {
                        Text(verbatim: fillText("fill_no_new_address"))
                    }
                    FillProblem(problemId: shown.problemId)
                }
            }
            if shown.canSignUp {
                Section {
                    Button(action: page.signUp) {
                        Label(
                            shown.site.isEmpty ? fillText("fill_new_login") : fillText("fill_new_login_for", shown.site),
                            systemImage: "plus"
                        )
                    }
                }
            }
        }
    }
}

/// A new login for the site: an address and a password, both changeable.
private struct FillSignUp: View {
    @ObservedObject var page: FillPage

    var body: some View {
        let shown = page.shown
        Form {
            Section {
                TextField(fillText("fill_username"), text: Binding(get: { page.shown.username }, set: page.setUsername))
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                ForEach(shown.rows) { row in
                    Button { page.choose(row) } label: { FillRowLabel(row: row, isChoice: true) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text(verbatim: FillWords.title(shown)).textCase(nil)
            } footer: {
                if shown.isOutOfAddresses {
                    Text(verbatim: fillText("fill_no_new_address"))
                }
            }
            Section {
                TextField(fillText("fill_password"), text: Binding(get: { page.shown.password }, set: page.setPassword))
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.asciiCapable)
                    #endif
                Button(fillText("fill_draw_password"), action: page.drawPassword)
            } footer: {
                FillProblem(problemId: shown.problemId)
            }
        }
    }
}

/// A new passkey, and the login that it goes into.
private struct FillPasskey: View {
    @ObservedObject var page: FillPage

    var body: some View {
        let shown = page.shown
        Form {
            Section {
                Text(verbatim: fillText("fill_passkey_body", shown.site))
            } header: {
                Text(verbatim: FillWords.title(shown)).textCase(nil)
            }
            Section {
                ForEach(shown.rows) { row in
                    Button { page.choose(row) } label: { FillRowLabel(row: row, isChoice: true) }
                        .buttonStyle(.plain)
                }
            } header: {
                Text(verbatim: fillText("fill_passkey_into")).textCase(nil)
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if shown.replaces {
                        Text(verbatim: fillText("fill_passkey_replaces"))
                    }
                    FillProblem(problemId: shown.problemId)
                }
            }
        }
    }
}

/// What the person typed into a form, to keep.
private struct FillSave: View {
    @ObservedObject var page: FillPage

    var body: some View {
        let shown = page.shown
        Form {
            Section {
                if !shown.username.isEmpty {
                    Text(verbatim: shown.username)
                }
                Text(verbatim: shown.password.isEmpty ? fillText("fill_password") : String(repeating: "•", count: 10))
                    .accessibilityLabel(Text(verbatim: fillText("fill_password")))
            } header: {
                Text(verbatim: FillWords.title(shown)).textCase(nil)
            } footer: {
                FillProblem(problemId: shown.problemId)
            }
        }
    }
}
