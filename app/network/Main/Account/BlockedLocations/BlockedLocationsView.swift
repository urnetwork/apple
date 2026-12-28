//
//  BlockedLocationsView.swift
//  URnetwork
//
//  Created by Stuart Kuentzel on 7/29/25.
//

import SwiftUI
import URnetworkSdk

struct BlockedLocationsView: View {
    
    @StateObject private var viewModel: ViewModel
    @EnvironmentObject var themeManager: ThemeManager
    
    init(
        api: UrApiServiceProtocol
    ) {
        _viewModel = .init(
            wrappedValue: .init(
                api: api
            )
        )
    }
    
    var body: some View {
        
        Group {
            
            if (viewModel.isInitializing) {
                VStack {
                    
                    Spacer()
                    
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle())
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                
                if viewModel.blockedLocations.isEmpty && viewModel.loadFailed {
                    VStack(spacing: KitSpace.m) {
                        Text("Blocked locations could not be loaded.")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundStyle(themeManager.currentTheme.textMutedColor)

                        Button("Retry") {
                            viewModel.fetchBlockedLocations()
                        }
                        .disabled(viewModel.isLoading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.blockedLocations.isEmpty {
                    VStack {
                        Text("No blocked locations")
                            .font(themeManager.currentTheme.bodyFont)
                            .foregroundStyle(themeManager.currentTheme.textMutedColor)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    
                    List {
                        
                        ForEach(viewModel.blockedLocations, id: \.locationId) { location in
                            HStack {
                                
                                ProviderColorCircle(
                                    color: getProviderColor(
                                        locationType: location.locationType,
                                        countryCode: location.countryCode,
                                        id: location.locationId?.idStr
                                    ),
                                )
                                
                                Spacer().frame(width: KitSpace.l)
                                
                                Text("\(location.locationName)")
                                Spacer()
                            }
                            .listRowBackground(themeManager.currentTheme.backgroundColor)
                            .swipeActions(edge: .trailing) {
                                
                                Button(role: .destructive) {
                                    viewModel.removeFromList(location)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                
                            }
                        
                        }
                        
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .background(themeManager.currentTheme.backgroundColor)
                    
                }
                    
            }
                
        }
        .safeAreaInset(edge: .bottom) {
            // a failed add or remove reverts the row; say why instead of
            // letting it silently reappear (or vanish)
            if let processingErrorMsg = viewModel.processingErrorMsg {
                Text(processingErrorMsg)
                    .font(themeManager.currentTheme.bodyFont)
                    .foregroundColor(themeManager.currentTheme.textColor)
                    .multilineTextAlignment(.center)
                    .padding(KitSpace.m)
                    .frame(maxWidth: .infinity)
                    .background(themeManager.currentTheme.tintedBackgroundBase)
                    .cornerRadius(KitRadius.small)
                    .padding(KitSpace.l)
            }
        }
        .toolbar {
            
            ToolbarItem(placement: .primaryAction) {
                Button(action: {
                    viewModel.displayProviderSheet = true
                }) {
                    Image(systemName: "plus")
                }
            }
        }
        .refreshable {
            viewModel.fetchBlockedLocations()
        }
        .sheetOffTheFold(isPresented: $viewModel.displayProviderSheet) {
            
            #if os(macOS)
            
            HStack {
                Spacer()
                
                Text("Select country to block")
                    .font(themeManager.currentTheme.toolbarTitleFont)
                
                Spacer()
                Button(action: {
                    viewModel.displayProviderSheet = false
                }) {
                    Image(systemName: "xmark")
                        .foregroundColor(themeManager.currentTheme.textMutedColor)
                }
                .buttonStyle(.plain)
            }
            .padding(KitSpace.l)

            // country search (parity with the iOS .searchable field)
            HStack(spacing: KitSpace.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(themeManager.currentTheme.textMutedColor)
                TextField("Search countries", text: $viewModel.searchCountry)
                    .textFieldStyle(.plain)
            }
            .padding(KitSpace.s)
            .background(themeManager.currentTheme.tintedBackgroundBase)
            .cornerRadius(KitRadius.small)
            .padding(.horizontal, KitSpace.l)

            Spacer().frame(height: KitSpace.s)

            AddBlockedLocationSheet(
                providerCountries: viewModel.availableCountries,
                candidatesNotice: viewModel.candidatesNotice,
                retry: { viewModel.fetchBlockedLocations() },
                onSelect: { provider in
                    viewModel.displayProviderSheet = false
                    viewModel.blockLocation(provider)
                    viewModel.searchCountry = ""
                }
            )
            .environmentObject(ThemeManager.sheet)
            .frame(minHeight: 400)
            
            #else
            
            NavigationStack {
                
                AddBlockedLocationSheet(
                    providerCountries: viewModel.availableCountries,
                    candidatesNotice: viewModel.candidatesNotice,
                    retry: { viewModel.fetchBlockedLocations() },
                    onSelect: { provider in
                        viewModel.displayProviderSheet = false
                        viewModel.blockLocation(provider)
                        viewModel.searchCountry = ""
                    }
                )
                .environmentObject(ThemeManager.sheet)
                .navigationBarTitleDisplayMode(.inline)
                
                .searchable(text: $viewModel.searchCountry)
                .toolbar {
                    
                    ToolbarItem(placement: .principal) {
                        Text("Select country to block")
                            .font(themeManager.currentTheme.toolbarTitleFont)
                    }
                    
                    ToolbarItem(placement: .cancellationAction) {
                        Button(action: {
                            viewModel.displayProviderSheet = false
                        }) {
                            Image(systemName: "xmark")
                        }
                    }
                    
                }
            }
            
            #endif
            
        }
    }
}

//#Preview {
//    BlockedLocationsView()
//}
