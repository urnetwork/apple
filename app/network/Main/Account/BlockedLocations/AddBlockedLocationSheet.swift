//
//  AddBlockedLocationSheet.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 8/5/25.
//

import SwiftUI
import URnetworkSdk

/**
 * The countries a block can add, as the sdk decides them
 * (BlockedLocationsSnapshot): every provider country not blocked yet, matched
 * by the search, and what their list says over them. A spinner only while the
 * countries load; when none match, "No locations found", the line the other
 * apps show there.
 */
struct AddBlockedLocationSheet: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    var providerCountries: [SdkConnectLocation]
    var candidatesNotice: String = SdkLocationsFeedNoticeNone
    var retry: () -> Void = {}
    var onSelect: ((SdkConnectLocation) -> Void)
    
    var body: some View {
        
        if candidatesNotice == SdkLocationsFeedNoticeLoading {
            VStack {
                ProgressView().progressViewStyle(CircularProgressViewStyle())
            }
            .background(themeManager.currentTheme.backgroundColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if candidatesNotice == SdkLocationsFeedNoticeFailed {
            VStack {
                SectionLoadFailedView(retry: retry)
                    .padding(KitSpace.l)
                Spacer()
            }
            .background(themeManager.currentTheme.backgroundColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if candidatesNotice == SdkLocationsFeedNoticeNoResults {
            VStack {
                Text("No locations found")
                    .font(themeManager.currentTheme.secondaryBodyFont)
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(KitSpace.l)
                Spacer()
            }
            .background(themeManager.currentTheme.backgroundColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
            
                ForEach(providerCountries, id: \.connectLocationId) { provider in
                    
                    HStack {
                        
                        ProviderColorCircle(
                            color: getProviderColor(
                                locationType: provider.locationType,
                                countryCode: provider.countryCode,
                                id: provider.connectLocationId?.locationId?.idStr
                            ),
                        )
                        
                        Spacer().frame(width: KitSpace.l)
                        
                        Text(provider.name)
                        
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        self.onSelect(provider)
                    }
                    
                }
                
            }
            .listStyle(.inset)
            .background(themeManager.currentTheme.backgroundColor)
        }
        
    }
}

#Preview {
    AddBlockedLocationSheet(
        providerCountries: [],
        onSelect: {_ in }
    )
}
