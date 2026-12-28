//
//  LocationsFeedNoticeView.swift
//  URnetwork
//
//  What the location list says over its rows, as the sdk decides it
//  (LocationsSnapshot.FeedNotice): a spinner while a new query's answer is on
//  its way over rows that answer another, an error with a retry once its
//  request failed, and a line when its answer has no rows. Nothing when the
//  rows answer the query.
//

import SwiftUI
import URnetworkSdk

struct LocationsFeedNoticeView: View {

    @EnvironmentObject var themeManager: ThemeManager

    let feedNotice: String
    let retry: () -> Void

    var body: some View {
        if feedNotice == SdkLocationsFeedNoticeLoading {
            ProgressView()
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, KitSpace.s)
                .listRowSeparator(.hidden)
        } else if feedNotice == SdkLocationsFeedNoticeFailed {
            SectionLoadFailedView(retry: retry)
                .padding(.vertical, KitSpace.s)
                .listRowSeparator(.hidden)
        } else if feedNotice == SdkLocationsFeedNoticeNoResults {
            Text("No providers")
                .font(themeManager.currentTheme.secondaryBodyFont)
                .foregroundColor(themeManager.currentTheme.textMutedColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, KitSpace.s)
                .listRowSeparator(.hidden)
        }
    }
}
