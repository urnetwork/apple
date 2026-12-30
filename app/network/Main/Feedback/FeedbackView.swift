//
//  FeedbackView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import SwiftUI
import URnetworkSdk

struct FeedbackView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    @EnvironmentObject var snackbarManager: UrSnackbarManager
    @StateObject private var viewModel: ViewModel
    #if DIRECT_DOWNLOAD
    // no App Store review prompt outside the App Store (StoreKit is not linked)
    private func requestReview() {}
    #else
    @Environment(\.requestReview) private var requestReview
    #endif
    @FocusState private var isFocused: Bool
    @EnvironmentObject var deviceManager: DeviceManager
    @EnvironmentObject var deepLinkRouter: DeepLinkRouter
    
    // one of Account's pages while the sidecar's shell is open: the Support
    // tab then has the conversation
    private let isPushed: Bool
    
    init(urApiService: UrApiServiceProtocol, isPushed: Bool = false) {
        self.isPushed = isPushed
        _viewModel = StateObject.init(wrappedValue: ViewModel(
            urApiService: urApiService
        ))
    }
    
    var body: some View {
        
        PageStack(isPushed: isPushed) {
         
            GeometryReader { geometry in
                ScrollView {
                    VStack(alignment: .leading) {
                        
                        Text("Send us your feedback directly or [join our Discord](https://discord.com/invite/RUNZXMwPRK) for direct support.")
                            .foregroundColor(themeManager.currentTheme.textColor)

                        Spacer().frame(height: KitSpace.s)

                        // Discord is unreachable in some regions; email is the alternative
                        Text("Contact support at [support@ur.io](mailto:support@ur.io)")
                            .foregroundColor(themeManager.currentTheme.textColor)
                        
                        Spacer().frame(height: KitSpace.xxl)
                        
                        UrLabel(text: "Feedback")
                        
                        TextEditor(
                            text: $viewModel.feedback
                        )
                        .padding(.horizontal, KitSpace.xs)
                        .frame(height: 100)
                        .disabled(viewModel.isSending)
                        .scrollContentBackground(.hidden)
                        .background(themeManager.currentTheme.tintedBackgroundBase)
                        .cornerRadius(KitRadius.small)
                        .focused($isFocused)
                        .foregroundColor(themeManager.currentTheme.textColor)
                        
                        Spacer().frame(height: KitSpace.l)
                        
                        Toggle(isOn: $viewModel.attachLogs) {
                            Text("Attach logs to feedback (optional)")
                                .font(themeManager.currentTheme.bodyFont)
                        }

                        Spacer().frame(height: KitSpace.l)
            
                        
                        UrLabel(text: "How are we doing?")
                        
                        Spacer().frame(height: KitSpace.s)
                        
                        // Stars rating
                        HStack(alignment: .center) {
                            ForEach(1...5, id: \.self) { index in
                                Spacer().frame(width: KitSpace.s)
                                Image(systemName: index <= (viewModel.starCount ?? 0) ? "star.fill" : "star")
                                    .foregroundColor(.urLightYellow)
                                    .font(.system(size: 32))
                                    .onTapGesture {
                                        viewModel.setStarCount(index)
                                    }
                                Spacer().frame(width: KitSpace.s)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        
                        // This spacer will push the button to the bottom
                        Spacer(minLength: KitSpace.xl)
                        
                        UrButton(
                            text: "Send",
                            action: {
                                Task {
                                    let result = await viewModel.sendFeedback()
                                    self.handleSendFeedbackResult(result)
                                }
                            },
                            enabled: !viewModel.isSending && viewModel.canSend
                        )

                        // the last feedback sent: its id to copy, and how its
                        // logs' upload went
                        if let sent = viewModel.sentFeedback {
                            Spacer().frame(height: KitSpace.l)
                            FeedbackSentConfirmation(sent: sent)
                        }
                    }
                    .padding(KitSpace.l)
                    .tabletReadableColumn()
                    .frame(minHeight: geometry.size.height)
                    .onTapGesture {
                        isFocused = false
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(themeManager.currentTheme.backgroundColor)
            .navigationTitle("Get in touch")
            
        }
        // an onboarding email's feedback link: the one-tap answer, filled in
        .onReceive(deepLinkRouter.$pendingFeedback) { prefill in
            guard prefill != nil, let prefill = deepLinkRouter.consumeFeedback() else { return }
            viewModel.apply(prefill)
        }
        
    }
    
    private func handleSendFeedbackResult(_ result: Result<SdkFeedbackSendResult, Error>) {
        
        
        #if canImport(UIKit)
        hideKeyboard()
        #endif
        
        
        switch result {
        case .success(let result):
            
            // TODO: message sent overlay
            
            snackbarManager.showSnackbar(message: String(localized: "Sent! Thanks for your feedback."))
            
            requestReview()
            
            viewModel.setStarCount(0)
            
            let feedbackIdStr = result.feedbackId?.idStr ?? ""
            let uploadsLogs = viewModel.attachLogs && !feedbackIdStr.isEmpty
            viewModel.feedbackSent(feedbackId: feedbackIdStr, logsAttached: uploadsLogs)
            if uploadsLogs {
                let viewModel = self.viewModel
                deviceManager.uploadLogs(feedbackId: feedbackIdStr) { status in
                    viewModel.logsUploadFinished(feedbackId: feedbackIdStr, status: status)
                }
            }

        case .failure:
            snackbarManager.showSnackbar(message: String(localized: "There was an error sending your feedback. Please try again later."))
        }
    }
}

#Preview {
    FeedbackView(
        urApiService: MockUrApiService()
    )
    .environmentObject(ThemeManager.shared)
}
