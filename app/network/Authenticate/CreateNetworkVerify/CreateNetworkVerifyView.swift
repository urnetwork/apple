//
//  CreateNetworkVerifyView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/11/27.
//
// OTP text field pulled from https://www.youtube.com/watch?v=E5LdH1MFrqQ
//

import SwiftUI
import URnetworkSdk

struct CreateNetworkVerifyView: View {
    
    
    @Environment(\.networkLoginContext) private var loginContext
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @EnvironmentObject var deviceManager: DeviceManager
    @StateObject private var viewModel: ViewModel
    
    // Keyboard state
    @FocusState private var isKeyboardShowing: Bool
    
    var backToRoot: () -> Void
    var handleSuccess: NetworkLoginCredentialHandler
    
    var isEmail: Bool = true
    
    // counts a rate limit down
    private let cooldownTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    
    init(
        userAuth: String,
        sendNotice: VerifySendNotice,
        api: SdkApi,
        backToRoot: @escaping () -> Void,
        handleSuccess: @escaping NetworkLoginCredentialHandler
    ) {
        _viewModel = StateObject(wrappedValue: ViewModel(api: api, userAuth: userAuth, sendNotice: sendNotice))
        self.backToRoot = backToRoot
        self.handleSuccess = handleSuccess
        
        self.isEmail = userAuth.isEmail()
    }
    
    var body: some View {
        
        GeometryReader { geometry in
            
            ScrollView(.vertical) {
                
                VStack {
                    
                    HStack {
                        // until a code is sent, do not say one was; the send error replaces the instructions
                        if viewModel.codeSent {
                            Text(isEmail ? "You've got mail" : "Check your phone")
                                .font(themeManager.currentTheme.secondaryTitleFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        } else {
                            Text("Verify")
                                .font(themeManager.currentTheme.secondaryTitleFont)
                                .foregroundColor(themeManager.currentTheme.textColor)
                        }
                        
                        Spacer()
                    }
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    if viewModel.codeSent {
                        Text("Tell us who you really are. Enter the code we sent you to verify your identity.")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    } else {
                        UrInlineErrorText(message: viewModel.resendErrorMessage)
                    }
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    // OTP Text field
                    
                    HStack(spacing: 0) {
                        ForEach(0..<viewModel.codeCount, id: \.self) { index in
                            OTPTextBox(index)
                        }
                    }.background {
                        // hidden textfield which holds the otp value
                        
                        #if os(iOS)
                        TextField("", text: $viewModel.otp)
                            .onChange(of: viewModel.otp) { newValue in
                                
                                if newValue.count > viewModel.codeCount {
                                    viewModel.otp = String(newValue.prefix(viewModel.codeCount))
                                }
                                
                                if viewModel.otp.count == viewModel.codeCount && !viewModel.isSubmitting && !viewModel.isSendingOtp {
                                    
                                    submitVerification()
                                }
                                
                            }
                            .keyboardType(.numberPad)
                            .frame(width: 1, height: 1)
                            .opacity(0.001)
                            .blendMode(.screen)
                            .focused($isKeyboardShowing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .textContentType(.oneTimeCode)
                            .disabled(viewModel.isSubmitting || viewModel.isSendingOtp)
                            .accessibilityIdentifier("acceptance.verify.code")
                        
                        #elseif os(macOS)
                    
                        TextField("", text: $viewModel.otp)
                            .onChange(of: viewModel.otp) { newValue in
                                
                                if newValue.count > viewModel.codeCount {
                                    viewModel.otp = String(newValue.prefix(viewModel.codeCount))
                                }
                                
                                if viewModel.otp.count == viewModel.codeCount && !viewModel.isSubmitting && !viewModel.isSendingOtp {
                                    
                                    submitVerification()
                                }
                                
                            }
                            .frame(width: 1, height: 1)
                            .opacity(0.001)
                            .blendMode(.screen)
                            .focused($isKeyboardShowing)
                            .autocorrectionDisabled()
                            .textContentType(.oneTimeCode)
                            .disabled(viewModel.isSubmitting || viewModel.isSendingOtp)
                            .accessibilityIdentifier("acceptance.verify.code")
                    
                        #endif
                    }
                    .accessibilityIdentifier("acceptance.verify.container")
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !viewModel.isSubmitting && !viewModel.isSendingOtp {
                            isKeyboardShowing.toggle()
                        }
                    }
                    
                    if viewModel.isSubmitting {
                        Spacer().frame(height: KitSpace.m)
                        
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle())
                    }
                    
                    Spacer().frame(height: KitSpace.s)
                    
                    UrInlineErrorText(message: viewModel.otpErrorMessage)
                    
                    Spacer().frame(height: KitSpace.xxl)
                    
                    HStack {
                     
                        Text("Don't see it? ", comment: "Referring to the OTP code")
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                            .font(themeManager.currentTheme.secondaryBodyFont)
                        
                        
                        Button(action: {
                            if viewModel.resetBtnEnabled && !viewModel.isSendingOtp && !viewModel.isSubmitting {
                                Task {
                                    // a failed send sets the view model's error message
                                    if await viewModel.resendOtp() == .sent {
                                        snackbarManager.showSnackbar(message: String(localized: "Verification code sent."))
                                    }
                                }
                            }
                        }) {
                            HStack(spacing: KitSpace.s) {
                                Text("Resend code")
                                    .foregroundColor(themeManager.currentTheme.textColor)
                                    .font(themeManager.currentTheme.secondaryBodyFont)
                                
                                if viewModel.isSendingOtp {
                                    ProgressView()
                                        .tint(themeManager.currentTheme.textColor)
                                        .controlSize(.small)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!viewModel.resetBtnEnabled || viewModel.isSendingOtp || viewModel.isSubmitting)
                        
                    }
                    
                    if viewModel.codeSent {
                        Spacer().frame(height: KitSpace.s)
                        
                        UrInlineErrorText(message: viewModel.resendErrorMessage)
                    }
                    
                }
                .toolbar {
                    #if os(iOS)
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(action: {
                            // path = NavigationPath() // Reset to root
                            backToRoot()
                        }) {
                            Image(systemName: "chevron.left")
                                .foregroundColor(themeManager.currentTheme.textColor)
                        }
                    }
                    #elseif os(macOS)
                    ToolbarItem {
                        Button(action: {
                            // path = NavigationPath() // Reset to root
                            backToRoot()
                        }) {
                            Image(systemName: "chevron.left")
                                .foregroundColor(themeManager.currentTheme.textColor)
                        }
                    }
                    #endif
                }
                .navigationBarBackButtonHidden(true)
                .onDisappear {
                    viewModel.leave()
                }
                .onReceive(cooldownTimer) { _ in
                    viewModel.tick()
                }
                .padding(KitSpace.l)
                .frame(minHeight: geometry.size.height)
                .frame(maxWidth: 400)
                .frame(maxWidth: .infinity)
            }
        }
        
    }
    
    private func submitVerification() {
        guard let request = loginContext?.begin() else { return }
        Task {
            guard request.isCurrent else { return }
            let result = await viewModel.submit(request: request)
            guard request.isCurrent else { return }
            await handleOptSubmitResult(result, request: request)
        }
    }

    private func handleOptSubmitResult(_ result: Result<String, Error>, request: NetworkLoginRequest) async {
        
        switch result {
            
        case .success(let jwt):
            // consider launching this in a task
            // the ContentView will switch the the main app view before this function has completed
            
            #if canImport(UIKit)
            hideKeyboard()
            #endif
            
            // the main screens say so once they stand (ContentView)
            deviceManager.setSignUpPasswordRetired(viewModel.passwordRetired)
            await handleSuccess(jwt, request)
            // TODO: clear viewmodel loading state
            break
         
        case .failure(let error):
            print("[CreateNetworkVerifyView] handleOptSubmitResult: \(error.localizedDescription)")
            // clear the entered code so the user can retype to resubmit — auto-submit
            // only fires when the field changes back to full length. (setting otp first
            // triggers its didSet which clears the error, so set the message afterwards.)
            viewModel.otp = ""
            // the account's cap of active sessions says how to free one, and
            // a refused code says so in the server's words
            // (signInFailureText, the sdk's SignInErrorText)
            viewModel.setOtpErrorMessage(verifyFailureText(error))
            loginContext?.fail(error)
            
            // TODO: clear viewmodel loading state
            
        }
        
    }
    
    @ViewBuilder
    func OTPTextBox(_ index: Int) -> some View {
        ZStack {
            if viewModel.otp.count > index {
                let startIndex = viewModel.otp.startIndex
                let charIndex = viewModel.otp.index(startIndex, offsetBy: index)
                let charToString = String(viewModel.otp[charIndex])
                Text(charToString)
                    .font(themeManager.currentTheme.toolbarTitleFont)
            } else {
                Text(" ")
            }
        }
        .frame(width: 38, height: 38)
        .background {
            
            // let isFocused = (isKeyboardShowing && index == viewModel.opt.count - 1)
            let isFocused = (isKeyboardShowing && index == viewModel.otp.count)
            
            RoundedRectangle(cornerRadius: KitRadius.small, style: .continuous)
                .stroke(
                    isFocused ? ThemePalette.accentMarkColor : themeManager.currentTheme.borderEmphasisColor,
                    lineWidth: isFocused ? 1 : 0.5
                )
                .animation(.easeInOut(duration: 0.2), value: isFocused)
        }
        .frame(maxWidth: .infinity)
    }
    
}

#Preview {
    ZStack {
        CreateNetworkVerifyView(
            userAuth: "123456789",
            sendNotice: .sent,
            api: SdkApi(),
            backToRoot: {},
            handleSuccess: {_, _ in }
        )
    }
    .environmentObject(ThemeManager.shared)
    .background(ThemeManager.shared.currentTheme.backgroundColor)
}
