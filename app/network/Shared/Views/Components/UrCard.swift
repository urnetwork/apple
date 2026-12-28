//
//  UrCard.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 11/13/25.
//

import SwiftUI

struct UrCard<Content: View>: View {
    
    @EnvironmentObject var themeManager: ThemeManager
    
    let content: Content

    init(@ViewBuilder _ content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(KitSpace.l)
        .frame(maxWidth: .infinity)
        .background(themeManager.currentTheme.tintedBackgroundBase)
        .cornerRadius(KitRadius.group)
    }
}

#Preview {
    UrCard {
        Text("hello world")
    }
}
