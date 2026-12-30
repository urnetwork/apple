//
//  LoginAuthCodeView.swift
//  URnetwork
//

import SwiftUI
import URnetworkSdk

/**
 * Sign in with a one-time auth code, pushed onto the login stack like the
 * seedphrase sign-in: title, the code field, the launch button, and a back
 * chevron in the toolbar.
 */
struct LoginAuthCodeView: View {

    @Environment(\.networkLoginContext) private var loginContext
    @EnvironmentObject var themeManager: ThemeManager

    @StateObject private var viewModel: ViewModel

    let handleSuccess: NetworkLoginCredentialHandler
    let back: () -> Void

    init(
        urApiService: UrApiServiceProtocol,
        handleSuccess: @escaping NetworkLoginCredentialHandler,
        back: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: ViewModel(urApiService: urApiService))
        self.handleSuccess = handleSuccess
        self.back = back
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .center) {

                Text("Auth code login")
                    .foregroundColor(.urWhite)
                    .font(themeManager.currentTheme.secondaryTitleFont)

                Spacer().frame(height: KitSpace.xxl)

                UrTextField(
                    text: $viewModel.authCode,
                    label: "Authentication code",
                    placeholder: "Enter your one-time auth code",
                    supportingText: supportingText,
                    isEnabled: !viewModel.isLoading,
                    validationState: viewModel.loginFailed ? .invalid : .valid,
                    submitLabel: .done,
                    onSubmit: {
                        submit()
                    },
                    isSecure: true
                )

                Spacer().frame(height: KitSpace.xxl)

                UrButton(
                    text: "Launch",
                    action: {
                        submit()
                    },
                    enabled: !viewModel.authCode.isEmpty && !viewModel.isLoading,
                    isProcessing: viewModel.isLoading
                )

            }
            .padding(KitSpace.l)
            .frame(maxWidth: .infinity)
            .frame(maxWidth: 400)
        }
        .background(themeManager.currentTheme.backgroundColor.ignoresSafeArea())
        .toolbar {
            #if os(iOS)
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { back() }) {
                    Image(systemName: "chevron.left")
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            #elseif os(macOS)
            ToolbarItem {
                Button(action: { back() }) {
                    Image(systemName: "chevron.left")
                        .foregroundColor(themeManager.currentTheme.textColor)
                }
            }
            #endif
        }
        #if os(iOS)
        .navigationBarBackButtonHidden(true)
        #endif
    }

    /// The field's line after a failed sign-in: the account's cap of active
    /// sessions says how to free one (SessionLimitReachedError), anything
    /// else is the code's.
    private var supportingText: LocalizedStringKey {
        if viewModel.sessionLimitReached {
            return "Too many active sessions. On a device that's signed in to this account, go to Account > Sessions and sign out sessions you no longer use, then try again."
        }
        // a refused code says why in the server's words (the sdk's
        // SignInErrorText), else this screen's line
        if viewModel.loginFailed, let words = viewModel.refusalWords {
            return LocalizedStringKey(words)
        }
        return viewModel.loginFailed ? "There was an error validating your auth code. Please try again or generate a new one" : ""
    }

    private func submit() {
        guard !viewModel.isLoading, !viewModel.authCode.isEmpty else { return }
        guard let request = loginContext?.begin() else { return }
        Task {
            guard request.isCurrent else { return }
            let result = await viewModel.authCodeLogin(request: request)
            guard request.isCurrent else { return }
            await handleResult(result, request: request)
        }
    }

    @MainActor
    private func handleResult(_ result: Result<SdkAuthCodeLoginResult, Error>, request: NetworkLoginRequest) async {
        switch result {
        case .success(let authCodeLoginResult):
            await handleSuccess(authCodeLoginResult.jwt, request)
        case .failure:
            // the view model flags the field (supportingText); nothing else
            // to show
            break
        }
    }

}

#Preview {
    LoginAuthCodeView(
        urApiService: MockUrApiService(),
        handleSuccess: { _, _ in },
        back: {}
    )
    .environmentObject(ThemeManager.shared)
}
