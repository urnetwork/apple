//
//  ProfileView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import SwiftUI
import URnetworkSdk

struct ProfileView: View {
    
    @StateObject private var viewModel: ViewModel
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    
    var back: () -> Void
    var networkName: String?
    var userAuth: String?
    /// opens Network name, over this page
    var openName: () -> Void
    
    // counts a rate limit down
    private let cooldownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(api: SdkApi, back: @escaping () -> Void, networkName: String?, userAuth: String?, openName: @escaping () -> Void) {
        _viewModel = StateObject.init(wrappedValue: ViewModel(
            api: api
        ))
        self.back = back
        self.userAuth = userAuth
        self.networkName = networkName
        self.openName = openName
    }
    
    var body: some View {
        
        VStack {
        
            HStack {
                UrLabel(text: "Network name")
                
                Spacer()
            }
            
            // its page has the edit, and a claim of another name
            Button(action: openName) {
                HStack {
                    Text(verbatim: sidecarName(networkName ?? ""))
                        .font(themeManager.currentTheme.bodyFont)
                        .foregroundColor(themeManager.currentTheme.textColor)
                    
                    Spacer()
                    
                    Image(systemName: "chevron.forward")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("acceptance.profile.networkName")
            
            Spacer().frame(height: KitSpace.xxl)
            
            HStack {
             
                Button(action: {
                    
                    guard let userAuth = userAuth else { return }
                    
                    Task {
                        let result = await viewModel.sendPasswordResetLink(userAuth)
                        self.handlePasswordResetLinkResult(result)
                    }
                    
                }) {
                    Text("Update password")
                }
                .disabled(userAuth == nil || !viewModel.passwordResetEnabled)
                
                Spacer()
                
            }
            
            // a link that was not sent, with the minutes left after a rate limit
            if viewModel.passwordResetCooldown != nil {
                Spacer().frame(height: KitSpace.s)
                
                UrInlineErrorText(message: viewModel.sendPasswordResetLinkError)
            }
            
            Spacer()
        }
        .onReceive(cooldownTimer) { _ in
            viewModel.tick()
        }
        .padding(KitSpace.l)
        .tabletReadableColumn()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private func handlePasswordResetLinkResult(_ result: Result<VerifySendNotice, Error>) {
        switch result {
        case .success(let notice) where notice != .sent:
            if let message = notice.resetErrorMessage {
                snackbarManager.showSnackbar(message: message)
            }
        case .success:
            if let userAuth = userAuth {
                snackbarManager.showSnackbar(message: String(localized: "Password reset link sent to \(userAuth)."))
            } else {
                snackbarManager.showSnackbar(message: String(localized: "Something went wrong finding your account"))
            }
        case .failure:
            snackbarManager.showSnackbar(message: String(localized: "Error sending password reset link"))
        }
    }
}

#Preview {
    ProfileView(
        api: SdkApi(),
        back: {},
        networkName: "hello_world",
        userAuth: "hello@ur.io",
        openName: {}
    )
}
