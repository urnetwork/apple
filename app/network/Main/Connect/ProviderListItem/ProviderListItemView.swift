//
//  ProviderListItem.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 2024/12/11.
//

import SwiftUI
import URnetworkSdk

struct ProviderListItemView: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let name: String
    let providerCount: Int32?
    let color: Color
    let isSelected: Bool
    let connect: () -> Void
    let isStable: Bool
    let isStrongPrivacy: Bool
    var displayIcons: Bool = true
    // a line under the name, as a favorite exit's (FavoriteLocationsSection)
    var note: String? = nil
    
    #if os(iOS)
    let padding: CGFloat = 16
//    let circleWidth: CGFloat = 40
    #elseif os(macOS)
    let padding: CGFloat = 0
//    let circleWidth: CGFloat = 30
    #endif
    
    var body: some View {
        HStack {
            
            ProviderColorCircle(
                color: color,
            )
            
            Spacer().frame(width: KitSpace.l)
            
            VStack(alignment: .leading) {
                Text(name)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                
                if let note {
                    Text(note)
                        .font(themeManager.currentTheme.secondaryBodyFont)
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
                
                HStack(spacing: 0) {
                 
                    if let providerCount = providerCount, providerCount > 0 {
                        // real plural rules live in Localizable.xcstrings ("%d providers")
                        Text("\(providerCount) providers")
                            .font(themeManager.currentTheme.secondaryBodyFont)
                            .foregroundColor(themeManager.currentTheme.textMutedColor)
                    }
                    
                }
                
            }
            
            Spacer()
            
            HStack {
                
                if (!isStable) {
                 
                    /**
                     * stability
                     */
                    Image("ur.symbols.unstable")
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundColor(isStable ? themeManager.currentTheme.textMutedColor : .urLightYellow)
                        .frame(width: 20, height: 20)
                        .clipped()
                    
                }
                
                if (isStrongPrivacy) {
                    
                    Spacer().frame(width: KitSpace.s)
                 
                    /**
                     * strong privacy
                     */
                    Image("ur.symbols.privacy")
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundColor(.urGreen)
                        .frame(width: 20, height: 20)
                        .clipped()
                    
                }
                
                Spacer().frame(width: KitSpace.l)
                
                Image(systemName: "checkmark")
                    .foregroundColor(isSelected ? ThemePalette.accentMarkColor : .clear)
                    .font(.system(size: 20))
            
                
            }
            
        }
        .padding(.vertical, KitSpace.s)
        .padding(.horizontal, padding)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            connect()
        }
        .listRowBackground(Color.clear)
    }
}

#Preview {
    
    let themeManager = ThemeManager.shared
    
    VStack {
        ProviderListItemView(
            name: "Tokyo",
            providerCount: 1000,
            color: Color (hex: "CC3363"),
            isSelected: true,
            connect: {},
            isStable: true,
            isStrongPrivacy: true
        )
    }
    .environmentObject(themeManager)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(themeManager.currentTheme.backgroundColor)
}
