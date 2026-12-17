//
//  FeedbackViewModel.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/10.
//

import Foundation
import URnetworkSdk

extension FeedbackView {

    /// The last feedback this screen sent: its id, which the screen shows to
    /// copy (owner 2026-12-17), and how its logs' upload went, nil when it
    /// went without logs.
    struct SentFeedback: Equatable {
        let feedbackId: String
        var logs: FeedbackLogUpload.Status?
    }
    
    @MainActor
    class ViewModel: ObservableObject {
        
        @Published var feedback: String = ""
        @Published private(set) var isSending: Bool = false
        @Published private(set) var starCount: Int? = nil
        @Published var attachLogs: Bool = false
        /// The confirmation the screen shows after a send (SentFeedback).
        @Published private(set) var sentFeedback: SentFeedback?
        /// The reason an email's one-tap answer carried, for the feedback event
        /// and sent with the feedback as its email reason; cleared once sent
        /// unless a newer link set another (SdkFeedbackEmailReasonAfterSend).
        private(set) var prefilledReason: String = ""

        /// Whether the form can be sent: the sdk's rule (SdkFeedbackSendEnabled),
        /// some text that is not only whitespace, or a rating.
        var canSend: Bool {
            SdkFeedbackSendEnabled(feedback, starCount ?? 0)
        }
        
        let domain = "[FeedbackViewModel]"
        
        var urApiService: UrApiServiceProtocol
        
        init(urApiService: UrApiServiceProtocol) {
            self.urApiService = urApiService
        }
        
        
        
        func setStarCount(_ starCount: Int) {
            self.starCount = starCount
        }

        /// A feedback was sent: its confirmation, with its logs uploading
        /// when they went with it. A line in the app's log names it.
        func feedbackSent(feedbackId: String, logsAttached: Bool) {
            sentFeedback = SentFeedback(feedbackId: feedbackId, logs: logsAttached ? .uploading : nil)
            SdkLogAppInfo("feedback", "sent feedback_id=\(feedbackId) logs=\(logsAttached ? "attached" : "none")")
        }

        /// How the logs of the feedback with `feedbackId` went. A later send's
        /// confirmation is not changed by an earlier upload's answer.
        func logsUploadFinished(feedbackId: String, status: FeedbackLogUpload.Status) {
            guard sentFeedback?.feedbackId == feedbackId else { return }
            sentFeedback?.logs = status
        }

        /// Starts the screen from an email's one-tap answer: the rating as stars,
        /// the reason as the text (only when nothing has been typed yet).
        func apply(_ prefill: FeedbackPrefill) {
            if let rating = prefill.rating {
                starCount = rating
            }
            // the latest link's answer: a rating link carries none, so an
            // earlier link's reason does not go with this feedback
            prefilledReason = prefill.reason ?? ""
            if feedback.isEmpty, let text = prefill.reasonText {
                feedback = text
            }
        }
        
        func sendFeedback() async -> Result<SdkFeedbackSendResult, Error> {
            
            if isSending {
                return .failure(SendFeedbackError.isSending)
            }
            if !canSend {
                return .failure(SendFeedbackError.invalidArgs)
            }
            self.isSending = true
            // the reason this feedback carries: another link may set a newer
            // one while the send is out
            let sentReason = self.prefilledReason
            
            do {
                
                let result = try await urApiService.sendFeedback(
                    feedback: self.feedback,
                    starCount: self.starCount ?? 0,
                    emailReason: sentReason
                )

                ClientEvents.shared.feedbackSubmitted(
                    rating: self.starCount ?? 0,
                    reason: sentReason,
                    text: self.feedback
                )
                
                self.feedback = ""
                // the email's answer went with this feedback; a newer link's
                // stays for the next one (the sdk's rule)
                self.prefilledReason = SdkFeedbackEmailReasonAfterSend(self.prefilledReason, sentReason)
                self.isSending = false
                
                return .success(result)
                
                
            } catch(let error) {
                print("\(domain) Error sending feedback: \(error)")
                self.isSending = false
                return .failure(error)
            }
            
        }
        
    }
    
}
